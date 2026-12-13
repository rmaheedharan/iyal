"""Black-box tests for the round 5 fixes of the Xcode checks (GATE-OD-001, re-review of 8c56393).

Groups: response and config files in flag values, tool and toolchain settings, per-file compiler flags, option
matching, xcconfig line order, the decision-log Status allow-list, base configuration paths, escaping of log
text, code ownership of the project file.

Hostile inputs are built at runtime from small pieces. Nothing is ever run: the gate only reads text. URLs and
paths use the `.invalid` TLD or `/tmp`.

# covers: ENG-BOOT-004
# covers: ENG-BOOT-007
"""
import re
import sys
import unittest
from pathlib import Path

from gate_harness import PROTECTED_GLOBS, codeowners_text
from test_neg_xcode import PBX, pbx
from test_neg_xcode_inputs import add_config_attr, insert_objects
from test_neg_xcode_round3 import CFG
from test_neg_xcode_round4 import R4Case, app, pbx_key

REPO = Path(__file__).resolve().parents[2]


# The 60 decision IDs accepted in project/DECISION_LOG.md on 2026-12-08, before the later owner decisions.
# A fixed floor, not a count: later acceptances are fine, a drop of one of these is a bug.
ACCEPTED_BASELINE = frozenset("""
AC-NEW-001 AC-NEW-002 AC-PRI-001 ADR-007 APPROVERS-001 AUTO-RUN-001 BASELINE-001 BOT-VERIFY-001 BRANCH-001
BRAND-001 C18-QUIT-001 C18-QUIT-002 CODEOWNERS-001 CONTRACT-V0 CONTRIB-001 D-01 D-02 D-03 D-04 D-05 D-06 D-07
D-08 D-10 DEC-METHOD-001 DOC-EXC-001 DOC-SEC-001 DR-K8 DR-K8-PARSER-001 DR-K8-PARSER-002 ENV-001 GATE-001
GATE-CLAR-001 GATE-FIX-002 GATE-OD-001 GATE-REVIEW-001 GATE-REVIEW-002 LEAD-004 NEW-SESSION-001 PKG-APPR-001
REQGAP-001 REQGAP-002 REQGAP-003 REQGAP-004 REQGAP-005 REVIEW-001 SEC-CTRL-002 SEC-NOTES-001 SEC-R4 SWF-RW-001
TD-019 TEAM-001 TEAM-002 TEAM-003 TEAM-004 TEAM-005 TEAM-006 TOOL-001 UX-P-2 XC-EXC-001
""".split())

_VOIDING_WORDS = ("not ", "pending", "supersed", "?", "reject", "revers", "rescind", "overrul", "tentative",
                  "conditional", "tbd", "veto", "denied", "unapproved", "maybe")


def simple_accepted_ids(text):
    """Independent, deliberately plain reading of the decision log (not the gate's code).

    A table row counts when its first cell is one ID (capital letters, digits, dashes, ending in a digit), the cell
    under the table's `Status` header starts with ACCEPTED (bold marks ignored) and holds none of the voiding words
    above anywhere. The last row for an ID wins. Rows in HTML comments or code fences are skipped. It is stricter than
    the gate about words, so a difference means one of the two is wrong.
    """
    text = re.sub(r"<!--.*?-->", "", text, flags=re.S)
    last, col, fence = {}, None, False
    for line in text.splitlines():
        if line.lstrip().startswith(("```", "~~~")):
            fence = not fence
            continue
        if fence or not line.strip():
            continue  # a blank line does not end a table here
        if not line.lstrip().startswith("|"):
            col = None  # other text ends the table
            continue
        flat = re.sub(r"`[^`]*`", lambda m: m.group(0).replace("|", "/"), line.strip()).replace("\\|", "/")
        cells = [c.strip() for c in flat.strip("|").split("|")]
        if cells[0].strip("*_` ").lower() == "id":
            names = [c.strip("*_` ").lower() for c in cells]
            col = names.index("status") if "status" in names else None
            continue
        m = re.fullmatch(r"[*_` ]*([A-Z][A-Z0-9-]*[0-9])[*_` ]*", cells[0])
        if not m:
            continue
        status = cells[col].replace("**", "").strip() if col is not None and col < len(cells) else ""
        low = status.lower()
        last[m.group(1)] = status.startswith("ACCEPTED") and not any(w in low for w in _VOIDING_WORDS)
    return {i for i, ok in last.items() if ok}
DQ = '"'
ESC = chr(27)
BS_Q = chr(92) + DQ  # a backslash and a quote


def _import(name):
    sys.path.insert(0, str(REPO / "tooling" / "spec"))
    try:
        return __import__(name)
    finally:
        sys.path.pop(0)


def build_file(settings, suffix="BF01"):
    from test_neg_xcode import oid
    return (f"\t\t{oid(suffix)} = {{\n\t\t\tisa = PBXBuildFile;\n\t\t\tfileRef = {oid('R001')};\n"
            f"\t\t\tsettings = {{{settings}}};\n\t\t}};\n")


def exception_set(pairs, suffix="X001"):
    from test_neg_xcode import oid
    body = "".join(f'"{k}" = "{v}"; ' for k, v in pairs)
    return (f"\t\t{oid(suffix)} = {{\n\t\t\tisa = PBXFileSystemSynchronizedBuildFileExceptionSet;\n"
            f"\t\t\tadditionalCompilerFlagsByRelativePath = {{{body}}};\n"
            f"\t\t\tmembershipExceptions = (m.c, );\n\t\t\ttarget = {oid('F001')};\n\t\t}};\n")


GROUPS = ("\t\t{g1} = {{\n\t\t\tisa = PBXGroup;\n\t\t\tchildren = ({r});\n\t\t\tpath = \"{gp}\";\n"
          "\t\t\tsourceTree = \"<group>\";\n\t\t}};\n"
          "\t\t{r} = {{\n\t\t\tisa = PBXFileReference;\n\t\t\tpath = \"{fp}\";\n\t\t\tsourceTree = \"<group>\";\n\t\t}};\n")


def with_ref(group_path, file_path):
    """(project text with a base configuration reference below a group, the same without the reference)."""
    from test_neg_xcode import oid
    plain = insert_objects(pbx(), GROUPS.format(g1=oid("G001"), r=oid("R001"), gp=group_path, fp=file_path))
    return add_config_attr(plain, "C101", f"baseConfigurationReference = {oid('R001')};"), plain


# ---------------------------------------------------------------------------------------------------------
class TestResponseAndConfigFiles(R4Case):
    """Item 1: a word or comma part that starts with @, and clang config-file options, are S-XC-000."""

    def test_at_parts_and_config_options_are_S_XC_000_in_both_file_types(self):
        for key, val in (("OTHER_LDFLAGS", "-Wl,@Config/ld.rsp"), ("OTHER_LDFLAGS", "-Wl,-x,@Config/ld.rsp"),
                         ("OTHER_LDFLAGS", "-Wl,-rpath,@rpath"), ("OTHER_LDFLAGS", "-Xlinker @Config/ld.rsp"),
                         ("OTHER_CFLAGS", "--config=Config/evil.cfg"), ("OTHER_CFLAGS", "--config Config/evil.cfg"),
                         ("OTHER_CFLAGS", "--config-system-dir=Config"), ("OTHER_CFLAGS", "--config-user-dir=Config"),
                         ("OTHER_CFLAGS", "-Wl,--config=Config/evil.cfg"), ("OTHER_CFLAGS", "-Xclang --config=x"),
                         ("CC", "--config=Config/evil.cfg")):
            with self.subTest(key=key, value=val):
                self.both(key, val, "S-XC-000")

    def test_mach_o_path_tokens_after_rpath_are_not_response_files(self):
        for val in ("-Wl,-rpath,@executable_path/../Frameworks", "-Wl,-rpath,@loader_path/x",
                    "-Wl,-install_name,@rpath/libx.dylib"):
            with self.subTest(value=val):
                self.both("OTHER_LDFLAGS", val, "S-XC-001", absent=("S-XC-000",))


# ---------------------------------------------------------------------------------------------------------
class TestToolAndToolchainSettings(R4Case):
    """Item 2: tool, linker and toolchain settings are change-detected and checked; SRCROOT/PROJECT_DIR cannot be set."""

    TOOLS = ("ALTERNATE_LINKER", "CLANG_ALTERNATE_LINKER", "SWIFTC_ALTERNATE_LINKER", "TAPI_EXEC", "DOCC_EXEC",
             "CLANG_ANALYZER_EXEC", "MODULES_VERIFIER_EXEC", "SYMBOL_GRAPH_EXTRACTOR_EXEC", "IBC_EXEC",
             "ASSETCATALOG_EXEC", "PBXCP_STRIP_TOOL", "SWIFT_RESOURCE_DIR", "TOOLCHAINS", "LINKER_DRIVER", "YACC",
             "LEX", "DEVELOPER_DIR", "PATH")

    def test_a_new_value_is_an_S_XC_001_change_finding_in_both_file_types(self):
        for key in self.TOOLS + ("DT_TOOLCHAIN_DIR", "SDKROOT"):
            with self.subTest(key=key):
                self.both(key, "$(SRCROOT)/tools/x" if key in self.TOOLS else "/tmp/x", "S-XC-001",
                          absent=("S-XC-000",))

    def test_a_foreign_variable_is_S_XC_000(self):
        for key in self.TOOLS:
            with self.subTest(key=key):
                self.both(key, "$(MYVAR)/x", "S-XC-000")

    def test_response_file_and_quote_are_S_XC_000(self):
        for key in ("ALTERNATE_LINKER", "TAPI_EXEC", "TOOLCHAINS", "PATH"):
            with self.subTest(key=key):
                self.both(key, "@Config/x.rsp", "S-XC-000")
                self.both(key, "a" + BS_Q + "b", "S-XC-000")

    def test_conditional_keys_are_covered(self):
        self.both("ALTERNATE_LINKER[sdk=macosx*]", "$(SRCROOT)/tools/x", "S-XC-001", absent=("S-XC-000",))

    def test_an_unchanged_value_is_not_a_finding_in_the_project_file(self):
        for key in ("ALTERNATE_LINKER", "TAPI_EXEC", "SDKROOT"):
            with self.subTest(key=key):
                text = app((key, '"/tmp/x"'))
                self.assertAllow(self.probe(text, base_text=text))

    def test_a_changed_value_is_a_finding(self):
        p = self.probe(app(("TAPI_EXEC", '"/tmp/y"')), base_text=app(("TAPI_EXEC", '"/tmp/x"')))
        self.assertHas(p, "S-XC-001")

    def test_setting_srcroot_or_project_dir_is_S_XC_000(self):
        for key in ("SRCROOT", "PROJECT_DIR"):
            with self.subTest(key=key):
                self.both(key, "-external-plugin-path /tmp#/tmp/s", "S-XC-000")
                self.both(key, "x", "S-XC-000")

    def test_the_allowed_variables_still_work_in_flag_values(self):
        self.both("OTHER_LDFLAGS", "-L$(SRCROOT)/x -L$(PROJECT_DIR)/y", "S-XC-001", absent=("S-XC-000",))


# ---------------------------------------------------------------------------------------------------------
class TestPerFileCompilerFlags(R4Case):
    """Item 3: COMPILER_FLAGS in build-file settings and additionalCompilerFlagsByRelativePath."""

    def _bf(self, flags, suffix="BF01"):
        return insert_objects(pbx(), build_file(f"COMPILER_FLAGS = {flags}; ", suffix))

    def _ex(self, pairs):
        return insert_objects(pbx(), exception_set(pairs))

    def test_new_build_file_flags_are_an_S_XC_001_change_finding(self):
        p = self.probe(self._bf('"-fno-objc-arc"'))
        self.assertHas(p, "S-XC-001")
        self.assertIn("per-file compiler flags", p.stderr)
        self.assertLacks(p, "S-XC-000")

    def test_unchanged_build_file_flags_are_clean(self):
        self.assertAllow(self.probe(self._bf('"-fno-objc-arc"'), base_text=self._bf('"-fno-objc-arc"')))

    def test_changed_build_file_flags_are_a_finding(self):
        p = self.probe(self._bf('"-fplugin=tools/x.dylib"'), base_text=self._bf('"-fno-objc-arc"'))
        self.assertHas(p, "S-XC-001")

    def test_build_file_flags_with_variable_response_file_or_quote_are_S_XC_000(self):
        for flags in ('"$(MYF)"', '"@Config/x.rsp"', '"-Wl,@Config/x.rsp"', '"--config=x"', '"-B' + BS_Q + 'x"'):
            with self.subTest(flags=flags):
                self.assertHas(self.probe(self._bf(flags)), "S-XC-000")

    def test_allowed_variables_are_findings_not_failures(self):
        p = self.probe(self._bf('"-I$(SRCROOT)/inc"'))
        self.assertHas(p, "S-XC-001")
        self.assertLacks(p, "S-XC-000")

    def test_attributes_alone_are_not_flags(self):
        text = insert_objects(pbx(), build_file("ATTRIBUTES = (Weak, ); "))
        self.assertAllow(self.probe(text))

    def test_exception_set_flags_new_changed_unchanged(self):
        new = self._ex([("m.c", "-fplugin=tools/x.dylib")])
        p = self.probe(new)
        self.assertHas(p, "S-XC-001")
        self.assertIn("additionalCompilerFlagsByRelativePath", p.stderr)
        self.assertAllow(self.probe(new, base_text=new))
        self.assertHas(self.probe(self._ex([("m.c", "-fno-integrated-as -Btools")]), base_text=new), "S-XC-001")

    def test_every_value_of_an_exception_set_is_judged(self):
        text = self._ex([("a.c", "-DOK"), ("b.c", "$(MYF)"), ("c.c", "@x.rsp")])
        p = self.probe(text)
        self.assertHas(p, "S-XC-000")
        self.assertIn("b.c", p.stderr)
        self.assertIn("c.c", p.stderr)

    def test_a_second_flag_in_an_already_flagged_object_is_a_finding(self):
        base = self._ex([("a.c", "-DOK")])
        self.assertHas(self.probe(self._ex([("a.c", "-DOK"), ("b.c", "-DB")]), base_text=base), "S-XC-001")


# ---------------------------------------------------------------------------------------------------------
class TestOptionMatching(unittest.TestCase):
    """Item 4: per word, quote characters removed, substring match, words starting with '-' only."""

    @classmethod
    def setUpClass(cls):
        cls.x = _import("xcode_checks")

    def test_tool_and_plugin_options_are_dangerous(self):
        for val in ("-use-ld=x", "-ld-path=x", "-external-plugin-path x#y", "-in-process-plugin-server-path x",
                    "-load-resolved-plugin a#b#c", "-mllvm=-load=x", "-ccc-install-dir x", "-load-pass-plugin=x",
                    "-fuse-ld=x", "--ld-path=x", "-fplugin=x", "-fpass-plugin=x", "-Xfrontend -x", "-Xclang -load",
                    "-Wl,-lto_library,x", "-tools-directory x", "--prefix=x", "-Btools", "-B/tmp/x",
                    DQ + "-Xfrontend" + DQ, "'-fplugin=x'", "-Wl,-load,x", "-Xlinker -load-x"):
            with self.subTest(value=val):
                self.assertTrue(self.x.dangerous_flag(val))

    def test_plain_values_and_bundle_ids_are_not(self):
        for val in ("org.x.app-plugins", "-lfoo", "-DDEBUG", "-Wl,-bundle", "$(inherited)", "-L$(SRCROOT)/x",
                    "com.example.use-ld", "-framework Foundation", "-O2"):
            with self.subTest(value=val):
                self.assertFalse(self.x.dangerous_flag(val))


class TestDangerousWordsInOtherKeys(R4Case):
    def test_dangerous_words_in_a_non_flag_setting_are_found(self):
        for val in ("-use-ld=tools/ld", "-ccc-install-dir tools", "-external-plugin-path /tmp#/tmp/s"):
            with self.subTest(value=val):
                self.both("MYF", val, "S-XC-001")


# ---------------------------------------------------------------------------------------------------------
class TestXcconfigLineOrder(R4Case):
    """Item 5: the order of checked and flag lines is compared with or without includes."""

    def _run(self, base_text, head_text):
        sb, base = self.project(extra={CFG: base_text})
        return self.change(sb, base, CFG, head_text)

    def test_swapping_two_lines_of_the_same_flag_key_is_a_finding(self):
        p = self._run("OTHER_SWIFT_FLAGS = -DA\nOTHER_SWIFT_FLAGS = -DB\n",
                      "OTHER_SWIFT_FLAGS = -DB\nOTHER_SWIFT_FLAGS = -DA\n")
        self.assertHas(p, "S-XC-003")
        self.assertIn("reordered or duplicated", p.stderr)

    def test_a_duplicated_line_is_a_finding(self):
        p = self._run("OTHER_SWIFT_FLAGS = -DA\nOTHER_SWIFT_FLAGS = -DB\n",
                      "OTHER_SWIFT_FLAGS = -DA\nOTHER_SWIFT_FLAGS = -DB\nOTHER_SWIFT_FLAGS = -DA\n")
        self.assertHas(p, "S-XC-003")
        self.assertIn("reordered or duplicated", p.stderr)

    def test_swapping_hardened_runtime_lines_is_a_finding(self):
        p = self._run("ENABLE_HARDENED_RUNTIME = NO\nENABLE_HARDENED_RUNTIME = YES\n",
                      "ENABLE_HARDENED_RUNTIME = YES\nENABLE_HARDENED_RUNTIME = NO\n")
        self.assertHas(p, "S-XC-003")
        self.assertIn("reordered or duplicated", p.stderr)

    def test_swapping_a_flag_line_with_a_dangerous_line_is_a_finding(self):
        p = self._run("OTHER_SWIFT_FLAGS = -Onone\nOTHER_SWIFT_FLAGS = -use-ld=tools/ld\n",
                      "OTHER_SWIFT_FLAGS = -use-ld=tools/ld\nOTHER_SWIFT_FLAGS = -Onone\n")
        self.assertIn("reordered or duplicated", p.stderr)

    def test_unchanged_lines_and_other_settings_are_not_an_order_finding(self):
        p = self._run("OTHER_SWIFT_FLAGS = -DA\nPRODUCT_NAME = X\nOTHER_SWIFT_FLAGS = -DB\n",
                      "// c\nOTHER_SWIFT_FLAGS = -DA\nPRODUCT_NAME = Y\n\nOTHER_SWIFT_FLAGS = -DB\n")
        self.assertNotIn("reordered", p.stderr)

    def test_a_new_line_is_not_an_order_finding(self):
        p = self._run("OTHER_SWIFT_FLAGS = -DA\n", "OTHER_SWIFT_FLAGS = -DA\nOTHER_SWIFT_FLAGS = -DB\n")
        self.assertNotIn("reordered", p.stderr)
        self.assertHas(p, "S-XC-001")


# ---------------------------------------------------------------------------------------------------------
class TestStatusAllowList(unittest.TestCase):
    """Item 6: only the tails the logs already use count after ACCEPTED."""

    EM = chr(0x2014)

    @classmethod
    def setUpClass(cls):
        cls.gate = _import("gate")

    def test_other_tails_void_the_acceptance(self):
        em = self.EM
        for tail in ("unapproved", "tentative", "conditional on legal", "TBD", "to be confirmed", "under review",
                     "never", "deferred", "blocked", "waiting on owner", "PENDING_OWNER", "notyet", "denied",
                     "declined", "vetoed", "WIP", "rescinded", "reversed", "tentatively", "until legal agrees"):
            for sep in (em + " ", "- ", "; ", ": "):
                with self.subTest(tail=tail, sep=sep):
                    self.assertFalse(self.gate._status_accepted(f"ACCEPTED {sep}{tail}".replace(" ;", ";")))

    def test_non_ascii_look_alikes_void_the_acceptance(self):
        em, cy = self.EM, chr(0x043E)
        for cell in (f"ACCEPTED {em} n{cy}t", "ACCEPTED (owner, 2026-12-07) " + em + " audit first" + cy,
                     "ACCEPTED (own" + cy + "r)", "ACCEPTED " + chr(0x2013) + " audit first",
                     chr(0x0410) + "CCEPTED", "ACCEPTED (owner)" + chr(0x200B)):
            with self.subTest(cell=cell):
                self.assertFalse(self.gate._status_accepted(cell))

    def test_every_tail_of_the_real_logs_still_counts(self):
        em = self.EM
        for cell in ("ACCEPTED", "ACCEPTED (Arul, team-level design)",
                     "ACCEPTED (architecture); minimum OS = working assumption, confirm at SPK-TOOL-01",
                     "ACCEPTED (bootstrap) " + em + " reviews say CHANGES REQUIRED before merge to `main` / M0-10",
                     "ACCEPTED (human mandate, 2026-12-06 session prompt)", "ACCEPTED (owner, 2026-12-06)",
                     "ACCEPTED (owner, 2026-12-06) " + em + " Kaviya's option",
                     "ACCEPTED (owner, 2026-12-06) " + em + " audit first",
                     "ACCEPTED (owner, 2026-12-06) " + em + " team adds the paths to CODEOWNERS",
                     "ACCEPTED (owner, 2026-12-06) " + em + " temporary; list may only shrink; Kaviya proposes "
                     "priorities for owner approval",
                     "ACCEPTED (owner, 2026-12-06), provisional",
                     "ACCEPTED (owner, 2026-12-06): CI uses Xcode 26.6 on `macos-26`, minimum macOS 26; no Xcode "
                     "27-only features until GitHub ships Xcode 27",
                     'ACCEPTED (owner: "choose the best recommended path")', "ACCEPTED (partial)", "ACCEPTED (same)",
                     "ACCEPTED (scoped-review behaviour to be verified on first PRs)", "ACCEPTED (team)",
                     "ACCEPTED (team, technical)", "ACCEPTED (team, technical) " + em + " conditions open",
                     "ACCEPTED (team; stricter wording of an owner-accepted condition)", "ACCEPTED (verified)",
                     "ACCEPTED (working assumption)", "ACCEPTED WITH CONDITIONS (owner, 2026-12-06)",
                     "ACCEPTED WITH CONDITIONS (team, technical)", "ACCEPTED as confirmed existing requirement",
                     "**ACCEPTED**"):
            with self.subTest(cell=cell):
                self.assertTrue(self.gate._status_accepted(cell))

    def test_a_negative_note_still_voids(self):
        for cell in ("ACCEPTED (not approved)", "ACCEPTED (pending)", "ACCEPTED (superseded by X)", "ACCEPTED (?)"):
            with self.subTest(cell=cell):
                self.assertFalse(self.gate._status_accepted(cell))

    def test_the_real_log_of_this_branch_accepts_the_same_set(self):
        log = (REPO / "project" / "DECISION_LOG.md")
        if log.is_file():
            got = self.gate.decision_log_accepted(REPO)
            # (a) nothing accepted on 2026-12-08 may be dropped. New owner decisions only add to the set.
            self.assertEqual(ACCEPTED_BASELINE - got, set())
            # (b) the gate agrees with a simpler, stricter reading of the table rows (no pinned count).
            self.assertEqual(got, simple_accepted_ids(log.read_text(encoding="utf-8")))


# ---------------------------------------------------------------------------------------------------------
class TestBaseConfigurationPath(R4Case):
    """Item 7: a path part that starts with / or ~ is S-XC-000, also below a group."""

    def _with_ref(self, group_path, file_path):
        return with_ref(group_path, file_path)

    def test_absolute_or_home_parts_are_S_XC_000(self):
        for gp, fp in (("Config", "/etc/x.xcconfig"), ("Config", "~/x.xcconfig"), ("/etc", "x.xcconfig"),
                       ("~", "x.xcconfig"), ("Config", "~x.xcconfig")):
            with self.subTest(group=gp, file=fp):
                head, plain = self._with_ref(gp, fp)
                self.assertHas(self.probe(head, base_text=plain), "S-XC-000")

    def test_a_plain_relative_path_is_not_S_XC_000(self):
        head, plain = self._with_ref("Config", "App.xcconfig")
        # Round 7: the file must be tracked in the snapshot (SRCROOT is App/); only then is the path accepted.
        self.assertLacks(self.probe(head, base_text=plain, extra={"App/Config/App.xcconfig": "\n"}), "S-XC-000")


# ---------------------------------------------------------------------------------------------------------
class TestEscapingAndToml(R4Case):
    """Items 8 and 9."""

    def test_control_characters_in_a_value_do_not_reach_the_log(self):
        sb, base = self.project()
        sb.write(CFG, f"CODE_SIGN_IDENTITY = Apple {ESC}[2K{ESC}[1Gok\n")
        sb.commit_all("change")
        p = sb.run(["static", "--base", base])  # GATE-OD-003: kept on the full gate (the log and the report)
        # Round 8: a control character anywhere in an xcconfig is S-XC-000 (NUL and the other C0 controls). The log
        # still must not carry the raw character.
        self.assertHas(p, "S-XC-000")
        self.assertNotIn(ESC, p.stderr)
        self.assertIn("U+001B", p.stderr)
        self.assertNotIn(ESC, "".join(f["message"] for f in p.report["findings"]))

    def test_printable_escapes_controls_bidi_and_surrogates(self):
        gate = _import("gate")
        out = gate._printable("a" + ESC + "b\n‮c" + "\ud800" + "é")
        self.assertEqual(out, "a\\x1bb\\x0a\\u202ec\\ud800é")

    def test_a_lone_surrogate_cannot_be_quoted_as_toml(self):
        gate = _import("gate")
        with self.assertRaises(ValueError):
            gate._toml_quote("a\ud800b")
        self.assertEqual(gate._toml_quote("oké"), '"ok\\U000000E9"')

    def test_resolve_path_builds_the_parent_map_once(self):
        x = _import("xcode_checks")
        head, _ = with_ref("Config", "App.xcconfig")
        model = x.Model(x.parse_pbxproj(head.encode()))

        class Counting(dict):
            calls = 0

            def items(self):
                Counting.calls += 1
                return super().items()

        model.objs = Counting(model.objs)
        from test_neg_xcode import oid
        for _ in range(3):
            self.assertEqual(model.resolve_path(oid("R001")), "Config/App.xcconfig")
        self.assertEqual(Counting.calls, 0)


# ---------------------------------------------------------------------------------------------------------
class TestCodeOwnership(R4Case):
    """Item 10 and CODEOWNERS-004: the project file and the decision log are code-owned and protected."""

    def _owned(self, glob, line):
        self.assertIn(glob, PROTECTED_GLOBS)
        self.assertIn(line, (REPO / ".github/CODEOWNERS").read_text().splitlines())
        sb = self.sandbox(codeowners=False, commit=False)
        sb.write(".github/CODEOWNERS", codeowners_text(skip=(glob,)))
        sb.commit_all()
        p = sb.run(["pr", "--base", "HEAD"])
        self.assertIn("S-PP-002", p.codes, p.stderr)
        self.assertTrue(any(glob in f["message"] or glob in f["ref"]
                            for f in p.report["findings"] if f["code"] == "S-PP-002"), p.stderr)
        self.assertNoCode(self.sandbox().run(["pr", "--base", "HEAD"]), "S-PP-002")

    def test_decision_log_is_code_owned_and_in_the_protected_list(self):
        self._owned("project/DECISION_LOG.md", "/project/DECISION_LOG.md @rmaheedharan")

    def test_pbxproj_is_code_owned_and_in_the_protected_list(self):
        self._owned("**/*.pbxproj", "**/*.pbxproj @rmaheedharan")

    def test_gate_and_harness_lists_agree_on_pbxproj(self):
        sc = _import("static_checks")
        self.assertIn("**/*.pbxproj", sc.PROTECTED_GLOBS)
        self.assertEqual(sorted(sc.PROTECTED_GLOBS), sorted(PROTECTED_GLOBS))

    def test_decisions_toml_records_codeowners_004(self):
        import tomllib
        d = {x["id"]: x for x in tomllib.loads((REPO / "spec/decisions.toml").read_text())["decision"]}
        self.assertEqual(d["CODEOWNERS-004"]["status"], "ACCEPTED")


if __name__ == "__main__":
    unittest.main()
