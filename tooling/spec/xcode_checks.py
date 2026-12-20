"""Static checks for dangerous Xcode settings (GATE-OD-001). Standard library only.

Codes (all BLOCKING in every mode, unless the owner adds an `xcode_setting` approval):
  S-XC-000  a file cannot be parsed or is ambiguous (fail closed; cannot be approved)
  S-XC-001  new or changed code that runs at build time (script phase, build rule, legacy target, Swift package
            references, Package.swift/resolved, test plans, user-script sandbox) and (XC-ALLOW-001) any build setting
            whose name is not on the reviewed allow-list ALLOWED_SETTINGS that is new or changed
  S-XC-002  new or changed scheme pre/post ExecutionAction, PathRunnable or DYLD_/LD_ environment variable
  S-XC-003  hardened runtime off or not on; changed signing settings (OTHER_CODE_SIGN_FLAGS, identity, style,
            xcconfig reference); any watched setting in an .xcconfig file
  S-XC-004  weakened sandbox/runtime entitlement or entitlement-generating build setting; changed
            CODE_SIGN_ENTITLEMENTS or CODE_SIGN_INJECT_BASE_ENTITLEMENTS

Two kinds of finding:
  - "change" findings (state=False): raised only when the object differs from the base. An approval is
    single use (it cannot be reused to approve a later change).
  - "state" findings (state=True): raised on every run while the flagged setting exists. Per owner decision
    XC-EXC-001 an approval for such a finding stays valid while the exact flagged setting in the exact
    target + configuration + object id is unchanged. Any change needs a new approval, because the approval
    hash covers scope, configuration, object id and the setting line.

The functions here are pure: they take file contents and return findings. gate.py reads the files
(staged blobs, working files or a pushed commit) and applies the owner approvals.
See implementation/audit/GATE-OD-001-XCODE-CHECK.md.
"""
from __future__ import annotations

import copy
import hashlib
import json
import plistlib
import posixpath
import re
import unicodedata
import xml.etree.ElementTree as ET
from dataclasses import dataclass, field

# Matched case-insensitively on the final path segment (macOS disks are case-insensitive).
XCODE_SUFFIXES = (".pbxproj", ".xcscheme", ".entitlements", ".xcconfig", ".xctestplan")
XCODE_NAMES = ("package.swift", "package.resolved")
CODES = {
    "S-XC-000": "Xcode file cannot be parsed or is ambiguous (fail closed)",
    "S-XC-001": "new or changed build-time code (script, tool path, package, test plan)",
    "S-XC-002": "new or changed scheme pre/post action, PathRunnable or DYLD_/LD_ variable",
    "S-XC-003": "hardened runtime is off or not enabled, changed signing settings, or xcconfig sets a watched key",
    "S-XC-004": "weakened sandbox/runtime entitlement or changed entitlement settings",
}
HR_KEY = "ENABLE_HARDENED_RUNTIME"
ENT_FILE_KEY = "CODE_SIGN_ENTITLEMENTS"
INHERITED = ("$(inherited)", "${inherited}")

# Product types that must have hardened runtime ON (exact type or type + "." + variant).
EXEC_TYPES = tuple("com.apple.product-type." + t for t in (
    "application", "tool", "xpc-service", "app-extension", "extensionkit-extension", "system-extension",
    "driver-extension", "kernel-extension", "watchkit2-extension", "watchkit-extension"))
# Known non-executable product types (signed as part of the app, or never shipped).
EXEMPT_TYPES = tuple("com.apple.product-type." + t for t in (
    "framework", "library", "bundle", "xcframework", "metal-library", "in-app-purchase-content",
    "resources-bundle", "static-framework"))
# Entitlement keys that weaken the sandbox/runtime when set to anything other than false.
ENT_BAD = (
    "com.apple.security.get-task-allow",
    "com.apple.security.cs.debugger",
    "com.apple.security.cs.disable-library-validation",
    "com.apple.security.cs.allow-unsigned-executable-memory",
    "com.apple.security.cs.allow-jit",
    "com.apple.security.cs.allow-dyld-environment-variables",
    "com.apple.security.cs.disable-executable-page-protection",
    "com.apple.security.automation.apple-events",
    "keychain-access-groups",
)
ENT_BAD_PREFIX = ("com.apple.security.temporary-exception.",)  # any value
ENT_SANDBOX = "com.apple.security.app-sandbox"

# Build settings that keep their own code when they change (signing, entitlements, tools): key -> code.
# Any other setting that is not on ALLOWED_SETTINGS is S-XC-001 when new or changed (owner decision XC-ALLOW-001).
WATCH_CHANGE = {
    "OTHER_CODE_SIGN_FLAGS": "S-XC-003", "CODE_SIGN_IDENTITY": "S-XC-003", "CODE_SIGN_STYLE": "S-XC-003",
    "DEVELOPMENT_TEAM": "S-XC-003", "PROVISIONING_PROFILE_SPECIFIER": "S-XC-003",  # round 7: off the allow-list
    "CODE_SIGN_ENTITLEMENTS": "S-XC-004", "CODE_SIGN_INJECT_BASE_ENTITLEMENTS": "S-XC-004",
    "CODE_SIGN_ALLOW_ENTITLEMENTS_MODIFICATION": "S-XC-004",
    "ENABLE_USER_SCRIPT_SANDBOXING": "S-XC-001",
    "CC": "S-XC-001", "CPLUSPLUS": "S-XC-001", "LD": "S-XC-001", "LDPLUSPLUS": "S-XC-001",
    "LIBTOOL": "S-XC-001", "SWIFT_EXEC": "S-XC-001",
}
_WATCH_UP = {k.upper(): v for k, v in WATCH_CHANGE.items()}
BASE_CONFIG_KEY = "baseConfigurationReference"  # an attribute of XCBuildConfiguration, not a build setting
ANCHOR_KEY, ANCHOR_REL_KEY = "baseConfigurationReferenceAnchor", "baseConfigurationReferenceRelativePath"
XCB_KEYS = ("isa", "name", "buildSettings", BASE_CONFIG_KEY, ANCHOR_KEY, ANCHOR_REL_KEY)  # any other key: S-XC-000
MAX_GROUP_DEPTH = 64  # longest group chain the base-configuration resolution follows (S-XC-000 beyond it)
_SETTING_KEY = re.compile(r"[A-Za-z_][A-Za-z0-9_]*(\[[^\]\n]*\])*")  # a pbxproj build-setting key (round 7)
PROJECT_ROOT_KEYS = ("projectDirPath", "projectRoot", "projectRoots")  # non-empty: S-XC-000 (they move SRCROOT)
# Largest pbxproj / xcconfig the gate reads (S-XC-000 above it). Real project files are 10 KB to a few MB; 8 MiB is
# far above them, and the pure-Python parser still finishes in seconds there (see the timing test), so a hostile
# giant file cannot stall a hook or a CI job.
MAX_INPUT_BYTES = 8 * 1024 * 1024

# ---------------------------------------------------------------------------------------------------------------
# ALLOW-LIST OF BUILD-SETTING NAMES (owner decision XC-ALLOW-001).
# A setting whose base name (condition "[...]" removed, compared case-insensitively) is in ALLOWED_SETTINGS may be
# added or changed without a finding. EVERY other setting that is new or changed is S-XC-001 (approvable).
# Only add a name here when its value can never be a path, a tool, a library, a plugin, a script, a list of flags or
# a search path. S-XC-000 value rules and the dangerous-word check still apply to the value of every setting.
# ---------------------------------------------------------------------------------------------------------------
_CLANG_WARN = (
    "ASSIGN_ENUM", "ATOMIC_IMPLICIT_SEQ_CST", "BLOCK_CAPTURE_AUTORELEASING", "BOOL_CONVERSION", "COMMA",
    "CONSTANT_CONVERSION", "DEPRECATED_OBJC_IMPLEMENTATIONS", "DIRECT_OBJC_ISA_USAGE", "DOCUMENTATION_COMMENTS",
    "EMPTY_BODY", "ENUM_CONVERSION", "FLOAT_CONVERSION", "IMPLICIT_FALLTHROUGH", "INFINITE_RECURSION",
    "INT_CONVERSION", "NON_LITERAL_NULL_CONVERSION", "OBJC_IMPLICIT_ATOMIC_PROPERTIES", "OBJC_IMPLICIT_RETAIN_SELF",
    "OBJC_INTERFACE_IVARS", "OBJC_LITERAL_CONVERSION", "OBJC_MISSING_PROPERTY_SYNTHESIS", "OBJC_REPEATED_USE_OF_WEAK",
    "OBJC_ROOT_CLASS", "PRAGMA_PACK", "PRIVATE_MODULE", "QUOTED_INCLUDE_IN_FRAMEWORK_HEADER", "RANGE_LOOP_ANALYSIS",
    "SEMICOLON_BEFORE_METHOD_BODY", "SHADOW", "SIGN_COMPARE", "STRICT_PROTOTYPES", "SUSPICIOUS_IMPLICIT_CONVERSION",
    "SUSPICIOUS_MOVE", "UNGUARDED_AVAILABILITY", "UNREACHABLE_CODE", "UNUSED_FUNCTION", "UNUSED_LABEL",
    "UNUSED_PARAMETER", "UNUSED_VARIABLE", "UNUSED_VALUE")
_GCC_WARN = (
    "64_TO_32_BIT_CONVERSION", "ABOUT_DEPRECATED_FUNCTIONS", "ABOUT_INVALID_OFFSETOF_MACRO", "ABOUT_MISSING_FIELD_INITIALIZERS",
    "ABOUT_MISSING_NEWLINE", "ABOUT_MISSING_PROTOTYPES", "ABOUT_POINTER_SIGNEDNESS", "ABOUT_RETURN_TYPE",
    "ALLOW_INCOMPLETE_PROTOCOL", "CHECK_SWITCH_STATEMENTS", "FOUR_CHARACTER_CONSTANTS", "HIDDEN_VIRTUAL_FUNCTIONS",
    "INHIBIT_ALL_WARNINGS", "INITIALIZER_NOT_FULLY_BRACKETED", "MISSING_PARENTHESES", "NON_VIRTUAL_DESTRUCTOR",
    "PEDANTIC", "SHADOW", "SIGN_COMPARE", "STRICT_SELECTOR_MATCH", "TYPECHECK_CALLS_TO_PRINTF", "UNDECLARED_SELECTOR",
    "UNINITIALIZED_AUTOS", "UNKNOWN_PRAGMAS", "UNUSED_FUNCTION", "UNUSED_LABEL", "UNUSED_PARAMETER", "UNUSED_VALUE",
    "UNUSED_VARIABLE")
ALLOWED_SETTINGS = frozenset(n.upper() for n in (
    # Names, identity and versions of the product (plain text, no path).
    "PRODUCT_NAME", "PRODUCT_MODULE_NAME", "PRODUCT_BUNDLE_IDENTIFIER", "MARKETING_VERSION", "CURRENT_PROJECT_VERSION",
    "TEST_TARGET_NAME",
    # Generated Info.plist values (names and text only). CODE_SIGN_STYLE / CODE_SIGN_IDENTITY / entitlement
    # settings are NOT here: they keep their own findings (WATCH_CHANGE).
    "GENERATE_INFOPLIST_FILE", "INFOPLIST_KEY_CFBundleDisplayName", "INFOPLIST_KEY_LSApplicationCategoryType",
    "INFOPLIST_KEY_NSHumanReadableCopyright", "INFOPLIST_KEY_NSPrincipalClass",
    # Asset catalog names (a name, not a path).
    "ASSETCATALOG_COMPILER_APPICON_NAME", "ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME",
    # Deployment target and language versions or modes.
    "MACOSX_DEPLOYMENT_TARGET", "SWIFT_VERSION", "SWIFT_STRICT_CONCURRENCY", "SWIFT_APPROACHABLE_CONCURRENCY",
    "SWIFT_DEFAULT_ACTOR_ISOLATION", "SWIFT_ACTIVE_COMPILATION_CONDITIONS", "CLANG_CXX_LANGUAGE_STANDARD",
    "GCC_C_LANGUAGE_STANDARD", "CLANG_ENABLE_MODULES", "CLANG_ENABLE_OBJC_ARC", "CLANG_ENABLE_OBJC_WEAK",
    "GCC_NO_COMMON_BLOCKS", "GCC_DYNAMIC_NO_PIC", "ENABLE_STRICT_OBJC_MSGSEND",
    # Optimization level and debug information.
    "SWIFT_OPTIMIZATION_LEVEL", "SWIFT_COMPILATION_MODE", "GCC_OPTIMIZATION_LEVEL", "DEBUG_INFORMATION_FORMAT",
    "ONLY_ACTIVE_ARCH", "ENABLE_TESTABILITY", "ENABLE_PREVIEWS", "MTL_ENABLE_DEBUG_INFO", "MTL_FAST_MATH",
    "COPY_PHASE_STRIP", "VALIDATE_PRODUCT", "DEAD_CODE_STRIPPING", "ENABLE_NS_ASSERTIONS", "COMBINE_HIDPI_IMAGES",
    # Localization and asset-symbol switches of the new-project template (YES or NO).
    "LOCALIZATION_PREFERS_STRING_CATALOGS", "SWIFT_EMIT_LOC_STRINGS", "STRING_CATALOG_GENERATE_SYMBOLS",
    "ASSETCATALOG_COMPILER_GENERATE_SWIFT_ASSET_SYMBOL_EXTENSIONS",
    # Warnings and the static analyzer (switches only; WARNING_CFLAGS and other *FLAGS settings are NOT here).
    "SWIFT_TREAT_WARNINGS_AS_ERRORS", "GCC_TREAT_WARNINGS_AS_ERRORS", "CLANG_ANALYZER_NONNULL",
    "CLANG_ANALYZER_NUMBER_OBJECT_CONVERSION", "CLANG_ANALYZER_LOCALIZABILITY_NONLOCALIZED",
    *("CLANG_WARN_" + w for w in _CLANG_WARN), *("GCC_WARN_" + w for w in _GCC_WARN),
    # Read by their own state checks (hardened runtime, sandbox, runtime exceptions): a weakening value is a state
    # finding there, so a change needs no second finding. Only these five names (RUNTIME_EXCEPTION_DEBUGGING_TOOL has a tool-like name and keeps its S-XC-001).
    "ENABLE_HARDENED_RUNTIME", "ENABLE_APP_SANDBOX",
    "RUNTIME_EXCEPTION_ALLOW_DYLD_ENVIRONMENT_VARIABLES", "RUNTIME_EXCEPTION_ALLOW_JIT",
    "RUNTIME_EXCEPTION_ALLOW_UNSIGNED_EXECUTABLE_MEMORY",
    "RUNTIME_EXCEPTION_DISABLE_EXECUTABLE_PAGE_PROTECTION", "RUNTIME_EXCEPTION_DISABLE_LIBRARY_VALIDATION",
))

# ---------------------------------------------------------------------------------------------------------------
# VALUE SHAPES (round 7, XC-ALLOW-001). EVERY name on ALLOWED_SETTINGS has a value rule here. A value that does not
# match its shape makes the setting NOT allow-listed (S-XC-001, approvable); if the setting reaches a command line
# (cmd=True) and the value could be an option or a path (a word starting with - @ ~ / \ , or holding / \ or ..) it is
# S-XC-000 (fail closed). Variable forms: `$(inherited)` everywhere; for the name-like shapes (names=True) also
# the references listed in the shape's `vars` (round 8: PRODUCT_NAME and TEST_TARGET_NAME `$(TARGET_NAME)`; the module
# name only `$(PRODUCT_NAME:c99extidentifier)`; the bundle id only `$(PRODUCT_NAME:rfc1034identifier)` and never as
# the first character; the two Info.plist texts `$(PRODUCT_NAME)` and `$(TARGET_NAME)`). A bare `$(TARGET_NAME)` or
# `$(PRODUCT_NAME)` takes its text from the target object, so it never stands in a name that reaches a command line;
# the target `name` and `productName` have their own checks (target_name_*). Any other reference makes the value fail
# its shape. A single-value name accepts a string only (a list misses the shape); only the identifier list accepts
# a list. Round 8: an enum name that reaches a command line with any reference other than `$(inherited)` is S-XC-000. The shape is checked on the value with one pair of
# outer double quotes removed (a list value: every element).
# ---------------------------------------------------------------------------------------------------------------
@dataclass(frozen=True)
class Shape:
    kind: str  # "enum" (fixed tokens) | "rx" (full match) | "idlist" (space separated identifiers) | "text"
    arg: object = None
    vars: tuple = ()  # reference bodies (besides `inherited`) that stand for a name inside the value
    start_ok: bool = True  # False: the value must not start with one of the references
    cmd: bool = True  # the value can reach a command line or a path
    apos: bool = False  # text: an apostrophe is plain text (Info.plist display strings)
    desc: str = ""


_ENUM_YN = Shape("enum", ("YES", "NO"), desc="YES or NO")
_ENUM_WARN = Shape("enum", ("YES", "NO", "YES_ERROR", "YES_AGGRESSIVE"), desc="YES NO YES_ERROR YES_AGGRESSIVE")
_VER = lambda n: Shape("rx", r"\d+(?:\.\d+){0,%d}" % n, desc=f"digits and dots (at most {n + 1} numbers)")
_ASSET = r"(?!.*\.\.)[A-Za-z0-9][A-Za-z0-9_.-]*"
VALUE_SHAPES: dict[str, Shape] = {
    "PRODUCT_NAME": Shape("text", vars=("TARGET_NAME",),
                          desc="plain text, no / \\ .. $ @ quote, no word starting with -"),
    "TEST_TARGET_NAME": Shape("text", vars=("TARGET_NAME",),
                              desc="plain text, no / \\ .. $ @ quote, no word starting with -"),
    "PRODUCT_MODULE_NAME": Shape("rx", r"[A-Za-z_][A-Za-z0-9_]*", vars=("PRODUCT_NAME:c99extidentifier",),
                                 desc="identifier [A-Za-z_][A-Za-z0-9_]*"),
    "PRODUCT_BUNDLE_IDENTIFIER": Shape("rx", r"[A-Za-z0-9][A-Za-z0-9-]*(?:\.[A-Za-z0-9][A-Za-z0-9-]*)+",
                                       vars=("PRODUCT_NAME:rfc1034identifier",), start_ok=False,
                                       desc="reverse-DNS name (parts start with a letter or digit; letters, digits, "
                                            "hyphen; at least two parts)"),
    "MARKETING_VERSION": _VER(3),
    "CURRENT_PROJECT_VERSION": _VER(3),
    "MACOSX_DEPLOYMENT_TARGET": _VER(2),
    "SWIFT_VERSION": _VER(1),
    "INFOPLIST_KEY_CFBundleDisplayName": Shape("text", vars=("PRODUCT_NAME", "TARGET_NAME"), cmd=False, apos=True,
                                              desc="plain text; apostrophe allowed"),
    "INFOPLIST_KEY_NSHumanReadableCopyright": Shape("text", vars=("PRODUCT_NAME", "TARGET_NAME"), cmd=False, apos=True,
                                                   desc="plain text; apostrophe allowed"),
    "INFOPLIST_KEY_LSApplicationCategoryType": Shape("rx", r"public\.app-category\.[a-z0-9-]+", cmd=False,
                                                    desc="public.app-category.<name>"),
    "INFOPLIST_KEY_NSPrincipalClass": Shape("rx", r"[A-Za-z_][A-Za-z0-9_]*", cmd=False, desc="identifier"),
    "ASSETCATALOG_COMPILER_APPICON_NAME": Shape("rx", _ASSET, desc="asset name [A-Za-z0-9][A-Za-z0-9_.-]*, no .."),
    "ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME": Shape("rx", _ASSET,
                                                           desc="asset name [A-Za-z0-9][A-Za-z0-9_.-]*, no .."),
    "SWIFT_STRICT_CONCURRENCY": Shape("enum", ("minimal", "targeted", "complete"), desc="minimal targeted complete"),
    "SWIFT_DEFAULT_ACTOR_ISOLATION": Shape("enum", ("MainActor", "nonisolated"), desc="MainActor nonisolated"),
    "SWIFT_ACTIVE_COMPILATION_CONDITIONS": Shape("idlist", desc="space separated identifiers"),
    "CLANG_CXX_LANGUAGE_STANDARD": Shape(
        "rx", r"(?:gnu|c)\+\+(?:98|03|11|14|17|20|23|26|0x|1y|1z|2a|2b)|compiler-default",
        desc="gnu++NN, c++NN or compiler-default"),
    "GCC_C_LANGUAGE_STANDARD": Shape("rx", r"ansi|(?:c|gnu)(?:89|99|11|17|23)|compiler-default",
                                     desc="ansi, cNN, gnuNN or compiler-default"),
    "SWIFT_OPTIMIZATION_LEVEL": Shape("enum", ("-Onone", "-O", "-Osize", "-Owholemodule"),
                                      desc="-Onone -O -Osize -Owholemodule"),
    "SWIFT_COMPILATION_MODE": Shape("enum", ("singlefile", "wholemodule", "incremental"),
                                    desc="singlefile wholemodule incremental"),
    "GCC_OPTIMIZATION_LEVEL": Shape("enum", ("0", "1", "2", "3", "s", "fast", "z"), desc="0 1 2 3 s fast z"),
    "DEBUG_INFORMATION_FORMAT": Shape("enum", ("dwarf", "dwarf-with-dsym"), desc="dwarf dwarf-with-dsym"),
    "MTL_ENABLE_DEBUG_INFO": Shape("enum", ("YES", "NO", "INCLUDE_SOURCE"), desc="YES NO INCLUDE_SOURCE"),
}
VALUE_SHAPES = {k.upper(): v for k, v in VALUE_SHAPES.items()}
for _n in sorted(ALLOWED_SETTINGS - set(VALUE_SHAPES)):  # every other name is a switch (warnings: with _ERROR forms)
    VALUE_SHAPES[_n] = _ENUM_WARN if _n.startswith(("CLANG_WARN_", "GCC_WARN_", "CLANG_ANALYZER_")) else _ENUM_YN
assert set(VALUE_SHAPES) == set(ALLOWED_SETTINGS), sorted(set(VALUE_SHAPES) ^ set(ALLOWED_SETTINGS))
# Text names: the quote rule leaves an apostrophe to the shape (plain text for the Info.plist strings; for PRODUCT_NAME
# and TEST_TARGET_NAME it fails the shape, so it is S-XC-001 and approvable, not S-XC-000).
APOS_NAMES = frozenset(k for k, v in VALUE_SHAPES.items() if v.kind == "text")
# Mach-O path tokens (@rpath/...) are allowed only in these settings (everywhere else an @ word is S-XC-000).
MACHO_SETTINGS = frozenset({"LD_RUNPATH_SEARCH_PATHS", "LD_DYLIB_INSTALL_NAME", "DYLIB_INSTALL_NAME_BASE",
                            "OTHER_LDFLAGS"})
# XC-RPATH-001 (owner, 2026-12-19): the ONE bare token without a slash that is allowed. Only when it is the whole
# value (a single string, exact case, no white space, quote, reference or other text) of the setting named exactly
# DYLIB_INSTALL_NAME_BASE (a condition such as [sdk=macosx*] is the same setting), and only while no path of the
# snapshot has a segment named like a Mach-O token. The setting is not allow-listed, so a new or changed value is
# still S-XC-001. A bare token anywhere else (another setting, a list, another token, other case) stays S-XC-000,
# and so does a reference to DYLIB_INSTALL_NAME_BASE in any setting (it would copy the bare token). A name built from
# a nested reference is covered by the token-path rule: `@rpath` can only read a response file named `rpath`, and any
# tracked path with a segment named rpath turns the allowance off (macho_dir_present), as for `@rpath/...`.
BARE_RPATH_SETTING = "DYLIB_INSTALL_NAME_BASE"
BARE_RPATH_VALUE = "@rpath"
_VARS_RX: dict = {}


def _vars_rx(names: tuple):
    """Regex for exactly the `$(NAME)` forms of a shape (round 8: no brace form, no other text inside)."""
    if names not in _VARS_RX:
        _VARS_RX[names] = re.compile(r"\$\((?:" + "|".join(re.escape(n) for n in names) + r")\)")
    return _VARS_RX[names]


_TEXT_PUNCT = frozenset(".,:!?+-_&()'’©®™#%= ")
_IDENT = re.compile(r"[A-Za-z_][A-Za-z0-9_]*")

# Names allowed inside a build file's own `settings` dictionary (PBXBuildFile): attribute and tag names only.
ALLOWED_FILE_SETTINGS = frozenset({"ATTRIBUTES", "ASSET_TAGS"})
# SDKROOT with a plain SDK name needs no finding; any other value does.
_SDK_PLAIN = re.compile(r"macosx(?:[0-9]+(?:\.[0-9]+)?)?\Z")
# Every setting whose name contains FLAGS (OTHER_*, WARNING_*, PER_ARCH_*, *_normal ...) is not on the allow-list,
# so it is change-detected, and its value is checked word by word (see checked_problems).
# Tool and plugin options: a lower-cased word that starts with "-" and contains one of these is dangerous.
FLAG_DANGEROUS = ("plugin", "-load", "ld-path", "use-ld", "fuse-ld", "lto_library", "install-dir",
                  "tools-directory", "--prefix", "-xfrontend", "-xclang")
# Round 5 tool/toolchain names: with the allow-list they are simply "not allowed", but the foreign-variable rule and
# the xcconfig state findings still key on them, so they stay named here.
TOOL_SUFFIXES = ("_EXEC", "_TOOL", "ALTERNATE_LINKER")
TOOL_NAMES = ("TOOLCHAINS", "LINKER_DRIVER", "SWIFT_RESOURCE_DIR", "YACC", "LEX", "DEVELOPER_DIR", "PATH")
CHANGE_ONLY_NAMES = ("DT_TOOLCHAIN_DIR", "SDKROOT")  # xcconfig state findings; values are not otherwise restricted
NO_SET_NAMES = ("SRCROOT", "PROJECT_DIR")  # the allowed variables: setting them is S-XC-000
ALLOWED_VARS = ("inherited", "SRCROOT", "PROJECT_DIR")  # the only variable references allowed in checked values
# Mach-O path tokens. A token is allowed (a) as a word of its own that does not follow an option word, and (b) as the
# value of -rpath / -install_name / -dylib_install_name in a -Wl,... list. Not allowed when the snapshot holds a
# directory named like the token (then `@rpath/x` could name a response file inside it).
_MACHO_OPTS = ("-rpath", "-install_name", "-dylib_install_name")
_MACHO_TOKEN = re.compile(r"@(?:rpath|executable_path|loader_path)/")
MACHO_DIRS = ("rpath", "executable_path", "loader_path")
_REF_OPEN = re.compile(r"\$[({]")  # the start of a reference
_REF_EVENT = re.compile(r"\$[({]|[)}]")  # inside a reference: a nested start or a closer
_REF_BODY = re.compile(r"[A-Za-z0-9_]+(?::[A-Za-z0-9_]+)?")  # NAME or NAME:op (plain words only), inner refs removed
MAX_REF_DEPTH = 8  # a value nested deeper than this is S-XC-000
MAX_REFS = 256  # a value with more references than this is S-XC-000
MAX_SHAPE_LEN = 1024  # no allow-listed value is longer than this
NORMAL_OPS = ("PRODUCT_NAME:c99extidentifier", "PRODUCT_NAME:rfc1034identifier")  # the only normal operator forms
_BARE_VAR = re.compile(r"\$(?![({])([A-Za-z0-9_]*)")  # $NAME, $$ or a lone $
# parse_refs: one match per run of `$` (with the name after it). Same text out as `_BARE_VAR.sub("", t).replace("$",
# "")`: every `$` goes, and a name goes only right after a `$` (a `$` before `(` or `{` has no name after it). A long
# run of `$` is then one match, not one per character (GATE-SPEED-002).
_DOLLARS_AND_NAME = re.compile(r"\$+[A-Za-z0-9_]*")
_QUOTE_CHARS = re.compile(r"[\"'`\\]")
_QUOTE_NO_APOS = re.compile(r"[\"`\\]")  # Info.plist text names: an apostrophe is plain text
# Keys whose values the state checks read (hardened runtime, sandbox, runtime exceptions) are checked too.
STATE_KEYS = ("ENABLE_HARDENED_RUNTIME", "ENABLE_APP_SANDBOX")
# Characters that end a line for some readers but not for others: rejected in pbxproj and xcconfig files
# (a lone CR, VT, FF, NEL, U+2028, U+2029), so the gate and Apple cannot disagree on where a comment ends.
# Round 8: NUL and the other C0 control characters (all but TAB, LF and CR) and DEL are rejected in the same way.
_LINE_ODD = re.compile("\r(?!\n)|[\v\f\x85\u2028\u2029\x00-\x08\x0e-\x1f\x7f]")
_VALUE_CTRL = re.compile("[\x00-\x08\x0b\x0c\x0e-\x1f\x7f]")  # in a decoded value (an escape can write one)
_NOT_PLAIN_ASCII = re.compile(r"[^\t\n\r\x20-\x7e]")  # has_odd_char looks up only these characters


def has_odd_char(t: str) -> bool:
    """Round 9: True when a decoded value holds a control character (category Cc: C0, DEL, C1), a line separator
    (Zl) or a paragraph separator (Zp). TAB, LF and CR stay allowed here, as before (a TAB is plain white space in
    an xcconfig value and `\\n` is how a project file writes a line end). Only characters outside TAB, LF, CR and
    printable ASCII are looked up (none of those is Cc, Zl or Zp), so a long plain value is one regex pass, not a
    Python loop over every character (GATE-SPEED-002)."""
    return any(unicodedata.category(m.group()) in ("Cc", "Zl", "Zp") for m in _NOT_PLAIN_ASCII.finditer(t))
TARGET_ISAS = ("PBXNativeTarget", "PBXAggregateTarget", "PBXLegacyTarget")
PKG_ISAS = ("XCRemoteSwiftPackageReference", "XCLocalSwiftPackageReference", "XCSwiftPackageProductDependency")
MAX_DEPTH = 200


def flag_words(val: str) -> list[str]:
    """Words of a flag value: split at white space and commas (so -Wl,-x,y is three words)."""
    return [w for w in re.split(r"[\s,]+", val) if w]


def dangerous_flag(val: str) -> bool:
    """True when a word of the value is a compiler/linker option that loads a plugin or picks a tool. Quote
    characters are removed from each word first; only words that start with "-" count (a bundle id that merely
    contains the text is not a flag). Round 8: also read with every variable reference removed, because a reference
    that expands to nothing can hide the leading "-" (`$(X)-fuse-ld=lld` is `-fuse-ld=lld`), with no `@` and no
    slash for any other rule to see."""
    for text in ((val, parse_refs(val)[0]) if "$" in val else (val,)):
        for w in flag_words(text):
            w = _QUOTE_CHARS.sub("", w)
            if not w.startswith("-"):
                continue
            if w.startswith("-B") or any(d in w.lower() for d in FLAG_DANGEROUS):
                return True
    return False


def foreign_vars(val: str) -> list[str]:
    """Variable references in a value other than the allowed ones; a bare $NAME counts."""
    out = [b for b in parse_refs(val)[2] if b not in ALLOWED_VARS]
    out += ["$" + m.group(1) for m in _BARE_VAR.finditer(val)]
    return out


def is_flag_key(base_key: str) -> bool:
    return "FLAGS" in base_key.upper()


def is_tool_key(base_key: str) -> bool:
    """Settings that name a tool, linker, toolchain or developer directory (round 5)."""
    u = base_key.upper()
    return u.endswith(TOOL_SUFFIXES) or u in TOOL_NAMES


def is_allowed_name(base_key: str) -> bool:
    """True when the base name (condition already removed) is on the reviewed allow-list (case-insensitive)."""
    return base_key.upper() in ALLOWED_SETTINGS


def sdkroot_plain(base_key: str, v) -> bool:
    """SDKROOT with a plain SDK name (macosx, macosx26.0): no finding. Any other SDKROOT value is a finding."""
    if base_key.upper() != "SDKROOT" or not isinstance(v, str):
        return False
    t = v.strip()
    if len(t) >= 2 and t[0] == t[-1] == '"':
        t = t[1:-1]
    return _SDK_PLAIN.match(t) is not None


def needs_change(base_key: str, v) -> bool:
    """XC-ALLOW-001: True when a new or changed setting must be reported: its name is not on the allow-list or its
    value does not match the value shape of the name (round 7), and it is not a plain SDKROOT; or its value holds a
    dangerous tool/plugin option."""
    if not allowed_ok(base_key, v):
        return True
    return dangerous_flag(_flat(v))


def change_code(base_key: str) -> str:
    """Code of a change finding for a setting name: its own code (signing, entitlements) or S-XC-001."""
    return _WATCH_UP.get(base_key.upper()) or "S-XC-001"


def watch_code(base_key: str) -> str | None:
    """Code of a setting that has a named rule (signing, entitlements, tools, toolchains), or None. Used for the
    xcconfig state findings; the project-file change findings use needs_change / change_code."""
    if base_key.upper() in _WATCH_UP:
        return _WATCH_UP[base_key.upper()]
    if is_tool_key(base_key) or base_key.upper() in CHANGE_ONLY_NAMES:
        return "S-XC-001"
    return None


def is_checked_key(base_key: str) -> bool:
    """Keys whose values must also hold no variable other than the allowed ones: tool paths and signing settings,
    flag settings, and the settings the state checks read. (The word rules apply to EVERY setting.)"""
    return (base_key.upper() in _WATCH_UP or is_flag_key(base_key) or is_tool_key(base_key)
            or base_key.upper() in STATE_KEYS or base_key.upper().startswith("RUNTIME_EXCEPTION_"))


def no_set_problem(base_key: str) -> str | None:
    """SRCROOT and PROJECT_DIR are the allowed variables, so a project must not set them (they could carry flags)."""
    if base_key.upper() in NO_SET_NAMES:
        return f"{base_key} is an allowed variable and must not be set (fail closed)"
    return None


def _flat(v) -> str:
    """Value text for flag matching: a list of strings is its elements joined by a space."""
    if isinstance(v, str):
        return v
    if isinstance(v, list) and all(isinstance(x, str) for x in v):
        return " ".join(v)
    return _canon(v)


def macho_dir_present(paths) -> bool:
    """True when ANY path segment, the last one (a file or a symlink) included, is named rpath, executable_path or
    loader_path (case-insensitive). Git stores a symlink as a leaf path, so a leaf counts (round 7: a symlink named
    rpath could point at a directory with a response file, and `@rpath/x` would open it)."""
    for p in paths:
        if any(seg in MACHO_DIRS for seg in p.lower().split("/")):
            return True
    return False


def parse_refs(t: str) -> tuple[str, list[str], list[str], list[str]]:
    """Single pass over the text with a stack (round 8; linear, no repeated rewriting). Every variable reference is
    removed as if it expanded to nothing, nested ones too. Returns (text without references, operator forms found,
    body of every reference, syntax problems). A reference body (inner references removed) must be `NAME` or
    `NAME:op` with word characters only, the closer must match the opener, nesting is at most MAX_REF_DEPTH deep and
    a value holds at most MAX_REFS references; anything else is a syntax problem (S-XC-000 in every setting). An
    operator form is a body that holds ":"; only `PRODUCT_NAME:c99extidentifier` and `PRODUCT_NAME:rfc1034identifier`
    are normal. A bare `$NAME`, `$$` or lone `$` is removed from the text too."""
    ops: list[str] = []
    bodies: list[str] = []
    problems: list[str] = []
    if "$" not in t:
        return t, ops, bodies, problems
    out: list[str] = []
    stack: list[list] = []  # [opener, body parts, True once a nested reference was closed inside]
    pos, count = 0, 0
    while True:
        m = (_REF_EVENT if stack else _REF_OPEN).search(t, pos)
        if not m:
            if stack:
                problems.append("holds a '$(' or '${' that is never closed")
            else:
                out.append(t[pos:])
            break
        (stack[-1][1] if stack else out).append(t[pos:m.start()])
        pos = m.end()
        tok = m.group(0)
        if len(tok) == 2:
            count += 1
            if count > MAX_REFS:
                problems.append(f"holds more than {MAX_REFS} variable references")
                break
            if len(stack) >= MAX_REF_DEPTH:
                problems.append(f"nests variable references deeper than {MAX_REF_DEPTH}")
                break
            stack.append([tok[1], [], False])
            continue
        opener, parts, nested = stack.pop()
        if stack:
            stack[-1][2] = True
        if (opener == "(") != (tok == ")"):
            problems.append(f"has a variable reference opened with {opener!r} and closed with {tok!r}")
        body = "".join(parts)
        bodies.append(body)
        if ":" in body and (body not in NORMAL_OPS or nested):  # a nested reference may write the operator itself
            ops.append(body)
        if not _REF_BODY.fullmatch(body):
            problems.append(f"holds a variable reference with text that is not a plain name or NAME:op: {body[:40]!r}")
    return _DOLLARS_AND_NAME.sub("", "".join(out)), ops, bodies, problems


def strip_refs(t: str) -> tuple[str, list[str], bool]:
    """(text without references, operator forms found, True when a reference cannot be read); see parse_refs."""
    stripped, ops, _bodies, problems = parse_refs(t)
    return stripped, ops, bool(problems)


def _token_ok(p: str, allow_macho: bool, blocked: bool) -> bool:
    """A part that starts with @ is a Mach-O path token: one of the three tokens, only in a setting that needs them
    (MACHO_SETTINGS), only when no path of the snapshot has a segment of that name, and no second @."""
    return allow_macho and not blocked and p.count("@") == 1 and _MACHO_TOKEN.match(p) is not None


def bare_rpath_ok(base_key: str, v, blocked: bool) -> bool:
    """XC-RPATH-001: True only for DYLIB_INSTALL_NAME_BASE = @rpath exactly (see BARE_RPATH_SETTING)."""
    return (not blocked and base_key == BARE_RPATH_SETTING and isinstance(v, str) and v == BARE_RPATH_VALUE)


def _word_problems(w: str, prev_opt: bool, allow_macho: bool, blocked: bool, apos_ok: bool = False) -> list[str]:
    """Problems of one white-space separated word (variable references already removed). prev_opt: the word before
    it starts with '-'. An @ is allowed only as the first character of a Mach-O token: at the start of a word that
    does not follow an option word, or as the value of -rpath / -install_name / -dylib_install_name in a -Wl,...
    list. Any other @ (inside a word, in a later comma part, in a setting without tokens) is a finding."""
    out: list[str] = []
    qre = _QUOTE_NO_APOS if apos_ok else _QUOTE_CHARS
    parts = w.split(",")
    wl = parts[0] == "-Wl"
    expect = ""  # the Mach-O option whose value is the next part
    for n, p in enumerate(parts):
        valuepos, opt = bool(expect), expect
        expect = ""
        what = "part" if n else "word"
        if qre.search(p):
            out.append(f"{what} {p[:40]!r} holds a quote or backslash")
        if p.lower().startswith("--config"):
            out.append(f"{what} {p[:40]!r} is a clang config-file option")
        if valuepos and p.startswith("-"):
            out.append(f"part {p[:40]!r} of word {w[:40]!r} is an option used as the value of {opt}")
        if "@" in p:
            lead_ok = (valuepos if n else not prev_opt) and p.startswith("@") and _token_ok(p, allow_macho, blocked)
            if not lead_ok:
                out.append(f"{what} {p[:40]!r} holds '@' where a response file could be read (only a Mach-O "
                           "token in LD_RUNPATH_SEARCH_PATHS, LD_DYLIB_INSTALL_NAME, DYLIB_INSTALL_NAME_BASE or "
                           "OTHER_LDFLAGS is allowed)")
        if wl and n and not valuepos and p in _MACHO_OPTS:
            expect = p
    return out


def _text_ok(s: str, sh: Shape) -> bool:
    """Plain text: letters, marks and digits of any script, a space and a few punctuation marks. No / \\ $ @ quote,
    no control character. A command-line text (cmd) also has no `..`, does not start with `.` or a symbol and has no
    word that starts with '-'."""
    if not s:
        return not sh.cmd  # an empty Info.plist string is what the new-project template writes
    for ch in s:
        if ch == "'" and not sh.apos:
            return False
        if not (unicodedata.category(ch)[0] in "LMN" or ch in _TEXT_PUNCT):
            return False
    if sh.cmd:
        if ".." in s or not (unicodedata.category(s[0])[0] in "LN" or s[0] == "_"):
            return False
        if any(w.startswith("-") for w in s.split(" ")):
            return False
    return True


def _shape_str_ok(sh: Shape, s: str) -> bool:
    if len(s) > MAX_SHAPE_LEN:
        return False
    if s == "$(inherited)":
        return True
    if sh.kind == "idlist":
        words = s.split(" ")
        return bool(words) and all(w == "$(inherited)" or _IDENT.fullmatch(w) for w in words)
    if sh.vars:
        rx = _vars_rx(sh.vars)
        m = rx.match(s)
        if m and not sh.start_ok:
            s = "-" + s[m.end():]  # a reference at the very start could expand to an option: never matches
        s = rx.sub("X", s)
    if "$" in s:
        return False
    if sh.kind == "enum":
        return s in sh.arg
    if sh.kind == "rx":
        return re.fullmatch(sh.arg, s) is not None
    return _text_ok(s, sh)


def _unquote(t: str) -> str:
    if len(t) >= 2 and t[0] == t[-1] == '"' and not re.search(r'["\\]', t[1:-1]):
        return t[1:-1]
    return t


def shape_ok(base_key: str, v) -> bool:
    """True when the value of an allow-listed name matches its value shape (VALUE_SHAPES). A list value: every
    element must match. Names without a shape never match."""
    sh = VALUE_SHAPES.get(base_key.upper())
    if sh is None:
        return False
    if isinstance(v, str):
        return _shape_str_ok(sh, _unquote(v))
    if sh.kind != "idlist":
        return False  # round 8: a single-value name accepts a string only
    if isinstance(v, list) and v and all(isinstance(x, str) for x in v):
        return all(_shape_str_ok(sh, _unquote(x)) for x in v)
    return False


def _state_covered(base_key: str) -> bool:
    """Names read by their own state checks (hardened runtime, sandbox, runtime exceptions). Every value outside
    the YES/NO shape is already a state finding there (anything but YES, or anything but NO, or $(inherited)), so a
    shape failure needs no second finding; the S-XC-000 value rules still apply."""
    u = base_key.upper()
    return u in STATE_KEYS or u.startswith("RUNTIME_EXCEPTION_")


def allowed_ok(base_key: str, v) -> bool:
    """True when the setting needs no finding when new or changed: an allow-listed name with a value of the right
    shape, or a plain SDKROOT."""
    if is_allowed_name(base_key) and (shape_ok(base_key, v) or _state_covered(base_key)):
        return True
    return sdkroot_plain(base_key, v)


_TARGET_NAME_QUOTES = re.compile(r"[\"'`]")
_TARGET_NAME_SHAPE = Shape("text")  # the PRODUCT_NAME text shape: plain text, nothing that can be an option or a path


def target_name_danger(s) -> str | None:
    """Round 8 (S-XC-000): why a target `name` or `productName` could be an option, a path or a response file when
    it reaches a command line through $(TARGET_NAME) or $(PRODUCT_NAME) (the tools take the text as is). None when
    the text has none of: a control character, `@`, `/`, `\\`, `..`, a quote, `$`, or a word starting with `-`."""
    if not isinstance(s, str):
        return "is not a string"
    # round 10: Zl and Zp too (has_odd_char); TAB, LF and CR stay dangerous in a name (they are Cc)
    if has_odd_char(s) or any(unicodedata.category(c) == "Cc" for c in s):
        return "holds a control, line or paragraph separator character"
    if "@" in s:
        return "holds '@' (a response file could be read)"
    if "/" in s or "\\" in s:
        return "holds '/' or a backslash (a path)"
    if ".." in s:
        return "holds '..'"
    if _TARGET_NAME_QUOTES.search(s):
        return "holds a quote"
    if "$" in s:
        return "holds '$' (a variable)"
    if any(w.startswith("-") for w in s.split()):
        return "has a word that starts with '-' (an option)"
    return None


# Round 9: built-in settings that hold a name derived from the target name. Set by hand, their value reaches
# command lines like a target name does, so it gets the target-name danger rule.
NAME_SETTINGS = ("TARGET_NAME", "EXECUTABLE_NAME", "WRAPPER_NAME", "FULL_PRODUCT_NAME", "EXECUTABLE_PREFIX",
                 "EXECUTABLE_SUFFIX", "WRAPPER_EXTENSION", "PROJECT_NAME")
_REF_WHOLE = re.compile(r"\$\([^$(){}]*\)|\$\{[^$(){}]*\}")
_REF_NEVER_EMPTY = re.compile(r"\$\((?:PRODUCT_NAME|TARGET_NAME)\)|\$\{(?:PRODUCT_NAME|TARGET_NAME)\}")


def _sub_top_level_never_empty(t: str) -> str:
    """Round 11: replace, once, each literal `$(PRODUCT_NAME)`, `${PRODUCT_NAME}`, `$(TARGET_NAME)`, `${TARGET_NAME}`
    that stands at the top level of the text (not inside another reference) by a letter. Nothing else is replaced."""
    out, depth, i = [], 0, 0
    while i < len(t):
        if depth == 0:
            m = _REF_NEVER_EMPTY.match(t, i)
            if m:
                out.append("X")
                i = m.end()
                continue
        if t.startswith(("$(", "${"), i):
            depth += 1
            out.append(t[i:i + 2])
            i += 2
            continue
        if depth and t[i] in ")}":
            depth -= 1
        out.append(t[i])
        i += 1
    return "".join(out)


def name_value_danger(t: str, key: str = "") -> list[str]:
    """Round 9: why the value of a NAME_SETTINGS setting could be an option, a path or a response file. Each
    variable reference is first replaced by a plain letter (the references themselves are judged by the other
    rules). Same rule as target_name_danger, except that a reference is not a danger of its own.
    Round 11: for a TARGET_NAME value no reference is treated as never empty (PRODUCT_NAME defaults to
    $(TARGET_NAME), so a TARGET_NAME built from it can be empty)."""
    original = t
    for _ in range(MAX_REF_DEPTH + 2):
        u = _REF_WHOLE.sub("X", t)
        if u == t:
            break
        t = u
    why = target_name_danger(t)
    out = [why] if why else []
    # Round 10: the form where each reference expands to nothing. Only the leading rule applies (a word that starts
    # with '-' or '@'; not '..'). Round 11: only a top-level literal PRODUCT_NAME / TARGET_NAME reference counts as
    # a letter (never empty: a setting that could make them empty is S-XC-000, see name_setting_empty). It is
    # replaced once, before the loop; inside the loop references are only removed.
    u = original if key.upper() == "TARGET_NAME" else _sub_top_level_never_empty(original)
    for _ in range(MAX_REF_DEPTH + 2):
        v = _REF_WHOLE.sub("", u)
        if v == u:
            break
        u = v
    for w in u.split():
        if w.startswith(("-", "@")):
            out.append("has a word that starts with '-' or '@' when a variable reference expands to nothing")
            break
    return out


_OK_INHERITED = re.compile(r"\$\(inherited\)|\$\{inherited\}")


def name_setting_empty(key: str, t: str) -> str | None:
    """Round 11 (S-XC-000): a PRODUCT_NAME or TARGET_NAME build setting whose value could be empty: empty, white
    space only, or only references other than `$(inherited)` (and, for PRODUCT_NAME, exactly `$(TARGET_NAME)` /
    `${TARGET_NAME}`). The never-empty rule of name_value_danger relies on this."""
    up = key.upper()
    if up not in ("PRODUCT_NAME", "TARGET_NAME"):
        return None
    w = _OK_INHERITED.sub("X", t)
    if up == "PRODUCT_NAME":
        w = re.sub(r"\$\(TARGET_NAME\)|\$\{TARGET_NAME\}", "X", w)
    for _ in range(MAX_REF_DEPTH + 2):
        v = _REF_WHOLE.sub("", w)
        if v == w:
            break
        w = v
    if not w.strip():
        return f"the value of {key} could be empty (empty, blank or only variable references)"
    return None


def target_name_ok(s) -> bool:
    """A target name or product name matches the PRODUCT_NAME text shape (and is not absurdly long)."""
    return isinstance(s, str) and len(s) <= MAX_SHAPE_LEN and _text_ok(s, _TARGET_NAME_SHAPE)


def _looks_like_option_or_path(w: str) -> bool:
    return w.startswith(("-", "@", "~", "/", "\\")) or "/" in w or "\\" in w or ".." in w


def shape_danger(base_key: str, v) -> str | None:
    """S-XC-000 reason: an allow-listed name that reaches a command line (cmd) holds a value that does not match
    its shape and could be an option or a path. (A shape failure alone is only S-XC-001.)"""
    sh = VALUE_SHAPES.get(base_key.upper())
    if sh is None or not sh.cmd or shape_ok(base_key, v):
        return None
    texts = [v] if isinstance(v, str) else list(v) if isinstance(v, list) and all(isinstance(x, str) for x in v) else []
    for t in texts:
        t = _unquote(t.strip())
        if sh.kind == "enum":
            extra = sorted({b for b in parse_refs(t)[2] if b != "inherited"} |
                           {m.group(0) for m in _BARE_VAR.finditer(t)})  # round 9: bare $NAME and $$ too
            if extra:
                return (f"the value of {base_key} is a whole command-line argument from a fixed list of words and "
                        f"holds the variable reference(s) {', '.join(x[:30] for x in extra)}")
        if sh.vars and not sh.start_ok and _REF_OPEN.match(t):
            return (f"the value of {base_key} starts with a variable reference that could expand to an option")
        for text in (t, strip_refs(t)[0]):
            for w in text.split():
                if _looks_like_option_or_path(w):
                    return (f"the value of {base_key} does not match its shape ({sh.desc}) and word {w[:40]!r} "
                            "could be a command-line option or a path")
    return None


def checked_problems(base_key: str, v, macho_blocked: bool = False) -> list[str]:
    """Why a value cannot be judged (fail closed, S-XC-000). Empty list = fine. Applies to EVERY setting.
    Variable references are first taken out as if each expanded to nothing (strip_refs), then the words are checked:
    a variable operator form (`$(X:default=..)` and any other `:op` form; except the two PRODUCT_NAME identifier
    forms) is rejected; an @ that is not the first character of an allowed Mach-O token (see _word_problems), a
    quote, backquote or backslash inside a word (an apostrophe is plain text in the Info.plist text names), and a
    clang config-file option are rejected. For the keys of is_checked_key also a variable reference other than the
    allowed ones (including bare $NAME). One pair of double quotes around the whole value is removed first.
    CODE_SIGN_IDENTITY is free text, so only the operator and variable rules apply to it. XC-RPATH-001: the whole
    value `@rpath` of DYLIB_INSTALL_NAME_BASE has no word problem (see bare_rpath_ok). For an allow-listed name
    that reaches a command line, a value that fails its shape and could be an option or a path is rejected too."""
    if isinstance(v, str):
        parts = [v]
    elif isinstance(v, list) and all(isinstance(x, str) for x in v):
        parts = list(v)
    else:
        return ["the value is not a string or a list of strings"]
    up = base_key.upper()
    var_rule = is_checked_key(base_key)
    allow_macho, apos_ok = up in MACHO_SETTINGS, up in APOS_NAMES
    out: list[str] = []
    prev_opt = False
    if isinstance(v, list) and up in ("PRODUCT_NAME", "TARGET_NAME"):
        # Round 12 (R11-1): Xcode templates never use a list here, and an empty list expands to an empty string.
        out.append(f"the value of {base_key} is a list (even an empty list expands to nothing; fail closed)")
    for part in parts:
        t = _unquote(part.strip())
        if var_rule:
            fv = foreign_vars(t)
            if fv:
                out.append("refers to variable(s) " + ", ".join(sorted(set(fv))) +
                           "; only $(inherited), $(SRCROOT) and $(PROJECT_DIR) are allowed")
        if has_odd_char(t):
            out.append("holds a NUL, another control character or a line or paragraph separator")
        if up in NAME_SETTINGS:
            for why in name_value_danger(t, up):
                out.append(f"the value {why}")
        why_empty = name_setting_empty(base_key, t)
        if why_empty:
            out.append(why_empty)
        stripped, ops, bodies, problems = parse_refs(t)
        if any(b.split(":", 1)[0].upper() == BARE_RPATH_SETTING for b in bodies):
            # XC-RPATH-001: DYLIB_INSTALL_NAME_BASE may now hold the bare token, so a reference to it could put a bare
            # `@rpath` word into another setting (a command line). Fail closed in every setting.
            out.append(f"refers to {BARE_RPATH_SETTING}, which may hold the bare token {BARE_RPATH_VALUE} "
                       "(XC-RPATH-001 allows it only as that setting's own value)")
        for op in sorted(set(ops)):
            out.append(f"uses the variable operator form $({op[:40]}) (it can produce any text)")
        for pr in dict.fromkeys(problems):
            out.append(pr)
        if up == "CODE_SIGN_IDENTITY" or bare_rpath_ok(base_key, v, macho_blocked):
            continue  # XC-RPATH-001: the whole value is exactly the allowed bare token, so it has no @ problem
        for w in stripped.split():
            out += _word_problems(w, prev_opt, allow_macho, macho_blocked, apos_ok)
            prev_opt = w.startswith("-")
    if is_allowed_name(base_key):
        d = shape_danger(base_key, v)
        if d:
            out.append(d)
    return out


def ent_path_problem(val: str) -> str | None:
    """CODE_SIGN_ENTITLEMENTS must be a repo-relative .entitlements path the gate can scan."""
    if not val.lower().endswith(".entitlements"):
        return "must end in .entitlements"
    if val.startswith(("/", "~")) or ".." in val.replace("\\", "/").split("/"):
        return "must be a path inside the repository (no absolute path, no '..')"
    if foreign_vars(val):
        return "may only use $(SRCROOT) or $(PROJECT_DIR) as variables"
    return None


def is_xcode_file(path: str) -> bool:
    name = path.rsplit("/", 1)[-1].lower()
    return name.endswith(XCODE_SUFFIXES) or name in XCODE_NAMES or (
        name.startswith("package@swift-") and name.endswith(".swift"))


def sha(text: str) -> str:
    return hashlib.sha256(text.encode("utf-8", errors="surrogatepass")).hexdigest()


def H(*parts: str) -> str:
    """Approval hash: sha256 over the parts joined by newlines."""
    return sha("\n".join(parts))


@dataclass
class XFinding:
    code: str
    file: str
    message: str
    shas: list[str] = field(default_factory=list)  # accepted approval hashes; shas[0] is the main one
    state: bool = False  # True: raised on every run; approval stays valid while the setting is unchanged


def _msg(code: str, path: str, text: str, digest: str) -> str:
    return f"{path}: {text} -- owner approval needed: type=xcode_setting code={code} file={path} sha256={digest}"


class ParseError(Exception):
    pass


# ---------------------------------------------------------------- old-style plist (pbxproj)
# Only the escapes Xcode writes are accepted. Apple's reader (CFOldStylePList) accepts more (for example
# `\U` with 1-4 digits, `\u` as a plain u, backslash-newline); a parser that disagrees with it can be
# fooled, so anything else is rejected (fail closed).
_ESC = {"n": "\n", "t": "\t", "r": "\r", "\\": "\\", '"': '"'}
_UNQ_OK = set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_$/:.-")
_HEX4 = re.compile(r"[0-9A-Fa-f]{4}\Z")


class _Plist:
    def __init__(self, text: str):
        self.s, self.i = text, 0

    def err(self, msg: str):
        line = self.s.count("\n", 0, self.i) + 1
        raise ParseError(f"{msg} (line {line})")

    def skip(self) -> None:
        s, n = self.s, len(self.s)
        while self.i < n:
            c = s[self.i]
            if c in " \t\r\n":
                self.i += 1
            elif s.startswith("//", self.i):
                # A // comment ends at LF or CR (Apple's reader ends it at either; lone CR is rejected earlier).
                j = self.i
                while j < n and s[j] not in "\r\n":
                    j += 1
                self.i = j
            elif s.startswith("/*", self.i):
                j = s.find("*/", self.i + 2)
                if j < 0:
                    self.err("unterminated comment")
                self.i = j + 2
            else:
                break

    def parse(self):
        v = self.value(0)
        self.skip()
        if self.i != len(self.s):
            self.err("trailing data")
        return v

    def value(self, depth: int):
        if depth > MAX_DEPTH:
            self.err("nesting too deep")
        self.skip()
        s = self.s
        if self.i >= len(s):
            self.err("unexpected end")
        c = s[self.i]
        if c == "{":
            self.i += 1
            d: dict = {}
            while True:
                self.skip()
                if self.i >= len(s):
                    self.err("unterminated dictionary")
                if s[self.i] == "}":
                    self.i += 1
                    return d
                k = self.string()
                self.skip()
                if self.i >= len(s) or s[self.i] != "=":
                    self.err("expected '='")
                self.i += 1
                v = self.value(depth + 1)
                self.skip()
                if self.i >= len(s) or s[self.i] != ";":
                    self.err("expected ';'")
                self.i += 1
                if k in d:  # judged on the decoded text; escapes are strict, so this is how Apple's reader sees it
                    self.err(f"duplicate key {k!r}")
                d[k] = v
        if c == "(":
            self.i += 1
            a: list = []
            while True:
                self.skip()
                if self.i >= len(s):
                    self.err("unterminated array")
                if s[self.i] == ")":
                    self.i += 1
                    return a
                a.append(self.value(depth + 1))
                self.skip()
                if self.i < len(s) and s[self.i] == ",":
                    self.i += 1
                elif self.i < len(s) and s[self.i] == ")":
                    continue
                else:
                    self.err("expected ',' or ')'")
        if c == "<":
            j = s.find(">", self.i)
            if j < 0:
                self.err("unterminated data")
            body = s[self.i + 1:j]
            self.err("data literal <...> is not accepted (Xcode does not write one; fail closed)")
        return self.string()

    def string(self) -> str:
        s = self.s
        self.skip()
        if self.i >= len(s):
            self.err("unexpected end")
        if s[self.i] == '"':
            j, out = self.i + 1, []
            while True:
                if j >= len(s):
                    self.err("unterminated string")
                c = s[j]
                if c == '"':
                    break
                if c == "\\":
                    j += 1
                    if j >= len(s):
                        self.err("unterminated string")
                    e = s[j]
                    if e in _ESC:
                        out.append(_ESC[e])
                    elif e == "U" and _HEX4.match(s[j + 1:j + 5]):
                        out.append(chr(int(s[j + 1:j + 5], 16)))
                        j += 4
                    else:
                        self.i = j
                        self.err(f"escape sequence \\{e} is not accepted (only \\\\ \\\" \\n \\t \\r \\Uxxxx)")
                else:
                    out.append(c)
                j += 1
            self.i = j + 1
            return "".join(out)
        j = self.i
        while j < len(s) and s[j] in _UNQ_OK:
            if s.startswith("//", j) or s.startswith("/*", j):
                self.i = j
                self.err("comment opener inside an unquoted string")
            j += 1
        if j == self.i:
            self.err(f"unexpected character {s[self.i]!r}")
        r = s[self.i:j]
        self.i = j
        return r


def parse_pbxproj(raw: bytes) -> dict:
    try:
        text = raw.decode("utf-8-sig")
    except UnicodeDecodeError as exc:
        raise ParseError(f"not UTF-8: {exc}") from exc
    m = _LINE_ODD.search(text)
    if m:
        raise ParseError(f"character U+{ord(m.group(0)):04X} that readers disagree on (a line end, NUL or another "
                         f"control character; offset {m.start()}; only LF, CRLF and TAB are accepted)")
    try:
        root = _Plist(text).parse()
    except RecursionError as exc:
        raise ParseError("nesting too deep") from exc
    if not isinstance(root, dict) or not isinstance(root.get("objects"), dict):
        raise ParseError("no top-level objects dictionary")
    return root


def _objects(root: dict) -> dict[str, dict]:
    out = {}
    for k, v in root["objects"].items():
        if not isinstance(v, dict):
            raise ParseError(f"object {k} is not a dictionary")
        out[k] = v
    return out


def _s(v) -> str:
    return v if isinstance(v, str) else ""


def _canon(v) -> str:
    return json.dumps(v, sort_keys=True, ensure_ascii=True)


def _line(key: str, value) -> str:
    return f"{key} = {value};"


def _base_key(k: str) -> str:
    return k.split("[")[0]


def _val(v) -> str:
    return v if isinstance(v, str) else _canon(v)


# ---------------------------------------------------------------- project model
class Model:
    """Facts read from one parsed project."""

    def __init__(self, root: dict, tracked=None, proj_dir: str = ""):
        """tracked: the set of tracked paths in lower case (None: not known, the tracked-file check is skipped);
        proj_dir: the repository path of the directory that holds the .xcodeproj (SRCROOT)."""
        self.objs = _objects(root)
        self._tracked, self._proj_dir = tracked, proj_dir
        self._rp_cache: dict[tuple[str, bool], str] = {}  # resolve_path results (round 7: one walk per object)
        self._rp_bad: dict[tuple[str, bool], str] = {}  # why a resolved path cannot be accepted
        self.cross_refs: dict[str, str] = {}  # project reference object id -> resolved path
        self.keybad: list[str] = []  # S-XC-000: build setting keys that are not NAME or NAME[condition]
        self.cfg: dict[str, tuple[str, dict, dict]] = {}  # config oid -> (name, buildSettings, object)
        for oid, o in self.objs.items():
            if _s(o.get("isa")) == "XCBuildConfiguration":
                bs = o.get("buildSettings", {})
                if not isinstance(bs, dict):
                    raise ParseError(f"buildSettings of {oid} is not a dictionary")
                for k in bs:
                    if not _SETTING_KEY.fullmatch(str(k)):
                        raise_key = f"build setting key {str(k)[:60]!r} in {oid} is not NAME or NAME[condition]"
                        self.keybad.append(raise_key)
                self.cfg[oid] = (_s(o.get("name")), bs, o)
        early: list[str] = []
        for oid, o in self.objs.items():  # round 9: the kind of every object must be readable and fit its use
            if not isinstance(o.get("isa"), str):
                early.append(f"object {oid} has no string isa")
            elif "buildSettings" in o and o["isa"] != "XCBuildConfiguration":
                early.append(f"object {oid} ({o['isa'][:40]}) holds buildSettings but is not an XCBuildConfiguration")
        ro = root.get("rootObject")  # round 10: the root object must be a PBXProject
        if not (isinstance(ro, str) and isinstance(self.objs.get(ro), dict) and self.objs[ro].get("isa") == "PBXProject"):
            early.append("the rootObject is not a PBXProject object")
        for oid, o in self.objs.items():
            if o.get("isa") == "PBXProject":
                tl = o.get("targets")
                if "targets" in o and not isinstance(tl, list):
                    early.append(f"targets of the project {oid} is not a list")
                for tid in (tl if isinstance(tl, list) else []):
                    k = self.objs.get(tid).get("isa") if isinstance(tid, str) and isinstance(self.objs.get(tid), dict) else None
                    if k not in TARGET_ISAS:
                        early.append(f"targets of the project {oid} lists {str(tid)[:40]}, which is not a "
                                         "PBXNativeTarget, PBXAggregateTarget or PBXLegacyTarget")
            lid = o.get("buildConfigurationList")
            lst = self.objs.get(lid) if isinstance(lid, str) else None
            if lst is not None:
                for cid in (lst.get("buildConfigurations") if isinstance(lst.get("buildConfigurations"), list) else []):
                    c = self.objs.get(cid) if isinstance(cid, str) else None
                    if c is None or c.get("isa") != "XCBuildConfiguration":
                        early.append(f"configuration list {lid} of {oid} lists {str(cid)[:40]}, which is not an "
                                         "XCBuildConfiguration")
        # scope of each configuration: ("project"|"target", name, productType or "", owner object id)
        self.scope: dict[str, tuple[str, str, str, str]] = {}
        self.native_no_type: set[str] = set()  # configs of a PBXNativeTarget that has no productType
        self.problems: list[str] = []  # ambiguity: shared configurations or lists (S-XC-000)
        self.hard: list[str] = []  # other S-XC-000 reasons (complete messages)
        self.hard.extend(self.keybad)
        self.hard.extend(early)
        self.file_shape: list[str] = []  # S-XC-000: unexpected shape inside per-file settings
        for oid, o in self.objs.items():
            isa = _s(o.get("isa"))
            if isa == "XCBuildConfiguration":
                for k in sorted(set(o) - set(XCB_KEYS)):
                    self.hard.append(f"build configuration {oid} has the key {k!r}, which the gate does not know "
                                     f"(allowed: {', '.join(XCB_KEYS)})")
            elif isa == "PBXProject":
                for k in PROJECT_ROOT_KEYS:
                    val = o.get(k)
                    if val is None:
                        continue
                    items = val if isinstance(val, list) else [val]
                    if not all(isinstance(x, str) for x in items) or any(x != "" for x in items):
                        self.hard.append(f"{k} of the project {oid} is not empty; it would change what SRCROOT and "
                                         "PROJECT_DIR mean")
                prefs = o.get("projectReferences")
                if prefs is not None:
                    if not isinstance(prefs, list):
                        self.hard.append(f"projectReferences of the project {oid} is not a list")
                    for e in (prefs if isinstance(prefs, list) else []):
                        rid = e.get("ProjectRef") if isinstance(e, dict) else None
                        if not isinstance(rid, str) or rid not in self.objs:
                            self.hard.append(f"a project reference of {oid} has no readable ProjectRef object")
                            continue
                        self.cross_refs[rid] = ""
        list_owner: dict[str, list[str]] = {}
        cfg_list: dict[str, list[str]] = {}
        self.owners: dict[str, list[str]] = {}
        self.project_cfg: dict[str, str] = {}  # config name -> HR value at project level
        for oid, o in self.objs.items():
            isa = _s(o.get("isa"))
            lid = _s(o.get("buildConfigurationList"))
            if lid:
                kind = "project" if isa == "PBXProject" else "target"
                name = _s(o.get("name")) or oid
                list_owner.setdefault(lid, []).append(oid)
                for cid in self._config_ids(lid):
                    cfg_list.setdefault(cid, []).append(lid)
                    self.scope[cid] = (kind, name, _s(o.get("productType")), oid)
                    if isa == "PBXNativeTarget" and not _s(o.get("productType")):
                        self.native_no_type.add(cid)
            if isa.endswith("Target"):
                for lst in ("buildPhases", "buildRules"):
                    ids = o.get(lst)
                    if isinstance(ids, list):
                        for i in ids:
                            self.owners.setdefault(_s(i), []).append(_s(o.get("name")) or oid)
        for lid, owners in sorted(list_owner.items()):
            if len(owners) > 1:
                self.problems.append(f"configuration list {lid} is used by more than one owner "
                                     f"({', '.join(sorted(owners))})")
        for cid, lists in sorted(cfg_list.items()):
            if len(set(lists)) > 1:
                self.problems.append(f"configuration {cid} is in more than one configuration list "
                                     f"({', '.join(sorted(set(lists)))})")
        self._parents: dict[str, list[str]] = {}  # object id -> groups that list it (built once)
        for oid, o in self.objs.items():
            if _s(o.get("isa")) in ("PBXGroup", "PBXVariantGroup", "XCVersionGroup"):
                kids = o.get("children")
                for k in (kids if isinstance(kids, list) else []):
                    self._parents.setdefault(_s(k), []).append(oid)
        self.abs_part: set[str] = set()  # references whose path has a part starting with "/" or "~"
        self._brc: dict[str, str] = {}
        self._brc_problem: dict[str, str] = {}  # config id -> why its base configuration cannot be accepted
        for cid in self.cfg:
            self._brc[cid] = self._resolve_base_config(cid)
        for rid in sorted(self.cross_refs):
            path = self.resolve_path(rid)
            self.cross_refs[rid] = path
            bad = self._rp_bad.get((rid, False), "")
            if not bad and (path.startswith(("/", "~")) or ".." in path.replace("\\", "/").split("/")):
                bad = "the path leaves the repository or is absolute"
            if bad:
                self.hard.append(f"cross-project reference {rid} ({path[:80]}) cannot be accepted: {bad}")
        for cid, (kind, _, _, _) in self.scope.items():
            if kind == "project" and cid in self.cfg:
                name, bs, _o = self.cfg[cid]
                hv = _hr_value(bs)
                if hv is not None:
                    self.project_cfg[name] = _val(hv)

    def _config_ids(self, list_id: str) -> list[str]:
        lst = self.objs.get(list_id)
        if not lst:
            return []
        ids = lst.get("buildConfigurations", [])
        return [_s(i) for i in ids] if isinstance(ids, list) else []

    def scope_text(self, cid: str) -> str:
        """Scope used in messages and in every approval hash: kind, name, owner object id and product type."""
        kind, name, ptype, owner = self.scope.get(cid, ("orphan", cid, "", ""))
        return f"{kind}:{name}:{owner}:{ptype}"

    def base_config_ref(self, cid: str) -> str:
        return self._brc[cid]

    def base_config_problem(self, cid: str) -> str | None:
        return self._brc_problem.get(cid)

    def _resolve_base_config(self, cid: str) -> str:
        """Project-relative path of the base configuration file, from baseConfigurationReference or from the pair
        baseConfigurationReferenceAnchor + baseConfigurationReferenceRelativePath. The reason a path cannot be
        accepted goes to _brc_problem (S-XC-000): an odd shape, a source tree other than <group> / SOURCE_ROOT on the
        resolution chain, a `$` in any path part, an absolute or ~ part, `..`, a group chain deeper than
        MAX_GROUP_DEPTH, a file that is not a .xcconfig, and (when the tracked paths are known) a file that is not a
        tracked path of this snapshot."""
        o = self.cfg[cid][2]
        name = self.cfg[cid][0]
        who = f"configuration {name!r} ({cid})"
        has_ref, has_anchor, has_rel = BASE_CONFIG_KEY in o, ANCHOR_KEY in o, ANCHOR_REL_KEY in o
        ref, anchor, rel = o.get(BASE_CONFIG_KEY), o.get(ANCHOR_KEY), o.get(ANCHOR_REL_KEY)
        if (has_ref and not isinstance(ref, str)) or (has_anchor and not isinstance(anchor, str)) or (
                has_rel and not isinstance(rel, str)):
            self._brc_problem[cid] = f"base configuration attributes of {who} are not plain strings"
            return ""
        if has_anchor != has_rel or (has_anchor and (not anchor or not rel)):
            self._brc_problem[cid] = (f"{ANCHOR_KEY} and {ANCHOR_REL_KEY} of {who} must be given together and "
                                      "not empty")
            return ""
        if has_ref and has_anchor:
            self._brc_problem[cid] = f"{who} has both {BASE_CONFIG_KEY} and {ANCHOR_KEY} (ambiguous)"
            return ""
        bad = ""
        if has_anchor:
            if anchor not in self.objs:
                self._brc_problem[cid] = f"{ANCHOR_KEY} of {who} names an object that does not exist: {anchor}"
                return ""
            head = self.resolve_path(anchor, empty_ok=True)
            path = (head + "/" + rel) if head else rel
            label = f"{ANCHOR_KEY}/{ANCHOR_REL_KEY}"
            bad = self._rp_bad.get((anchor, True), "")
            if not bad and ("$" in rel or rel.startswith(("/", "~"))):
                bad = "the relative path holds '$' or starts with '/' or '~'"
        elif has_ref and ref:
            path = self.resolve_path(ref)
            label = BASE_CONFIG_KEY
            bad = self._rp_bad.get((ref, False), "")
        else:
            return ""
        if bad:
            self._brc_problem[cid] = f"{label} of {who} cannot be accepted: {bad}: {path[:120]}"
        elif not path.lower().endswith(".xcconfig"):
            self._brc_problem[cid] = f"{label} of {who} must be a .xcconfig file the gate can scan: {path}"
        elif path.startswith(("/", "~")) or ".." in path.replace("\\", "/").split("/"):
            self._brc_problem[cid] = f"{label} of {who} must be a path inside the repository: {path}"
        elif self._tracked is not None:
            full = posixpath.normpath((self._proj_dir + "/" if self._proj_dir else "") + path)
            if full.lower() not in self._tracked:
                self._brc_problem[cid] = (f"{label} of {who} is not a tracked .xcconfig file of this snapshot "
                                          f"({full[:120]})")
        return path

    def resolve_path(self, ref: str, empty_ok: bool = False) -> str:
        """Project-relative path of a file reference: its own path joined with the paths of its parent groups
        (a group's path is part of its children's path). Falls back to the id when there is no path. Cached per
        object. Only the source trees <group> and SOURCE_ROOT are followed; any other source tree, a `$` in a path
        part, an absolute or ~ part, or a chain deeper than MAX_GROUP_DEPTH is recorded in _rp_bad (the caller turns
        it into S-XC-000); a source tree other than those is also kept as a prefix of the returned path."""
        key = (ref, empty_ok)
        if key in self._rp_cache:
            return self._rp_cache[key]
        parents = self._parents
        parts: list[str] = []
        bad: list[str] = []
        cur, seen, prefix, steps = ref, set(), "", 0
        while cur and cur not in seen:
            steps += 1
            if steps > MAX_GROUP_DEPTH:
                bad.append(f"the group chain is deeper than {MAX_GROUP_DEPTH}")
                break
            seen.add(cur)
            o = self.objs.get(cur, {})
            tree = _s(o.get("sourceTree")) or "<group>"
            if _s(o.get("path")):
                parts.append(_s(o.get("path")))
            if tree not in ("<group>", "SOURCE_ROOT"):
                prefix = f"{tree}:"
                bad.append(f"source tree {tree[:40]!r} is not <group> or SOURCE_ROOT")
                break
            if tree == "SOURCE_ROOT":
                break
            ps = sorted(parents.get(cur, []))
            if len(ps) > 1:
                self.problems.append(f"file reference {cur} is in more than one group ({', '.join(ps)})")
            cur = ps[0] if ps else ""
        if any("$" in x for x in parts):
            bad.append("a path part holds '$' (a variable)")
        if any(x.startswith(("/", "~")) for x in parts):
            self.abs_part.add(ref)
            bad.append("a path part starts with '/' or '~'")
        if not parts:
            res = prefix.rstrip("/") if empty_ok else ref
        else:
            res = prefix + "/".join(reversed(parts))
        self._rp_cache[key] = res
        if bad:
            self._rp_bad[key] = "; ".join(bad)
        return res

    def link_records(self) -> dict[str, tuple[str, str]]:
        """Facts that decide which settings apply to which target: object id -> (label, digest). A change to
        a target's productType or buildConfigurationList can move an approved exception onto another target."""
        out = {}
        for oid, o in sorted(self.objs.items()):
            isa = _s(o.get("isa"))
            if isa.endswith("Target") or isa == "PBXProject":
                facts = {"productType": _s(o.get("productType")),
                         "buildConfigurationList": _s(o.get("buildConfigurationList"))}
                out[oid] = (f"{_s(o.get('name')) or oid}: {_canon(facts)}", H("S-XC-003", "link", oid, _canon(facts)))
        return out

    def target_names(self) -> dict[str, dict[str, object]]:
        """Round 8: object id -> {"name": ..., "productName": ...} of every target (an `isa` ending in Target). Only
        keys that exist are listed. These two texts become $(TARGET_NAME) and $(PRODUCT_NAME) in the tools."""
        out = {}
        for oid, o in sorted(self.objs.items()):
            if _s(o.get("isa")).endswith("Target"):
                out[oid] = {k: o[k] for k in ("name", "productName") if k in o}
        return out

    def build_records(self) -> dict[str, tuple[str, str]]:
        """Build-time code objects: oid -> (kind, digest). The digest covers the whole object, its id and
        the targets that own it (so copying a script into another target is a change)."""
        out = {}
        for oid, o in sorted(self.objs.items()):
            isa = _s(o.get("isa"))
            kind = None
            if isa == "PBXShellScriptBuildPhase":
                kind = "script phase"
            elif isa == "PBXBuildRule" and ("script" in o or _s(o.get("compilerSpec")) == "com.apple.compilers.proxy.script"):
                kind = "build rule script"
            elif isa == "PBXLegacyTarget":
                kind = "legacy target tool"
            elif isa in PKG_ISAS:
                kind = "Swift package reference"
            elif oid in self.cross_refs:
                kind = "cross-project reference"  # round 7: another .xcodeproj brings its own targets and scripts
            if kind:
                body = {"id": oid, "owners": sorted(self.owners.get(oid, [])), "object": o}
                if oid in self.cross_refs:
                    body["path"] = self.cross_refs[oid]  # only for this kind: the other digests stay as approved
                canon = _canon(body)
                out[oid] = (kind, H("S-XC-001", kind, oid, canon))
        return out

    def file_flags(self) -> dict[str, dict[str, object]]:
        """Per-file settings kept outside buildSettings that need a finding when new or changed: object id ->
        {key path: value}. Collected: every key of a PBXBuildFile `settings` dictionary whose name is not in
        ALLOWED_FILE_SETTINGS (XC-ALLOW-001), a dangerous word in any of its values, and any key whose name contains
        FLAGS inside any object (`additionalCompilerFlagsByRelativePath` of a
        PBXFileSystemSynchronizedBuildFileExceptionSet, and anything else of that shape)."""
        return self._file_items()[0]

    def file_values(self) -> dict[str, dict[str, object]]:
        """Every per-file setting value (allowed names too): the S-XC-000 value rules apply to all of them."""
        return self._file_items()[1]

    def _file_items(self):
        if hasattr(self, "_fi"):
            return self._fi
        out: dict[str, dict[str, object]] = {}
        allv: dict[str, dict[str, object]] = {}

        def add(oid: str, key: str, val, change: bool) -> None:
            allv.setdefault(oid, {})[key] = val
            if change:
                out.setdefault(oid, {})[key] = val

        def flags_entry(oid: str, trail: str, k, v) -> None:
            if isinstance(v, dict):
                for sub, sv in v.items():
                    add(oid, f"{trail}{k}[{sub}]", sv, True)
            else:
                add(oid, f"{trail}{k}", v, True)

        def walk(oid: str, node, trail: str, depth: int) -> None:
            if not isinstance(node, dict):
                return
            if depth > 8:
                self.file_shape.append(f"object {oid}: nesting under {trail.rstrip('.')} is deeper than the gate reads")
                return
            for k, v in node.items():
                if "flags" in str(k).lower():
                    flags_entry(oid, trail, k, v)
                elif isinstance(v, dict):
                    walk(oid, v, f"{trail}{k}.", depth + 1)

        for oid, o in self.objs.items():
            isa = _s(o.get("isa"))
            for k, v in o.items():
                if k == "buildSettings":
                    continue  # per-configuration settings have their own rules
                if isa == "PBXBuildFile" and k == "settings":
                    if not isinstance(v, dict):
                        self.file_shape.append(f"build file {oid}: settings is not a dictionary")
                        continue
                    for sk, sv in v.items():
                        if not (isinstance(sv, str) or (isinstance(sv, list) and all(isinstance(x, str) for x in sv))):
                            self.file_shape.append(f"build file {oid}: setting {sk!r} is not a string or a list of "
                                                   "strings (unknown shape)")
                            continue
                        quiet = str(sk).upper() in ALLOWED_FILE_SETTINGS and "flags" not in str(sk).lower() \
                            and not dangerous_flag(_flat(sv))
                        add(oid, f"settings.{sk}", sv, not quiet)
                elif "flags" in str(k).lower():
                    flags_entry(oid, "", k, v)
                elif isinstance(v, dict):
                    walk(oid, v, f"{k}.", 1)
        self._fi = (out, allv)
        return self._fi

    def watched(self) -> dict[str, dict[str, str]]:
        """Change-detected build settings: config oid -> {setting key (with condition): value text}."""
        out: dict[str, dict[str, str]] = {}
        for cid, (_name, bs, _o) in self.cfg.items():
            d: dict[str, str] = {}
            for k, v in bs.items():
                if needs_change(_base_key(k), v):  # XC-ALLOW-001: every name that is not allow-listed, or a
                    d[k] = _val(v)                  # dangerous word in any setting (a flag cannot move to another key)
            ref = self.base_config_ref(cid)
            if ref:
                d[BASE_CONFIG_KEY] = ref
            out[cid] = d
        return out


def _hr_value(bs: dict):
    """Value of ENABLE_HARDENED_RUNTIME (no condition) in a build-settings dictionary, name compared
    case-insensitively like the xcconfig checks; None when it is not set."""
    for k in sorted(bs):
        if k.upper() == HR_KEY:
            return bs[k]
    return None


def _code_for(key: str) -> str:
    if key == BASE_CONFIG_KEY:
        return "S-XC-003"
    return change_code(_base_key(key))


def _exec_type(ptype: str) -> bool | None:
    """True: must have hardened runtime; False: known exempt; None: unknown (fail closed)."""
    if not ptype:
        return False
    for t in EXEC_TYPES:
        if ptype == t or ptype.startswith(t + "."):
            return True
    for t in EXEMPT_TYPES:
        if ptype == t or ptype.startswith(t + "."):
            return False
    return None


# ---------------------------------------------------------------- per-file scans
def _too_big(path: str, raw: bytes, what: str) -> XFinding | None:
    if len(raw) > MAX_INPUT_BYTES:
        return XFinding("S-XC-000", path, f"{path}: {what} is {len(raw)} bytes; the gate reads at most "
                                          f"{MAX_INPUT_BYTES} bytes (fail closed)")
    return None


def _proj_dir(path: str) -> str:
    """Repository path of the directory that holds the .xcodeproj (what SRCROOT means) for a project file path."""
    segs = path.split("/")
    return "/".join(segs[:-2] if len(segs) >= 2 and segs[-2].lower().endswith(".xcodeproj") else segs[:-1])


def scan_pbxproj(path: str, raw: bytes, base_raw: bytes | None, macho_blocked: bool = False,
                 tracked=None) -> list[XFinding]:
    """tracked: every tracked path (any case); when given, a base configuration must be one of them."""
    out: list[XFinding] = []
    big = _too_big(path, raw, "project file")
    if big:
        return [big]
    if base_raw is not None and len(base_raw) > MAX_INPUT_BYTES:
        base_raw = None  # too large to read: counts as "nothing was there"
    try:
        low_tracked = None if tracked is None else {t.lower() for t in tracked}
        model = Model(parse_pbxproj(raw), low_tracked, _proj_dir(path))
    except ParseError as exc:
        return [XFinding("S-XC-000", path, f"{path}: cannot parse project file: {exc}")]
    base_model = None
    if base_raw is not None:
        try:
            base_model = Model(parse_pbxproj(base_raw))
        except ParseError:
            base_model = None  # unparseable or absent base counts as "nothing was there"
    # 0. ambiguity that cannot be approved (fail closed)
    for msg in model.problems:
        out.append(XFinding("S-XC-000", path, f"{path}: {msg} (a configuration must belong to exactly one owner)"))
    for msg in model.hard:
        out.append(XFinding("S-XC-000", path, f"{path}: {msg} (fail closed)"))
    model.file_flags()  # fills file_shape
    for msg in model.file_shape:
        out.append(XFinding("S-XC-000", path, f"{path}: {msg} (fail closed)"))
    for oid, kv in sorted(model.file_values().items()):
        for k, v in sorted(kv.items()):
            for why in checked_problems("COMPILER_FLAGS", v, macho_blocked):
                out.append(XFinding("S-XC-000", path, f"{path}: per-file flags {k} of object {oid}: {why} "
                                                      "(fail closed)"))
    for cid, (name, bs, _o) in sorted(model.cfg.items()):
        for k, v in bs.items():
            b = _base_key(k)
            for why in checked_problems(b, v, macho_blocked):
                out.append(XFinding("S-XC-000", path, f"{path}: setting {k} in configuration {name!r} ({cid}): "
                                                      f"{why} (fail closed)"))
            if no_set_problem(b):
                out.append(XFinding("S-XC-000", path, f"{path}: setting {k} in configuration {name!r} ({cid}): "
                                                      f"{no_set_problem(b)}"))
        why = model.base_config_problem(cid)
        if why:
            out.append(XFinding("S-XC-000", path, f"{path}: {why}"))
    # 0b. which target a configuration list and product type belong to: a change needs approval
    base_link = base_model.link_records() if base_model else {}
    for oid, (label, digest) in model.link_records().items():
        if oid in base_link and base_link[oid][1] != digest:
            out.append(XFinding("S-XC-003", path, _msg(
                "S-XC-003", path, f"changed product type or configuration list of {label} (was {base_link[oid][0]})",
                digest), [digest]))
    # 0c. round 8: target names reach command lines through $(TARGET_NAME) / $(PRODUCT_NAME). A hostile text is
    # S-XC-000 on every run; a new or changed name needs approval (S-XC-001), and the message says when it also misses
    # the PRODUCT_NAME text shape. Round 9: a miss alone is not reported again once the name is unchanged, so one
    # approval covers later commits (a danger is never approved: it stays S-XC-000).
    base_names = base_model.target_names() if base_model else {}
    for oid, names in model.target_names().items():
        miss = []
        for k, v in sorted(names.items()):
            why = target_name_danger(v)
            if not why and isinstance(v, str) and not v.strip():
                why = "is empty or blank"  # round 11: PRODUCT_NAME and TARGET_NAME are never empty
            if why:
                out.append(XFinding("S-XC-000", path, f"{path}: target {oid} {k} {why} (fail closed)"))
            elif not target_name_ok(v):
                miss.append(k)
        if names != base_names.get(oid):  # round 9: a shape miss alone is reported once, when new or changed
            lines = [_line(k, _val(names[k])) for k in sorted(names)]
            was = [_line(k, _val(v)) for k, v in sorted(base_names.get(oid, {}).items())]
            digest = H("S-XC-001", "target name", oid, *lines)
            out.append(XFinding("S-XC-001", path, _msg(
                "S-XC-001", path, f"new or changed target name or product name (object {oid}): {' '.join(lines)}"
                                  + (f" (was {' '.join(was)})" if was else "")
                                  + (f"; {', '.join(miss)} does not match the PRODUCT_NAME text shape" if miss else ""),
                digest), [digest]))
    # 1. build-time code objects: new or changed (per object, including owners)
    base_rec = base_model.build_records() if base_model else {}
    for oid, (kind, digest) in model.build_records().items():
        if oid not in base_rec or base_rec[oid][1] != digest:
            out.append(XFinding("S-XC-001", path, _msg("S-XC-001", path, f"new or changed {kind} (object {oid})", digest),
                                [digest]))
    # 1b. per-file compiler flags (build-file settings, synchronized-folder exception sets): new or changed
    base_ff = base_model.file_flags() if base_model else {}
    for oid, kv in sorted(model.file_flags().items()):
        prev = base_ff.get(oid, {})
        lines = [_line(k, _val(kv[k]) if k in kv else "<removed>") for k in sorted(set(kv) | set(prev))
                 if kv.get(k) != prev.get(k)]
        if lines:
            digest = H("S-XC-001", "file flags", oid, *lines)
            out.append(XFinding("S-XC-001", path, _msg(
                "S-XC-001", path, f"new or changed per-file compiler flags (object {oid}): {' '.join(lines)}",
                digest), [digest]))
    # 2. change-detected build settings, grouped per configuration and code
    base_watch = base_model.watched() if base_model else {}
    for cid, cur in sorted(model.watched().items()):
        prev = base_watch.get(cid, {})
        by_code: dict[str, list[str]] = {}
        for k in sorted(set(cur) | set(prev)):
            if cur.get(k) != prev.get(k):
                val = "<removed>" if k not in cur else cur[k]
                by_code.setdefault(_code_for(k), []).append(_line(k, val))
        name = model.cfg[cid][0]
        for code, lines in sorted(by_code.items()):
            digest = H(code, model.scope_text(cid), name, cid, *lines)
            out.append(XFinding(code, path, _msg(
                code, path, f"changed signing/build settings in {model.scope_text(cid)} configuration {name!r} "
                            f"({cid}): {' '.join(lines)}", digest), [digest]))
    # 3. state findings: hardened runtime
    flagged: set[str] = set()
    for cid, (name, bs, _o) in sorted(model.cfg.items()):
        for k, v in bs.items():
            if _base_key(k).upper() == HR_KEY and _val(v) not in INHERITED and v != "YES":
                ln = _line(k, _val(v))
                digest = H("S-XC-003", model.scope_text(cid), name, cid, ln)
                flagged.add(cid)
                out.append(XFinding("S-XC-003", path, _msg(
                    "S-XC-003", path, f"hardened runtime is not YES in {model.scope_text(cid)} configuration "
                                      f"{name!r} ({cid}): {ln}", digest), [digest], state=True))
    for cid, (name, bs, _o) in sorted(model.cfg.items()):
        kind, tname, ptype, _owner = model.scope.get(cid, ("orphan", cid, "", ""))
        if kind != "target" or cid in flagged:
            continue
        need = _exec_type(ptype)
        if cid in model.native_no_type:
            need = None  # a native target without a product type cannot be classified (fail closed)
        if need is False:
            continue
        v = _hr_value(bs)
        value = model.project_cfg.get(name) if (v is None or _val(v) in INHERITED) else _val(v)
        if need is None:
            ln = _line("productType", ptype)
            digest = H("S-XC-003", model.scope_text(cid), name, cid, ln)
            out.append(XFinding("S-XC-003", path, _msg(
                "S-XC-003", path, f"unknown product type for {model.scope_text(cid)} configuration {name!r} "
                                  f"({cid}); cannot tell if hardened runtime is required: {ln}", digest),
                [digest], state=True))
        elif value != "YES":
            ln = _line(HR_KEY, "<missing>" if value is None else value)
            digest = H("S-XC-003", model.scope_text(cid), name, cid, ln)
            out.append(XFinding("S-XC-003", path, _msg(
                "S-XC-003", path, f"{model.scope_text(cid)} configuration {name!r} ({cid}) does not set "
                                  f"{HR_KEY} = YES; flagged line: {ln}", digest), [digest], state=True))
    # 4. state findings: settings that create entitlements, and the entitlements file name
    for cid, (name, bs, _o) in sorted(model.cfg.items()):
        for k, v in bs.items():
            b = _base_key(k).upper()  # round 7: case-insensitive like the xcconfig checks
            val = _val(v)
            bad = False
            if b.startswith("RUNTIME_EXCEPTION_"):
                bad = val != "NO" and val not in INHERITED
            elif b == "ENABLE_APP_SANDBOX":
                bad = val != "YES" and val not in INHERITED
            if bad:
                ln = _line(k, val)
                digest = H("S-XC-004", model.scope_text(cid), name, cid, ln)
                out.append(XFinding("S-XC-004", path, _msg(
                    "S-XC-004", path, f"weakening entitlement setting in {model.scope_text(cid)} configuration "
                                      f"{name!r} ({cid}): {ln}", digest), [digest], state=True))
            if b == ENT_FILE_KEY and ent_path_problem(val):
                out.append(XFinding("S-XC-000", path, f"{path}: {ENT_FILE_KEY} {ent_path_problem(val)} so the "
                                                      f"gate can scan it (configuration {name!r} {cid}): {val}"))
    return out


def _local(tag: str) -> str:
    return tag.rsplit("}", 1)[-1] if isinstance(tag, str) else tag


def _strip_ns(root: ET.Element) -> None:
    for e in root.iter():
        e.tag = _local(e.tag)
        for a in list(e.attrib):
            if "}" in a:
                e.attrib[_local(a)] = e.attrib.pop(a)


def _canon_action(e: ET.Element) -> str:
    c = copy.copy(e)
    c.tail = None
    return ET.tostring(c, encoding="unicode")


def _xml_text(raw: bytes) -> str:
    """Decode an XML file the way the scanners need: UTF-8 only; no entities and no DOCTYPE with an
    internal subset."""
    if raw.startswith((b"\xff\xfe", b"\xfe\xff", b"\x00<", b"<\x00")):
        raise ParseError("not UTF-8 (UTF-16/32 byte marks)")
    try:
        text = raw.decode("utf-8-sig")
    except UnicodeDecodeError as exc:
        raise ParseError(f"not UTF-8: {exc}") from exc
    m = re.match(r"\s*<\?xml[^>]*encoding\s*=\s*[\"']([^\"']+)[\"']", text)
    if m and m.group(1).lower().replace("_", "-") not in ("utf-8", "utf8"):
        raise ParseError(f"XML encoding {m.group(1)!r} is not UTF-8")
    low = text.lower()
    if "<!entity" in low:
        raise ParseError("XML entity declarations are not allowed")
    if re.search(r"<!doctype[^>\[]*\[", low):
        raise ParseError("DOCTYPE with an internal subset is not allowed")
    return text


def _scheme_records(raw: bytes) -> list[tuple[tuple[str, str], str]]:
    """[((parent action, kind), canonical element text)] for pre/post actions, PathRunnable, DYLD_/LD_ variables."""
    text = _xml_text(raw)
    try:
        root = ET.fromstring(text.encode("utf-8"))
    except ET.ParseError as exc:
        raise ParseError(str(exc)) from exc
    _strip_ns(root)
    out = []

    def walk(e: ET.Element, trail: tuple[str, ...]) -> None:
        parent = trail[-1] if trail else ""
        for c in e:
            t = c.tag
            if t in ("PreActions", "PostActions"):
                for a in c.iter("ExecutionAction"):
                    out.append(((parent, t), _canon_action(a)))
            elif t == "PathRunnable":
                out.append(((parent, t), _canon_action(c)))
            elif t == "EnvironmentVariable" and re.match(r"(?i)(DYLD_|LD_)", c.attrib.get("key", "")):
                out.append(((parent, t), _canon_action(c)))
            walk(c, trail + (t,))
    walk(root, ())
    return out


def scan_scheme(path: str, raw: bytes, base_raw: bytes | None) -> list[XFinding]:
    try:
        recs = _scheme_records(raw)
    except ParseError as exc:
        return [XFinding("S-XC-000", path, f"{path}: cannot parse scheme file: {exc}")]
    base: set = set()
    if base_raw is not None:
        try:
            base = set(_scheme_records(base_raw))
        except ParseError:
            pass
    return [XFinding("S-XC-002", path, _msg("S-XC-002", path, f"new or changed scheme {k[1]} in {k[0] or 'scheme'}",
                                            sha(c)), [sha(c)])
            for k, c in recs if (k, c) not in base]


def _plist_keys_unique(text: str) -> None:
    root = ET.fromstring(text.encode("utf-8"))
    for d in root.iter("dict"):
        seen = set()
        for k in d.findall("key"):
            name = k.text or ""
            if name in seen:
                raise ParseError(f"duplicate entitlement key {name!r}")
            seen.add(name)


def _ent_dict(raw: bytes) -> dict:
    if raw.lstrip()[:8] == b"bplist00":
        # GATE-OD-002: Xcode writes XML, and the binary reader has none of the XML path's checks (duplicate keys,
        # odd characters). A binary entitlements file is refused (fail closed).
        raise ParseError("binary (bplist00) entitlements files are not accepted; Xcode writes XML")
    else:
        text = _xml_text(raw)
        if "<!--" in text:
            raise ParseError("comments are not allowed in entitlements")
        try:
            _plist_keys_unique(text)
        except ET.ParseError as exc:
            raise ParseError(str(exc)) from exc
        d = plistlib.loads(text.encode("utf-8"))
    if not isinstance(d, dict):
        raise ParseError("top level is not a dictionary")
    return d


def _ent_bad(k: str, v) -> bool:
    if k == ENT_SANDBOX:
        return v is not True  # false, a string, a number: anything but true is not a sandbox
    if k in ENT_BAD:
        return v is not False
    return k.startswith(ENT_BAD_PREFIX)


def _ent_text(v) -> str:
    return "true" if v is True else "false" if v is False else repr(v)


def scan_entitlements(path: str, raw: bytes, base_raw: bytes | None = None) -> list[XFinding]:
    try:
        d = _ent_dict(raw)
    except Exception as exc:  # noqa: BLE001 - any parser failure is fail-closed
        return [XFinding("S-XC-000", path, f"{path}: cannot parse entitlements: {type(exc).__name__}: {exc}")]
    out = []
    for k, v in d.items():
        if _ent_bad(k, v):
            ln = _line(k, _ent_text(v))
            digest = sha(ln)
            out.append(XFinding("S-XC-004", path, _msg("S-XC-004", path, f"weakening entitlement: {ln}", digest),
                                [digest], state=True))
    # removing the sandbox entitlement is a change that needs approval
    if base_raw is not None and ENT_SANDBOX not in d:
        try:
            if _ent_dict(base_raw).get(ENT_SANDBOX) is True:
                ln = _line(ENT_SANDBOX, "<removed>")
                out.append(XFinding("S-XC-004", path, _msg("S-XC-004", path, f"sandbox entitlement removed: {ln}",
                                                           sha(ln)), [sha(ln)]))
        except Exception:  # noqa: BLE001 - unparseable base: nothing to compare
            pass
    return out


# GATE-OD-003 (N2-1 / R2-1): only space and tab are white space outside a value, as in Xcode. Any other Unicode space
# before the key, between key and '=', in a condition or after '=' does not match, so the line gets S-XC-000 (fail closed).
_XCC_SETTING = re.compile(r"^[ \t]*([A-Za-z_][A-Za-z0-9_]*)[ \t]*((?:\[(?:[^\]\s]|[ \t])*\][ \t]*)*)=(?![ \t]*[^\S \t])[ \t]*(.*?)[ \t]*$")
# GATE-OD-003 round 2: directives use space and tab only, and nothing may follow the closing quote. A directive that does
# not match is S-XC-000. A condition holds no white space other than space and tab.
_XCC_INCLUDE = re.compile(r"^[ \t]*#include\??[ \t]+\"([^\"]*)\"[ \t]*$")


def xcc_trim(val: str) -> str:
    """Xcode removes exactly one trailing ';' and the white space before it (runner probe R11-1: `Demo;` and `Demo ;`
    give `Demo`, `Demo;;` gives `Demo;`). GATE-OD-002: the allow-list shape and the plain-SDK check read this value;
    digests and change sets keep the original text."""
    return val[:-1].rstrip(" \t") if val.endswith(";") else val


def _xcc_state_code(key: str, val: str) -> str | None:
    """Code of a state finding for an xcconfig setting (it is raised on every run while the line exists), or None."""
    u = key.upper()
    if u == HR_KEY:
        return "S-XC-003"
    if sdkroot_plain(key, xcc_trim(val).strip('"')):
        return None
    if watch_code(key):
        return watch_code(key)
    if u.startswith("RUNTIME_EXCEPTION_") or u == "ENABLE_APP_SANDBOX":
        return "S-XC-004"
    if dangerous_flag(val):  # any key: a flag can be moved into another key
        return "S-XC-001"
    return None


def _xcc_tracked(key: str, val: str) -> bool:
    """True for a setting that has a finding when it changes (state finding, or not on the allow-list)."""
    if _xcc_state_code(key, val):
        return True
    return not allowed_ok(key, xcc_trim(val))


def _xcc_directive_key(part: str) -> str:
    """A directive line for the order list: runs of space and tab outside the quotes become one space. The quoted file
    name is kept exactly as written (another space character or a different number of spaces is another file)."""
    segs = part.split('"')
    for i in range(0, len(segs), 2):
        segs[i] = re.sub(r"[ \t]+", " ", segs[i])
    return '"'.join(segs).strip(" ")


def _xcc_sequence(text: str) -> list[str]:
    """Ordered list of the directive lines (#include ...) and, for each tracked setting, its key and condition
    (not its value, which has its own finding). The order decides which setting wins, so a change of order or
    of the position of an include relative to a tracked setting is a change."""
    out = []
    for l in text.splitlines():
        part = l.split("//", 1)[0].strip(" \t")
        if part.startswith("#"):
            out.append(_xcc_directive_key(part))
            continue
        m = _XCC_SETTING.match(part)
        if m and _xcc_tracked(m.group(1), m.group(3)):
            out.append("set " + m.group(1) + re.sub(r"[ \t]+", "", m.group(2)))
    return out


def _xcc_value_lines(text: str) -> list[str]:
    """Ordered normalised lines (key, condition, value) of tracked settings."""
    out = []
    for l in text.splitlines():
        m = _XCC_SETTING.match(l.split("//", 1)[0])
        if m and _xcc_tracked(m.group(1), m.group(3)):
            out.append(f"{m.group(1)}{re.sub(chr(32), '', m.group(2))} = {m.group(3)};")
    return out


def _xcc_change_lines(text: str) -> set[str]:
    """Normalised settings that are change-detected and have no state finding: any name not on the allow-list
    (flag settings included)."""
    out = set()
    for l in text.splitlines():
        m = _XCC_SETTING.match(l.split("//", 1)[0])
        if m and _xcc_tracked(m.group(1), m.group(3)) and not _xcc_state_code(m.group(1), m.group(3)):
            out.add(f"{m.group(1)}{re.sub(chr(32), '', m.group(2))} = {m.group(3)};")
    return out


def scan_xcconfig(path: str, raw: bytes, base_raw: bytes | None = None, macho_blocked: bool = False) -> list[XFinding]:
    """Any xcconfig that sets a watched key is a state finding: an xcconfig can override the project file.
    A new, changed or removed setting whose name is not on the allow-list (XC-ALLOW-001), and a new, changed,
    removed or moved directive line or tracked setting, are change findings (an #include can pull in another
    file's settings)."""
    big = _too_big(path, raw, "xcconfig file")
    if big:
        return [big]
    if base_raw is not None and len(base_raw) > MAX_INPUT_BYTES:
        base_raw = None
    try:
        text = raw.decode("utf-8-sig")
    except UnicodeDecodeError as exc:
        return [XFinding("S-XC-000", path, f"{path}: cannot read xcconfig: not UTF-8: {exc}")]
    m0 = _LINE_ODD.search(text)
    if m0:
        return [XFinding("S-XC-000", path, f"{path}: character U+{ord(m0.group(0)):04X} that readers disagree on "
                                           "(a line end, NUL or another control character; only LF, CRLF and TAB "
                                           "are accepted)")]
    out = []
    for n, l in enumerate(text.splitlines(), 1):
        part = l.split("//", 1)[0]
        if not part.strip(" \t"):
            continue
        if part.lstrip(" \t").startswith("#"):
            m = _XCC_INCLUDE.match(part)
            inc = m.group(1) if m else None
            if inc is None:
                out.append(XFinding("S-XC-000", path, f"{path}:{n}: directive line cannot be parsed: only "
                                                      '#include "file.xcconfig" with space or tab is accepted, and '
                                                      "nothing may follow the closing quote (fail closed)"))
            elif inc.startswith("/") or ".." in inc.split("/") or "$" in inc or "<" in inc:
                out.append(XFinding("S-XC-000", path, f"{path}:{n}: xcconfig include cannot be resolved inside the "
                                                      "repository (fail closed)"))
            elif not inc.lower().endswith(".xcconfig"):
                out.append(XFinding("S-XC-000", path, f"{path}:{n}: xcconfig include must be a .xcconfig file the "
                                                      "gate can scan (fail closed)"))
            continue
        m = _XCC_SETTING.match(part)
        if not m:
            out.append(XFinding("S-XC-000", path, f"{path}:{n}: cannot parse xcconfig line (fail closed)"))
            continue
        key, cond, val = m.group(1), m.group(2), m.group(3)
        if no_set_problem(key):
            out.append(XFinding("S-XC-000", path, f"{path}:{n}: {key} {no_set_problem(key)}"))
            continue
        # Round 12 (R11-2): like Xcode's xcconfig parser, remove exactly one trailing ';' and the white space before it
        # before every value check. The digest below keeps the original text, so old approvals stay valid.
        tval = xcc_trim(val)
        if tval and (ord(tval[-1]) > 127 and (tval[-1].isspace() or unicodedata.category(tval[-1]) in ("Zs", "Zl", "Zp"))):
            # Xcode trims only space and tab; another Unicode space at the end would be read differently (fail closed)
            out.append(XFinding("S-XC-000", path, f"{path}:{n}: {key} ends with a Unicode space character that is not "
                                                  "space or tab (fail closed)"))
            continue
        why = checked_problems(key, tval, macho_blocked)  # every setting
        if why:
            out.append(XFinding("S-XC-000", path, f"{path}:{n}: {key} {'; '.join(why)} (fail closed)"))
            continue
        if key.upper() == ENT_FILE_KEY and ent_path_problem(tval.strip('"')):
            out.append(XFinding("S-XC-000", path, f"{path}:{n}: {ENT_FILE_KEY} {ent_path_problem(tval.strip(chr(34)))}"))
            continue
        code = _xcc_state_code(key, val) or _xcc_state_code(key, tval)
        if not code:
            continue  # other settings: change findings below
        ln = f"{key}{cond.strip()} = {val};"
        digest = H(code, path, ln)
        out.append(XFinding(code, path, _msg(code, path, f"xcconfig sets a watched setting (line {n}): {ln}",
                                             digest), [digest], state=True))
    base_text = ""
    if base_raw is not None:
        try:
            base_text = base_raw.decode("utf-8-sig")
        except UnicodeDecodeError:
            base_text = ""
    # settings that are not on the allow-list: any new, changed or removed line needs approval (change finding)
    head_f, base_f = _xcc_change_lines(text), _xcc_change_lines(base_text)
    f_add, f_del = sorted(head_f - base_f), sorted(base_f - head_f)
    if f_add or f_del:
        digest = H("S-XC-001", path, "flags", *["+" + x for x in f_add], *["-" + x for x in f_del])
        out.append(XFinding("S-XC-001", path, _msg(
            "S-XC-001", path, "new, changed or removed setting(s) that are not on the allow-list (flag settings "
                              "included): " + " ".join(["+" + x for x in f_add] + ["-" + x for x in f_del]),
            digest), [digest]))
    # directive lines and the position of tracked settings: any change needs approval (change finding)
    head_seq, base_seq = _xcc_sequence(text), _xcc_sequence(base_text)
    head_dir = set(x for x in head_seq if x.startswith("#"))
    base_dir = set(x for x in base_seq if x.startswith("#"))
    added, removed = sorted(head_dir - base_dir), sorted(base_dir - head_dir)
    if head_seq != base_seq and (added or removed or head_dir or base_dir):
        digest = H("S-XC-003", path, "include", *["+" + x for x in added], *["-" + x for x in removed],
                   "order", *head_seq)
        what = " ".join(["+" + x for x in added] + ["-" + x for x in removed]) or "(order or position changed)"
        out.append(XFinding("S-XC-003", path, _msg(
            "S-XC-003", path, f"new, changed, removed or moved xcconfig directive line(s): {what}", digest), [digest]))
    else:
        # Same lines, other order or count (swap, duplicate): the last assignment wins, so it is a change. Lines
        # that exist on one side only have their own findings above and are left out of this comparison.
        # Linear: each side is turned into a set once.
        hv, bv = _xcc_value_lines(text), _xcc_value_lines(base_text)
        hs, bs = set(hv), set(bv)
        hv, bv = [x for x in hv if x in bs], [x for x in bv if x in hs]
        if hv != bv:
            digest = H("S-XC-003", path, "order", *hv)
            out.append(XFinding("S-XC-003", path, _msg(
                "S-XC-003", path, "xcconfig setting lines reordered or duplicated (the last assignment wins)",
                digest), [digest]))
    return out


# ---------------------------------------------------------------- Swift package manifests (PKG-APPR-001)
# A manifest is Swift code, so it cannot be fully parsed here. The rule is narrow on purpose:
#   * Package.resolved: any change is a finding.
#   * Package.swift / Package@swift-*.swift: a finding only when (a) a "risky region" is new or changed
#     (dependencies, plugins, macros, unsafeFlags, binary targets, linker settings, flag-like strings,
#     string interpolation), or (b) the change adds any identifier or construct outside the known manifest
#     vocabulary below (#if, import of another module, Process, FileManager, let/func ...), or (c) the file
#     cannot be read as simple manifest text (fail closed).
#   * Plain target / source / path / resource list edits pass.
PKG_RISK_IDENTS = frozenset({
    "package", "plugin", "plugins", "macro", "binaryTarget", "unsafeFlags", "linkerSettings", "linkedLibrary",
    "linkedFramework", "buildTool", "command", "prebuildCommand", "buildCommand", "pluginUsage",
    "pkgConfig", "headerSearchPath"})
PKG_VOCAB = frozenset({
    "import", "PackageDescription", "Package", "name", "defaultLocalization", "platforms", "pkgConfig",
    "providers", "products", "dependencies", "targets", "swiftLanguageVersions", "swiftLanguageModes",
    "cLanguageStandard", "cxxLanguageStandard", "library", "executable", "type", "static", "dynamic",
    "automatic", "target", "executableTarget", "testTarget", "systemLibrary", "path", "exclude", "sources",
    "resources", "process", "copy", "embedInCode", "publicHeadersPath", "cSettings", "cxxSettings",
    "swiftSettings", "headerSearchPath", "define", "enableUpcomingFeature", "enableExperimentalFeature",
    "swiftLanguageVersion", "product", "byName", "condition", "when", "configuration", "debug", "release",
    "macOS", "iOS", "tvOS", "watchOS", "visionOS", "macCatalyst", "driverKit", "linux", "windows", "android",
    "wasi", "openbsd", "custom", "version", "targets", "traits", "c89", "c90", "c99", "c11", "gnu89", "gnu90",
    "gnu99", "gnu11", "cxx98", "cxx03", "cxx11", "cxx14", "cxx17", "cxx20", "gnucxx98", "gnucxx03", "gnucxx11",
    "gnucxx14", "gnucxx17", "gnucxx20", "v1", "v2", "v3", "v4", "v4_2", "v5", "v6", "swift", "tools", "version",
    "language", "interoperabilityMode", "C", "Cxx", "strictMemorySafety", "treatAllWarnings", "treatWarning",
    "error", "warning", "remove", "url", "from", "exact", "branch", "revision", "upToNextMajor",
    "upToNextMinor", "id", "range", "package"})
_PKG_VER = re.compile(r"v\d+(_\d+)*$")
_PKG_IDENT = re.compile(r"[A-Za-z_][A-Za-z0-9_]*")


class Unclassifiable(Exception):
    pass


def _pkg_tokens(raw: bytes) -> list[tuple[str, str]]:
    """Lex Swift manifest text into (kind, text) tokens: ident, str, punct. Comments are dropped. Raises
    Unclassifiable for anything not understood (fail closed)."""
    try:
        t = raw.decode("utf-8-sig")
    except UnicodeDecodeError as exc:
        raise Unclassifiable(f"not UTF-8: {exc}")
    if re.search(r"\r(?!\n)", t):
        raise Unclassifiable("a carriage return that is not part of CRLF (readers disagree on line ends)")
    out: list[tuple[str, str]] = []
    i, n = 0, len(t)
    while i < n:
        c = t[i]
        if c in " \t\n\r\v\f":
            i += 1
        elif t.startswith("//", i):
            j = i
            while j < n and t[j] not in "\r\n":  # Swift ends a // comment at CR as well as LF
                j += 1
            i = j
        elif t.startswith("/*", i):
            depth, i = 1, i + 2
            while depth:
                a, b = t.find("/*", i), t.find("*/", i)
                if b < 0:
                    raise Unclassifiable("unterminated block comment")
                if 0 <= a < b:
                    depth, i = depth + 1, a + 2
                else:
                    depth, i = depth - 1, b + 2
        elif c == '"' or (c == "#" and re.match(r'#+"', t[i:])):
            hashes = len(t[i:]) - len(t[i:].lstrip("#"))
            q = i + hashes
            multi = t.startswith('"""', q)
            open_q = '"""' if multi else '"'
            close = open_q + "#" * hashes
            esc = "\\" + "#" * hashes
            j = q + len(open_q)
            while True:
                if j >= n:
                    raise Unclassifiable("unterminated string")
                if t.startswith(close, j):
                    j += len(close)
                    break
                if t.startswith(esc, j):
                    if t.startswith("(", j + len(esc)):
                        k = t.find(")", j)
                        inner = t[j:k] if k >= 0 else ""
                        if k < 0 or '"' in inner or "(" in t[j + len(esc) + 1:k]:
                            raise Unclassifiable("complex string interpolation")
                        j = k + 1
                        continue
                    j += len(esc) + 1
                    continue
                if not multi and t[j] == "\n":
                    raise Unclassifiable("newline in string")
                j += 1
            out.append(("str", t[i:j]))
            i = j
        elif c == "`":
            j = t.find("`", i + 1)
            if j < 0:
                raise Unclassifiable("unterminated backtick identifier")
            out.append(("ident", t[i:j + 1]))
            i = j + 1
        elif c == "/" or (c == "#" and re.match(r"#+/", t[i:])):
            # Division, regex literals (`/x/`, `#/x/#`): a manifest needs none, and a regex literal can hide
            # code from this lexer (Swift 6 tools). Fail closed.
            raise Unclassifiable("a '/' outside strings and comments (regex literal or operator)")
        elif ord(c) > 127:
            raise Unclassifiable("non-ASCII character outside strings and comments")
        elif c == "#":
            m = _PKG_IDENT.match(t, i + 1)
            out.append(("ident", "#" + (m.group(0) if m else "")))
            i += 1 + (len(m.group(0)) if m else 0)
        else:
            m = _PKG_IDENT.match(t, i)
            if m:
                out.append(("ident", m.group(0)))
                i = m.end()
            elif c.isdigit():
                j = i
                while j < n and (t[j].isalnum() or t[j] in "._"):
                    j += 1
                out.append(("num", t[i:j]))
                i = j
            else:
                out.append(("punct", c))
                i += 1
    return out


def _pkg_region(toks: list[tuple[str, str]], i: int) -> tuple[int, str]:
    """From a risky identifier at i: through its balanced (...) group, or through its `: value`."""
    j = i + 1
    if j < len(toks) and toks[j][1] == "(":
        depth = 0
        while j < len(toks):
            depth += {"(": 1, ")": -1, "[": 1, "]": -1, "{": 1, "}": -1}.get(toks[j][1], 0) \
                if toks[j][0] == "punct" else 0
            j += 1
            if depth == 0:
                break
        if depth:
            raise Unclassifiable("unbalanced brackets")
    elif j < len(toks) and toks[j][1] == ":":
        j += 1
        depth = 0
        while j < len(toks):
            tk = toks[j]
            if tk[0] == "punct":
                if tk[1] in "([{":
                    depth += 1
                elif tk[1] in ")]}":
                    if depth == 0:
                        break
                    depth -= 1
                elif tk[1] == "," and depth == 0:
                    break
            j += 1
        if depth:
            raise Unclassifiable("unbalanced brackets")
    return j, "".join(x[1] for x in toks[i:j])


_OPEN, _CLOSE = "([{", ")]}"


def _pkg_match(toks: list[tuple[str, str]], i: int) -> int:
    """Index just after the bracket group that opens at i."""
    depth = 0
    j = i
    while j < len(toks):
        if toks[j][0] == "punct":
            depth += 1 if toks[j][1] in _OPEN else -1 if toks[j][1] in _CLOSE else 0
        j += 1
        if depth == 0:
            return j
    raise Unclassifiable("unbalanced brackets")


def _pkg_toplevel(toks: list[tuple[str, str]], unknown: dict[str, int]) -> set[int]:
    """Top-level declarations: only `import PackageDescription` and the exact binding `let package = Package(...)`
    are inside the vocabulary. Every other top-level token is counted as outside it (key "top-level:<token>"),
    so a manifest with helper variables, extra statements or a changed `package` is reviewed on any code change.
    Returns the indexes of the binding's own tokens (not counted as unknown identifiers)."""
    exempt: set[int] = set()
    i, n = 0, len(toks)
    texts = [t[1] for t in toks]
    while i < n:
        if texts[i:i + 2] == ["import", "PackageDescription"]:
            i += 2
        elif texts[i:i + 5] == ["let", "package", "=", "Package", "("]:
            exempt.add(i)
            i = _pkg_match(toks, i + 4)
        else:
            key = "top-level:" + texts[i]
            unknown[key] = unknown.get(key, 0) + 1
            i = _pkg_match(toks, i) if toks[i][0] == "punct" and texts[i] in _OPEN else i + 1
    return exempt


def _pkg_region_values(toks: list[tuple[str, str]], start: int, end: int) -> None:
    """Inside a risky region an identifier must be a member (`.name`) or an argument label (`name:`). A bare
    identifier used as a value hides what the region holds (a variable, a function call), so it fails closed."""
    for k in range(start, end):
        kind, text = toks[k]
        if kind != "ident" or text in ("true", "false", "nil"):
            continue
        if k > 0 and toks[k - 1][1] == "." or (k + 1 < len(toks) and toks[k + 1][1] == ":"):
            continue
        raise Unclassifiable(f"identifier {text!r} used as a value in a risky entry")


def _pkg_profile(raw: bytes | None) -> tuple[dict[str, int], dict[str, int]]:
    """(risky regions, counts of identifiers outside the vocabulary). Raises Unclassifiable."""
    if raw is None:
        return {}, {}
    toks = _pkg_tokens(raw)
    depth = 0
    for k, x in toks:
        if k == "punct" and x in "([{":
            depth += 1
        elif k == "punct" and x in ")]}":
            depth -= 1
            if depth < 0:
                raise Unclassifiable("unbalanced brackets")
    if depth:
        raise Unclassifiable("unbalanced brackets")
    regions: dict[str, int] = {}
    unknown: dict[str, int] = {}

    def add(d, key):
        d[key] = d.get(key, 0) + 1

    exempt = _pkg_toplevel(toks, unknown)
    i = 0
    while i < len(toks):
        kind, text = toks[i]
        if kind == "ident" and text in PKG_RISK_IDENTS and not (
                text == "package" and i + 1 < len(toks) and toks[i + 1][1] == "=" and
                i > 0 and toks[i - 1][1] == "let"):  # the usual `let package = Package(` binding
            j, reg = _pkg_region(toks, i)
            add(regions, reg)
            _pkg_region_values(toks, i + 1, j)
            i += 1  # keep scanning inside the region, so nested identifiers are also counted
            continue
        if kind == "ident" and text not in PKG_VOCAB and not _PKG_VER.match(text) and i not in exempt:
            add(unknown, text)
        elif kind == "str":
            if re.search(r"\\#*u\{", text):
                raise Unclassifiable("a \\u{...} escape in a string (it can spell a flag the check cannot see)")
            body = text.strip("#")
            body = body[1:] if not body.startswith('"""') else body[3:]
            if body.startswith("-") or re.search(r"\\#*\(", text) or "-Xlinker" in text:
                add(regions, "string:" + text)
        i += 1
    return regions, unknown


_TOOLS_VER = re.compile(r"\A\s*//\s*swift-tools-version\s*:?\s*([^\r\n]*)")


def classify_manifest_change(raw: bytes, base_raw: bytes | None) -> list[str]:
    """Reasons why a Package.swift change is risky (empty list = plain edit, passes)."""
    try:
        head_r, head_u = _pkg_profile(raw)
        base_r, base_u = _pkg_profile(base_raw)
        head_t = _pkg_tokens(raw)
        base_t = _pkg_tokens(base_raw) if base_raw is not None else []
    except Unclassifiable as exc:
        return [f"manifest cannot be classified safely ({exc})"]
    reasons = []
    for reg in sorted(set(head_r) | set(base_r)):
        if head_r.get(reg, 0) != base_r.get(reg, 0):
            reasons.append(f"risky entry new, changed or removed: {reg[:120]}")
    for ident in sorted(head_u):
        if head_u[ident] > base_u.get(ident, 0):
            reasons.append(f"construct outside the simple manifest vocabulary added: {ident}")
    if (head_u or base_u) and head_t != base_t:
        # Such a manifest cannot be classified, so any change to its code (comments ignored) is reviewed.
        reasons.append("manifest holds constructs outside the simple vocabulary and its code changed")
    tv = lambda b: (_TOOLS_VER.match(b.decode("utf-8-sig", errors="replace")) or [None, ""])[1].strip() \
        if b is not None else ""
    if base_raw is not None and tv(raw) != tv(base_raw):
        reasons.append("swift-tools-version line changed")
    return reasons


def scan_content_change(path: str, raw: bytes, base_raw: bytes | None) -> list[XFinding]:
    """Package.resolved and *.xctestplan: any change is reviewed. Package.swift / Package@swift-*.swift:
    only risky changes (PKG-APPR-001); unclear cases fail closed."""
    if base_raw is not None and base_raw == raw:
        return []
    low = path.rsplit("/", 1)[-1].lower()
    what = "new or changed Swift package lock file or test plan (can run code or load plugins at build time)"
    if low == "package.swift" or low.startswith("package@swift-"):
        reasons = classify_manifest_change(raw, base_raw)
        if not reasons:
            return []
        what = "risky Swift package manifest change (" + "; ".join(reasons[:3]) + \
            (f"; {len(reasons) - 3} more" if len(reasons) > 3 else "") + ")"
    digest = H("S-XC-001", path, hashlib.sha256(raw).hexdigest())
    return [XFinding("S-XC-001", path, _msg("S-XC-001", path, what, digest), [digest])]


def path_findings(all_paths, gitlinks=()) -> list[XFinding]:
    """Repository-wide ambiguity: names that differ only by case, a .pbxproj not named project.pbxproj inside
    an .xcodeproj, and Git submodules (not scanned, so not allowed)."""
    out: list[XFinding] = []
    seen: dict[str, str] = {}
    for p in sorted(all_paths):
        low = p.lower()
        if low in seen and seen[low] != p:
            out.append(XFinding("S-XC-000", p, f"{p}: differs only by case from {seen[low]} (ambiguous on macOS)"))
        seen.setdefault(low, p)
        parts = low.split("/")
        if parts[-1].endswith(".pbxproj") and len(parts) > 1 and parts[-2].endswith(".xcodeproj") \
                and p.rsplit("/", 1)[-1] != "project.pbxproj":
            out.append(XFinding("S-XC-000", p, f"{p}: a project file inside .xcodeproj must be named exactly "
                                               "project.pbxproj"))
    for g in gitlinks:
        out.append(XFinding("S-XC-000", g, f"{g}: Git submodules are not scanned and are not allowed"))
    return out


def deleted_findings(deleted) -> list[XFinding]:
    """Deleting Package.resolved, a test plan, a version-specific manifest (Package@swift-*.swift) or an
    entitlements file is a change: SwiftPM would resolve fresh versions or fall back to another manifest, and the
    app would lose or move its entitlements. (Deleting Package.swift itself breaks the build and is no finding.)"""
    out = []
    for path in sorted(deleted):
        low = path.rsplit("/", 1)[-1].lower()
        if low == "package.resolved" or low.endswith(".xctestplan") or (
                low.startswith("package@swift-") and low.endswith(".swift")):
            code = "S-XC-001"
        elif low.endswith(".entitlements"):
            code = "S-XC-004"
        else:
            continue
        digest = H(code, path, "deleted")
        out.append(XFinding(code, path, _msg(code, path, "file deleted (or moved away)", digest), [digest]))
    return out


def scan(files: dict[str, bytes | None], base_files: dict[str, bytes | None],
         all_paths=(), gitlinks=(), deleted=()) -> list[XFinding]:
    """files: head content per path (None = unreadable, fail closed). base_files: content at the base.
    all_paths: every tracked path (for the case-collision check); gitlinks: submodule paths."""
    out: list[XFinding] = path_findings(all_paths, gitlinks) + deleted_findings(deleted)
    blocked = macho_dir_present(list(all_paths) + list(files))  # any path segment named like a Mach-O token
    tracked = set(all_paths) | set(files)
    for path in sorted(files):
        raw = files[path]
        low = path.rsplit("/", 1)[-1].lower()
        if raw is None:
            out.append(XFinding("S-XC-000", path, f"{path}: content unreadable (fail closed)"))
        elif low.endswith(".pbxproj"):
            out += scan_pbxproj(path, raw, base_files.get(path), blocked, tracked)
        elif low.endswith(".xcscheme"):
            out += scan_scheme(path, raw, base_files.get(path))
        elif low.endswith(".entitlements"):
            out += scan_entitlements(path, raw, base_files.get(path))
        elif low.endswith(".xcconfig"):
            out += scan_xcconfig(path, raw, base_files.get(path), blocked)
        elif low.endswith(".xctestplan") or low in XCODE_NAMES or low.startswith("package@swift-"):
            out += scan_content_change(path, raw, base_files.get(path))
    return out
