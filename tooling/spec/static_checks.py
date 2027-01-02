"""Static checks (Gate 1) that are portable and standard-library only.

The four checks that are never deferrable (QUALITY_GATE_DESIGN.md §2):
  - secret scan of the staged diff / tracked files   (S-SEC-*)
  - workflow-policy lint                              (S-WF-*)
  - protected-path change detection                   (S-PP-*)
  - hook-installed check (commit mode, local only)    (S-HOOK-*)
Plus: no tracked build outputs (S-OUT-*), Python/shell syntax (S-SYN-*).

The secret scanner is a stdlib regex fallback (YZ-06). A pinned third-party
scanner (gitleaks) is a human dependency decision and is not used yet.
"""
from __future__ import annotations

import fnmatch
import posixpath
import py_compile
import re
import subprocess
import tempfile
import urllib.parse
from pathlib import Path

MAX_SCAN_BYTES = 2_000_000

# Patterns are built from fragments so that this file never matches itself.
_KEYWORDS = r"(?:API[_-]?KEY|SECRET|TOKEN|PASSW(?:OR)?D|PRIVATE[_-]?KEY|ACCESS[_-]?KEY|CLIENT[_-]?SECRET|AUTH[_-]?KEY)"
SECRET_PATTERNS = [
    ("github-token", re.compile(r"(gh[pousr]_[A-Za-z0-9]{36,}|github_pat_[A-Za-z0-9_]{60,})")),
    ("aws-access-key", re.compile(r"(AKIA|ASIA)[A-Z0-9]{16}")),
    ("anthropic-key", re.compile(r"sk-ant-[A-Za-z0-9_-]{20,}")),
    ("openai-project-key", re.compile(r"sk-(?:proj|svcacct|admin)-[A-Za-z0-9_-]{20,}")),
    ("openai-style-key", re.compile(r"\bsk-[A-Za-z0-9]{32,}\b")),
    ("google-api-key", re.compile(r"AIza[0-9A-Za-z_-]{35}")),
    ("slack-token", re.compile(r"xox[abposr]-[A-Za-z0-9-]{10,}")),
    ("private-key", re.compile(r"-----BEGIN (?:RSA |EC |OPENSSH |DSA |PGP |ENCRYPTED )?PRIVATE KEY( BLOCK)?-----")),
    # user:password@host inside a URL. Placeholders (<x>, ${x}, $X, {{x}}) are not matched.
    ("url-credentials", re.compile(r"\b[a-z][a-z0-9+.-]*://[^\s/:@'\"<>${}]+:[^\s/@'\"<>${}]{3,}@[A-Za-z0-9._\[-]+")),
    ("generic-assignment", re.compile(
        r"(?i)\b(?:api[_-]?key|secret|token|passw(?:or)?d)\b\s*[:=]\s*[\"']([A-Za-z0-9/+_=-]{24,})[\"']")),
    # Quoted value, secret-ish word anywhere in the name (SERVICE_TOKEN="..."). Value has a digit.
    ("quoted-assignment", re.compile(
        r"(?i)[A-Za-z0-9_.-]*" + _KEYWORDS + r"[A-Za-z0-9_.-]*[\"']?\s*[:=]\s*[\"']"
        r"(?=[A-Za-z0-9/+_=.~-]*[0-9])[A-Za-z0-9/+_=.~-]{24,}[\"']")),
    ("authorization-header", re.compile(
        r"(?i)\bauthorization[\"']?\s*[:=]\s*[\"']?(?:bearer|basic)\s+[A-Za-z0-9._~+/=-]{16,}")),
    # Unquoted KEY=value / KEY: value for secret-ish key names. Value must be 20+ chars, contain a
    # digit and a letter, and no "(" or "$" (so code identifiers, calls and variable refs do not match).
    ("unquoted-assignment", re.compile(
        r"(?im)^[ \t]*(?:export[ \t]+)?[A-Z0-9_.-]*" + _KEYWORDS + r"[A-Z0-9_.-]*[ \t]*[:=][ \t]*"
        r"(?=[A-Za-z0-9/+_=.~-]*[0-9])(?=[A-Za-z0-9/+_=.~-]*[A-Za-z])[A-Za-z0-9/+_=.~-]{20,}[ \t]*(?:\#.*)?$")),
]
# Patterns that are only applied to file types where unquoted assignments are config, not code.
PATH_SCOPED_PATTERNS = {
    "unquoted-assignment": ("*.env", ".env*", "*/.env*", "*.yml", "*.yaml", "*.properties", "*.ini",
                            "*.cfg", "*.conf", "*.toml", "*.envrc", ".envrc", "*.xcconfig", "*.json",
                            "*.plist", "*.sh"),
}

# Secret-type file names (S-SEC-003). Basename match, case-insensitive.
SECRET_FILENAME_GLOBS = ("*.p12", "*.pfx", "*.p8", "*.mobileprovision", "*.pem", "*.key",
                         "id_rsa*", "id_ed25519*", ".env", ".env.*", "*.env", ".netrc", ".git-credentials")
# Template names that are meant to be committed (they hold no values).
SECRET_FILENAME_ALLOW = (".env.example", ".env.sample", ".env.template", ".env.dist", "id_rsa*.pub", "id_ed25519*.pub")

# Protected paths: union of the 7069514 list, QUALITY_GATE_DESIGN section 5, M0-09F and SEC-R4.
# Keep in sync with CODEOWNERS (codeowners_coverage checks this).
PROTECTED_GLOBS = (
    # requirements, acceptance, governance (7069514 list, design section 5)
    "product/**", "acceptance/**", "qa/**", "team/**", "automation/**", "architecture/**",
    "**/*.entitlements", "**/Info.plist", "**/PrivacyInfo.xcprivacy", "**/Package.swift",
    "**/Package@swift-*.swift", "**/Package.resolved", "**/package.json", "**/package-lock.json", "**/Vendor/**",
    "LICENSE*", "NOTICE*", "SECURITY.md",
    # gate, hooks, CI, tests of the gate (M0-09F)
    "spec/**", "scripts/**", "tooling/**", ".githooks/**", ".github/**", "Tests/Gate/**",
    "Tests/Fixtures/Spec/**", "implementation/QUALITY_GATE_DESIGN.md", "project/DECISION_LOG.md",
    "CODEOWNERS", ".github/CODEOWNERS", "docs/CODEOWNERS", ".mcp.json",
    "**/CLAUDE.md", "**/.claude/**", "**/.gitattributes", "**/.gitignore", ".gitmodules", "**/*.xcconfig", "**/*.pbxproj",
    # SEC-R4 security-critical modules
    "Packages/AIOrchestration/**", "Packages/TerminalEngine/**", "Packages/WorkspaceAccess/**",
    "Packages/DiagramEngine/Sources/SVGSanitizer/**", "*Sanitiz*", "*Keychain*", "*Credential*",
    "Tests/Security/**",
    # DR-K8-PARSER-003 condition 5 (M1-17): vendored parser, its C shim, provenance tools and licence
    "Packages/DocumentEngine/Sources/CCmarkGFM/**", "Packages/DocumentEngine/tools/**",
    "Packages/DocumentEngine/COPYING", "Packages/DocumentEngine/VENDOR.md",
)

BUILD_OUTPUT_GLOBS = ("**/.build/**", "**/DerivedData/**", "**/*.xcresult/**", "**/xcuserdata/**",
                      "**/__pycache__/**", "**/*.pyc", "**/.DS_Store", "**/.swiftpm/**")


def _match(path: str, globs) -> bool:
    for g in globs:
        if fnmatch.fnmatch(path, g):
            return True
        if g.startswith("**/") and fnmatch.fnmatch(path, g[3:]):
            return True
    return False


def _pattern_applies(name: str, path: str | None) -> bool:
    scope = PATH_SCOPED_PATTERNS.get(name)
    if scope is None or path is None:
        return True
    base = path.rsplit("/", 1)[-1]
    return any(fnmatch.fnmatch(base, g) or fnmatch.fnmatch(path, g) for g in scope)


def _text_variants(text: str) -> list[str]:
    """The text, plus a copy with \\n \\t \\r escapes and %XX sequences decoded (JSON/repr/URL-encoded logs)."""
    out = [text]
    if "\\" in text or "%" in text:
        alt = text.replace("\\r", "\r").replace("\\n", "\n").replace("\\t", "\t")
        alt = urllib.parse.unquote(alt, errors="replace")
        if alt != text:
            out.append(alt)
    return out


def scan_text_for_secrets(text: str, path: str | None = None) -> list[str]:
    """Pattern names that match. `path` (optional) enables file-type scoped patterns."""
    hits: list[str] = []
    for variant in _text_variants(text):
        for name, pat in SECRET_PATTERNS:
            if name not in hits and _pattern_applies(name, path) and pat.search(variant):
                hits.append(name)
    return hits


def redact(text: str) -> str:
    """Replace every secret match with [REDACTED:<pattern-name>] (R7). All patterns, no path scoping.

    Patterns with a distinctive prefix have no left word boundary, so they also match inside
    `x_<token>` or `\\n<token>`. If a secret is still detectable after that (it only matches in the
    escape/percent-decoded copy), the whole line is replaced.
    """
    for name, pat in SECRET_PATTERNS:
        text = pat.sub(f"[REDACTED:{name}]", text)
    lines = text.split("\n")
    for i, line in enumerate(lines):
        left = scan_text_for_secrets(line)
        if left:
            lines[i] = "[REDACTED:" + ",".join(left) + "]"
    return "\n".join(lines)


def secret_filename_hit(path: str) -> bool:
    base = path.rsplit("/", 1)[-1].lower()
    if any(fnmatch.fnmatch(base, g) for g in SECRET_FILENAME_ALLOW):
        return False
    return any(fnmatch.fnmatch(base, g) for g in SECRET_FILENAME_GLOBS)


def secret_filenames(paths) -> list[str]:
    """S-SEC-003: the paths whose file name is a secret type."""
    return [p for p in paths if secret_filename_hit(p)]


def decode_for_scan(blob: bytes) -> str:
    """Decode bytes for scanning. UTF-16 (BOM, or NUL bytes concentrated on one byte parity) is
    decoded as UTF-16; everything else as UTF-8 with replacement. A hidden encoding is not a bypass."""
    if blob[:2] == b"\xff\xfe" or blob[:2] == b"\xfe\xff":
        return blob.decode("utf-16", errors="replace")
    n = len(blob)
    if n >= 4:
        sample = blob[:65536]
        even = sample[0::2].count(0)
        odd = sample[1::2].count(0)
        total = even + odd
        if total * 4 >= len(sample):  # at least a quarter NULs
            if odd >= 0.9 * total:
                return blob.decode("utf-16-le", errors="replace")
            if even >= 0.9 * total:
                return blob.decode("utf-16-be", errors="replace")
    return blob.decode("utf-8", errors="replace")


def _scan_bytes(path: str, blob: bytes) -> list[str]:
    if len(blob) > MAX_SCAN_BYTES:
        return ["file-too-large"]  # S-SEC-004: never a silent skip
    return scan_text_for_secrets(decode_for_scan(blob), path)


def secret_scan(repo: Path, git, staged_only: bool) -> list[tuple[str, str]]:
    """Return [(path, pattern-name)]. Never returns the secret itself.

    Special pattern names: "unreadable-staged-file", "unreadable-file", "file-too-large" (S-SEC-004),
    "secret-filename" (S-SEC-003).
    """
    findings = []
    if staged_only:
        files = git.paths("diff", "--cached", "--name-only", "--diff-filter=ACMRT")
        for f in files:
            if secret_filename_hit(f):
                findings.append((f, "secret-filename"))
            blob = git.show_bytes(":0", f)  # staged content
            if blob is None:
                # Fail closed: an unreadable staged file is never silently skipped (M0-06d B1).
                findings.append((f, "unreadable-staged-file"))
                continue
            for name in _scan_bytes(f, blob):
                findings.append((f, name))
    else:
        for f in git.paths("ls-files", "-co", "--exclude-standard"):
            p = repo / f
            if not p.is_file():
                continue
            if secret_filename_hit(f):
                findings.append((f, "secret-filename"))
            try:
                blob = p.read_bytes()
            except OSError:
                findings.append((f, "unreadable-file"))
                continue
            for name in _scan_bytes(f, blob):
                findings.append((f, name))
    return findings


class HistoryScanError(RuntimeError):
    """The history scan cannot give a complete answer (fail closed; the gate maps this to BLOCK)."""


def history_secret_scan(git, base: str, head: str) -> list[tuple[str, str, str]]:
    """S-SEC-002: scan every commit in base..head. Returns [(commit_sha, path, pattern-name)].

    Scans added lines of every file, the commit message of every commit, and the message of every
    annotated tag that points into the range (path is "(commit message)" or "(tag message: NAME)").
    Only added lines are scanned (lines not present in the parent blob), so a secret that was
    added and removed again within the range is still found. Paths are read with -z. An
    unreadable blob is reported as "unreadable-blob", a blob over 2 MB as "file-too-large",
    a secret-type file name as "secret-filename". A bad base/head or a shallow repository raises
    (fail closed). UTF-16 content is decoded before scanning.
    """
    findings: list[tuple[str, str, str]] = []
    seen: set[tuple[str, str, str]] = set()

    def add(sha: str, path: str, name: str) -> None:
        key = (sha, path, name)
        if key not in seen:
            seen.add(key)
            findings.append(key)

    def blob_bytes(sha: str) -> bytes | None:
        res = git.run("cat-file", "blob", sha, check=False)
        return res.stdout if res.returncode == 0 else None

    shallow = git.run("rev-parse", "--is-shallow-repository").stdout.decode().strip()
    if shallow == "true":
        raise HistoryScanError("shallow repository: base..head history is incomplete (fetch full history)")
    commits = git.run("rev-list", "--reverse", f"{base}..{head}").stdout.decode().split()
    in_range = set(commits)
    zeros = "0" * 40
    for commit in commits:
        msg = git.run("cat-file", "commit", commit, check=False)
        if msg.returncode != 0:
            add(commit, "(commit message)", "unreadable-blob")
        else:
            for name in scan_text_for_secrets(decode_for_scan(msg.stdout), "(commit message)"):
                add(commit, "(commit message)", name)
        out = git.run("diff-tree", "-r", "-z", "--raw", "--no-abbrev", "--no-renames", "-m", "--root",
                      "--no-commit-id", "--diff-filter=ACMRT", commit).stdout
        toks = out.split(b"\0")
        i = 0
        while i < len(toks):
            tok = toks[i]
            if not tok.startswith(b":"):
                i += 1
                continue
            meta = tok[1:].decode("ascii", errors="replace").split()
            path = toks[i + 1].decode("utf-8", errors="surrogateescape") if i + 1 < len(toks) else "?"
            i += 2
            if len(meta) < 5 or meta[1] == "160000":  # malformed or submodule entry
                if len(meta) < 5:
                    add(commit, path, "unparseable-diff-entry")
                continue
            old_sha, new_sha = meta[2], meta[3]
            if secret_filename_hit(path):
                add(commit, path, "secret-filename")
            new = blob_bytes(new_sha)
            if new is None:
                add(commit, path, "unreadable-blob")
                continue
            if len(new) > MAX_SCAN_BYTES:
                add(commit, path, "file-too-large")
                continue
            new_lines = decode_for_scan(new).split("\n")
            if old_sha != zeros:
                old = blob_bytes(old_sha)
                if old is None:
                    add(commit, path, "unreadable-blob")
                    old_lines: set[str] = set()
                else:
                    old_lines = set(decode_for_scan(old).split("\n"))
                new_lines = [l for l in new_lines if l not in old_lines]
            for name in scan_text_for_secrets("\n".join(new_lines), path):
                add(commit, path, name)
    # Annotated tags whose target commit is in the range.
    refs = git.run("for-each-ref", "--format=%(refname)%00%(objecttype)%00%(objectname)", "refs/tags").stdout
    for rec in refs.decode("utf-8", errors="replace").split("\n"):
        parts = rec.split("\0")
        if len(parts) != 3 or parts[1] != "tag":
            continue
        target = git.run("rev-list", "-n", "1", parts[0], check=False).stdout.decode().strip()
        if target not in in_range:
            continue
        tag = git.run("cat-file", "tag", parts[2], check=False)
        label = f"(tag message: {parts[0].removeprefix('refs/tags/')})"
        if tag.returncode != 0:
            add(target, label, "unreadable-blob")
            continue
        for name in scan_text_for_secrets(decode_for_scan(tag.stdout), label):
            add(target, label, name)
    return findings


LOCAL_WORKFLOW_RE = re.compile(r"^\.github/workflows/[A-Za-z0-9._-]+\.ya?ml$")
USES_RE = re.compile(r"""^\s*-?\s*uses:\s*['"]?([^'"\s#]+)""")
SHA_PIN_RE = re.compile(r"@[0-9a-f]{40}$")
DIGEST_RE = re.compile(r"@sha256:[0-9a-f]{64}")
ACTION_FILE_RE = re.compile(r"^\.github/actions/(?:.+/)?action\.ya?ml$")
WORKFLOW_FILE_RE = re.compile(r"^\.github/workflows/[^/]+\.ya?ml$")

# S-WF-009: only these triggers are allowed (everything else, including issues, *_comment, workflow_run,
# pull_request_target, release, discussion ..., is a finding).
ALLOWED_TRIGGERS = frozenset({"push", "pull_request", "merge_group", "workflow_dispatch", "schedule"})
# S-WF-008-REL (owner decision RELEASE-001): the ONLY write permission allowed in any workflow is
# `contents: write` in ONE job of .github/workflows/release.yml, and only when the workflow has no trigger
# but push and workflow_dispatch, the job is guarded by `if:` on refs/heads/main (no `||`), and the job does
# not check out code. Everything else stays an S-WF-008 finding.
RELEASE_WORKFLOW = ".github/workflows/release.yml"
RELEASE_TRIGGERS = frozenset({"push", "workflow_dispatch"})
_MAIN_GUARD = "github.ref == 'refs/heads/main'"
# The guard `if:` must have exactly this shape: the main term first, then only `&& needs.<job>.outputs.<name> == '<word>'`.
_GUARD_EXTRA_RE = re.compile(r"needs\.[A-Za-z0-9_-]+\.outputs\.[A-Za-z0-9_-]+ == '[A-Za-z0-9_.-]*'")
# The write job may only use pinned actions/download-artifact, and its run: lines must not fetch or start other code.
_REL_USES_RE = re.compile(r"^actions/download-artifact@[0-9a-f]{40}$")
_REL_RUN_DENY_RE = re.compile(r"(?<![\w./-])(?:git|curl|wget|bash|sh|zsh|python3?|node|ruby|perl|eval|source|exec|docker|npx|npm|pip3?)(?![\w./-])"
                              r"|\bgh\s+(?:repo|workflow|run|extension|alias)\b|(?:^|[\s;&|(`])\.{1,2}/|(?:^|[\s;&|(`])\.\s")
# S-WF-011: GitHub-hosted runner labels only.
HOSTED_RUNNER_RE = re.compile(r"^(?:ubuntu|macos|windows)-[A-Za-z0-9._-]+$")
# S-WF-011 (CI-DOCS-SKIP-001): the one allowed runs-on expression picks between two hosted labels by a job output,
# exactly `${{ needs.<job>.outputs.<name> == '<word>' && '<label>' || '<label>' }}`; both labels must be hosted.
RUNS_ON_CHOICE_RE = re.compile(r"^\$\{\{ needs\.[A-Za-z0-9_-]+\.outputs\.[A-Za-z0-9_-]+ == '[A-Za-z0-9_.-]+' "
                               r"&& '([A-Za-z0-9._-]+)' \|\| '([A-Za-z0-9._-]+)' \}\}$")
# S-WF-011 (CI-SELFHOSTED-001): the one allowed expression whose value is chosen by a shell step in job "changes",
# exactly `${{ fromJSON(needs.changes.outputs.mac_runner || '"<hosted label>"') }}`. The fallback must be hosted.
# That step gives the owner's self-hosted Mac only for same-repository pull requests with the owner's switch on.
RUNS_ON_MAC_RE = re.compile(r"^\$\{\{ fromJSON\(needs\.changes\.outputs\.mac_runner \|\| '\"([A-Za-z0-9._-]+)\"'\) \}\}$")
# S-WF-010: the only ${{ }} contexts allowed inside run: / script:
SAFE_CONTEXTS = frozenset({
    "github.sha", "github.run_id", "github.run_number", "github.run_attempt", "github.workspace",
    "github.repository", "github.event_name", "github.job", "github.action_path",
    "runner.temp", "runner.os", "runner.arch", "matrix.os",
})
_CONTEXT_REF_RE = re.compile(
    r"\b(?:github|env|steps|needs|inputs|matrix|runner|secrets|job|jobs|vars|strategy)\b"
    r"(?:\s*\.\s*[A-Za-z0-9_*-]+|\s*\[[^\]]*\])*")
_EXPR_RE = re.compile(r"\$\{\{(.*?)\}\}", re.S)
_ANCHOR_RE = re.compile(r"(?:(?::|-)\s+|[\[,]\s*)[&*][A-Za-z_][\w-]*")
_FLOW_MAP_RE = re.compile(r"(?:^\s*-\s*|:\s+|[\[,]\s*)\{(?!\{|\s*\})")
_QUOTED_KEY_RE = re.compile(r"""^(\s*(?:-\s+)*)(["'])([A-Za-z0-9_.-]+)\2(\s*:)""")


def workflow_paths(git, staged: bool = False) -> list[str]:
    """Workflow and composite-action files to lint: staged (index) in commit mode, else tracked + untracked."""
    if staged:
        files = git.paths("diff", "--cached", "--name-only", "--diff-filter=ACMRT")
        # Also lint files already in the index when only another file changed.
        files += git.paths("ls-files", "--cached")
        files = sorted(set(files))
    else:
        files = git.paths("ls-files", "-co", "--exclude-standard")
    return [f for f in files if WORKFLOW_FILE_RE.match(f) or ACTION_FILE_RE.match(f)]


def _normalize_keys(line: str) -> str:
    """Accept quoted YAML keys ("runs-on": x) by stripping the quotes around a leading key."""
    return _QUOTED_KEY_RE.sub(lambda m: f"{m.group(1)}{m.group(3)}{m.group(4)}", line)


def _code_lines(lines: list[str]) -> list[tuple[int, str]]:
    return [(n, l) for n, l in enumerate(lines, start=1) if not l.lstrip().startswith("#")]


def _indent(line: str) -> int:
    return len(line) - len(line.lstrip(" "))


def _strip_comment(v: str) -> str:
    return re.sub(r"\s+#.*$", "", v).strip()


def _scalars(v: str) -> list[str]:
    """Items of a YAML scalar or flow list value."""
    v = _strip_comment(v).strip()
    if v.startswith("["):
        v = v.strip("[]")
        return [x.strip().strip("'\"") for x in v.split(",") if x.strip()]
    return [v.strip("'\"")] if v else []


def _key_blocks(lines: list[str], keys: tuple[str, ...]) -> list[tuple[int, str, list[tuple[int, str]]]]:
    """For every `key:` line: (line number, inline value, [(line number, text) of deeper-indented lines])."""
    out = []
    pat = re.compile(r"^(\s*)(?:-\s+)?(" + "|".join(re.escape(k) for k in keys) + r")\s*:\s*(.*)$")
    for n, line in enumerate(lines):
        m = pat.match(line)
        if not m or line.lstrip().startswith("#"):
            continue
        base = len(m.group(1))
        k = n + 1
        block = []
        while k < len(lines) and (not lines[k].strip() or _indent(lines[k]) > base):
            if lines[k].strip() and not lines[k].lstrip().startswith("#"):
                block.append((k + 1, lines[k]))
            k += 1
        out.append((n + 1, m.group(3), block))
    return out


def _run_blocks(lines: list[str]) -> list[tuple[int, str]]:
    """(line number, text) of every `run:` / github-script `script:` value, inline or block scalar."""
    out = []
    for ln, inline, block in _key_blocks(lines, ("run", "script")):
        out.append((ln, inline))
        out.extend(block)
    return out


def _unsafe_context(expr: str) -> str | None:
    """First context reference in a ${{ }} expression that is not in the safe list, else None."""
    for m in _CONTEXT_REF_RE.finditer(expr):
        ref = re.sub(r"\s+", "", m.group(0))
        if ref not in SAFE_CONTEXTS:
            return ref
    return None


def _triggers(lines: list[str]) -> list[str] | None:
    """Event names in the top-level `on:` key, or None if the key cannot be found."""
    for i, l in enumerate(lines):
        m = re.match(r"^on\s*:\s*(.*)$", l)
        if not m:
            continue
        inline = _strip_comment(m.group(1))
        if inline:
            return _scalars(inline)
        names, base = [], None
        for l2 in lines[i + 1:]:
            if not l2.strip() or l2.lstrip().startswith("#"):
                continue
            if _indent(l2) == 0:
                break
            ind = _indent(l2)
            base = ind if base is None else base
            if ind != base:
                continue
            mm = re.match(r"^\s*(?:-\s+)?([A-Za-z0-9_.-]+)\s*:?", l2)
            if mm:
                names.append(mm.group(1))
        return names
    return None


def _release_job_write_ok(rel: str, lines: list[str], perm_ln: int, txt: str) -> bool:
    """True only for the single narrow RELEASE-001 exception to S-WF-008 (see RELEASE_WORKFLOW)."""
    if rel != RELEASE_WORKFLOW:
        return False
    trig = _triggers(lines)
    if not trig or not set(trig) <= RELEASE_TRIGGERS:
        return False
    if not re.fullmatch(r"contents\s*:\s*write", _strip_comment(txt)):
        return False
    if _indent(lines[perm_ln - 1]) != 4 or not re.fullmatch(r"permissions\s*:", _strip_comment(lines[perm_ln - 1])):
        return False
    head = None
    for k in range(perm_ln - 2, -1, -1):
        l = lines[k]
        if not l.strip() or l.lstrip().startswith("#"):
            continue
        if _indent(l) < 4:
            head = k
            break
    if head is None or _indent(lines[head]) != 2 or not re.fullmatch(r"[A-Za-z0-9_-]+\s*:", _strip_comment(lines[head])):
        return False
    for k in range(head - 1, -1, -1):
        l = lines[k]
        if l.strip() and not l.lstrip().startswith("#") and _indent(l) == 0:
            if not re.fullmatch(r"jobs\s*:", _strip_comment(l)):
                return False
            break
    body = []
    for l in lines[head + 1:]:
        if l.strip() and not l.lstrip().startswith("#") and _indent(l) <= 2:
            break
        body.append(l)
    guard = [l for l in body if re.match(r"^ {4}if\s*:", l)]
    if len(guard) != 1 or not _release_guard_ok(_strip_comment(guard[0].split(":", 1)[1])):
        return False
    for l in body:
        m = USES_RE.match(l)
        if m and not l.lstrip().startswith("#") and not _REL_USES_RE.match(m.group(1)):
            return False
    if re.search(r"^\s*(?:-\s+)?(?:container|services|working-directory)\s*:", "\n".join(body), re.M):
        return False
    job_lines = [lines[head]] + body
    for _ln, l in _run_blocks(job_lines):
        if not l.lstrip().startswith("#") and _REL_RUN_DENY_RE.search(l):
            return False
    return True


def _release_guard_ok(cond: str) -> bool:
    """Exact shape: `github.ref == 'refs/heads/main'` [&& needs.<job>.outputs.<name> == '<word>']..."""
    c = cond.strip()
    if c.startswith("${{") and c.endswith("}}"):
        c = c[3:-2]
    terms = [" ".join(t.split()) for t in c.split("&&")]
    if not terms or terms[0] != _MAIN_GUARD:
        return False
    return all(_GUARD_EXTRA_RE.fullmatch(t) for t in terms[1:])


def workflow_lint(repo: Path, read=None, paths=None) -> list[tuple[str, str, str]]:
    """Stdlib policy lint of workflow files and composite actions. Returns [(code, file[:line], message)].

    `paths` lists repo-relative files (default: .github/workflows/*.y(a)ml and
    .github/actions/**/action.y(a)ml on disk).
    `read(path) -> bytes | None` returns the content to lint (default: the working file). Commit
    mode passes a reader of the staged blob; None is a finding (S-WF-000, fail closed).

    Line-based on purpose (no YAML library): the rules are about tokens that must
    never appear, so a textual check is conservative. Quoted keys are accepted.
    """
    out = []
    if read is None:
        def read(rel: str):  # noqa: E306
            try:
                return (repo / rel).read_bytes()
            except OSError:
                return None
    if paths is None:
        found = []
        wf_dir = repo / ".github" / "workflows"
        if wf_dir.is_dir():
            found += list(wf_dir.glob("*.yml")) + list(wf_dir.glob("*.yaml"))
        act_dir = repo / ".github" / "actions"
        if act_dir.is_dir():
            found += list(act_dir.glob("**/action.yml")) + list(act_dir.glob("**/action.yaml"))
        paths = [str(w.relative_to(repo)) for w in sorted(found)]
    for rel in paths:
        raw = read(rel)
        if raw is None:
            out.append(("S-WF-000", rel, "workflow content unreadable (fail closed)"))
            continue
        is_action = bool(ACTION_FILE_RE.match(rel))
        try:
            if raw[:2] in (b"\xff\xfe", b"\xfe\xff"):
                text = raw.decode("utf-16")
            elif b"\0" in raw:
                raise UnicodeDecodeError("utf-8", raw, 0, 1, "NUL byte")
            else:
                text = raw.decode("utf-8-sig")
        except UnicodeDecodeError:
            out.append(("S-WF-000", rel, "workflow is not valid UTF-8; cannot lint"))
            continue
        lines = [_normalize_keys(l) for l in text.replace("\r\n", "\n").split("\n")]
        text = "\n".join(lines)
        code = _code_lines(lines)
        if re.search(r"\bpull_request_target\b", text):
            out.append(("S-WF-001", rel, "pull_request_target is forbidden"))
        if not is_action:
            if not re.search(r"^permissions\s*:", text, re.M):
                out.append(("S-WF-002", rel, "no top-level permissions block"))
            elif re.search(r"^permissions\s*:\s*write-all", text, re.M):
                out.append(("S-WF-002", rel, "top-level permissions: write-all"))
        if re.search(r"\$\{\{\s*secrets\.", text):
            out.append(("S-WF-003", rel, "workflow references secrets.* (no repository secrets in routine workflows)"))
        for n, line in enumerate(lines, start=1):
            m = USES_RE.match(line)
            if not m or line.lstrip().startswith("#"):
                continue
            ref = m.group(1)
            if ref.startswith("./"):
                norm = posixpath.normpath(ref)
                # S-WF-016-RW: a reusable workflow directly in .github/workflows/ is allowed (that folder is
                # code-owned). Any ".." segment, or a deeper/other path, stays blocked.
                is_rw = (".." not in ref.split("/") and bool(LOCAL_WORKFLOW_RE.match(norm)))
                if not norm.startswith(".github/actions/") and not is_rw:
                    out.append(("S-WF-016", f"{rel}:{n}", f"local action outside .github/actions/ (not linted, not code-owned): {ref}"))
                continue
            if ref.startswith("docker://"):
                continue
            if not SHA_PIN_RE.search(ref):
                out.append(("S-WF-004", f"{rel}:{n}", f"action not pinned to a full commit SHA: {ref}"))
        for n, line in enumerate(lines, start=1):
            if re.search(r"uses:\s*['\"]?actions/checkout@", line):
                window = "\n".join(lines[n: n + 8])
                if not re.search(r"persist-credentials:\s*false", window):
                    out.append(("S-WF-005", f"{rel}:{n}", "actions/checkout without persist-credentials: false"))
        if re.search(r"if-no-files-found:\s*(warn|ignore)", text):
            out.append(("S-WF-006", rel, "upload step uses if-no-files-found warn/ignore (use error)"))

        # S-WF-007: any use of the secrets context (secrets.X, secrets['X'], toJSON(secrets)), secrets: inherit
        for n, l in code:
            hit = bool(re.match(r"^\s*(?:-\s+)?secrets\s*:\s*inherit\b", l))
            exprs = _EXPR_RE.findall(l)
            im = re.match(r"^\s*(?:-\s+)?if\s*:\s*(.*)$", l)
            if im:
                exprs.append(im.group(1))
            if any(re.search(r"\bsecrets\b", e) for e in exprs):
                hit = True
            if hit:
                out.append(("S-WF-007", f"{rel}:{n}", "secrets context used (including secrets: inherit)"))
        # S-WF-008: write-all, id-token: write, any write permission in a permissions block
        release_writes = 0
        for ln, inline, block in _key_blocks(lines, ("permissions",)):
            inline = _strip_comment(inline)
            for lno, txt in ([(ln, inline)] if inline else []) + block:
                if re.search(r"write-all", txt):
                    out.append(("S-WF-008", f"{rel}:{lno}", "permissions: write-all"))
                elif re.search(r"id-token\s*:\s*['\"]?write", txt):
                    out.append(("S-WF-008", f"{rel}:{lno}", "id-token: write"))
                elif re.search(r":\s*['\"]?write\b", txt):
                    if lno != ln and release_writes == 0 and _release_job_write_ok(rel, lines, ln, txt):
                        release_writes += 1  # S-WF-008-REL: the one allowed release job
                    else:
                        out.append(("S-WF-008", f"{rel}:{lno}", "write permission in a workflow"))
        # S-WF-009: trigger allowlist (workflows only)
        if not is_action:
            trig = _triggers(lines)
            if trig is None:
                out.append(("S-WF-009", rel, "cannot determine triggers (no top-level on: key)"))
            else:
                for t in trig:
                    if t not in ALLOWED_TRIGGERS:
                        out.append(("S-WF-009", rel, f"trigger not on the allowlist: {t}"))
        # S-WF-010: only safe contexts inside run: and github-script script:
        for n, l in _run_blocks(lines):
            if l.lstrip().startswith("#"):
                continue
            for e in _EXPR_RE.findall(l):
                bad = _unsafe_context(e)
                if bad:
                    out.append(("S-WF-010", f"{rel}:{n}", f"unsafe context {bad} expanded inside run:/script: (use env: and \"$VAR\")"))
        # S-WF-015: YAML anchors/aliases and flow-style mappings cannot be linted line by line
        block_lines = {ln for kn, inl, blk in _key_blocks(lines, ("run", "script")) for ln, _ in blk}
        for n, l in code:
            if n in block_lines:
                continue
            fm = _FLOW_MAP_RE.search(l)
            if fm and re.match(r"^\s*(?:-\s+)?(?:permissions|env)\s*:", l):
                fm = None  # permissions are linted by S-WF-008; env values are not executed
            if _ANCHOR_RE.search(l) or fm:
                out.append(("S-WF-015", f"{rel}:{n}", "flow-style mapping or YAML anchor/alias in a workflow; "
                                                       "not allowed (cannot be linted safely)"))
        # S-WF-017 (GATE-OD-001, Yazhini 5): xcodebuild must not skip Swift package plugin / macro validation
        for n, l in code:
            if re.search(r"-skip(?:PackagePlugin|Macro)Validation\b", l):
                out.append(("S-WF-017", f"{rel}:{n}", "xcodebuild -skipPackagePluginValidation / "
                                                      "-skipMacroValidation is not allowed (plugins and macros must be validated)"))
        # S-WF-010 (docker): with: values of a docker:// step are command arguments
        for i, l in enumerate(lines):
            if not re.match(r"^\s*(?:-\s+)?uses\s*:\s*['\"]?docker://", l):
                continue
            j = i
            while j >= 0 and not re.match(r"^\s*-\s", lines[j]):
                j -= 1
            if j < 0:
                continue
            dash = _indent(lines[j])
            k = i + 1
            while k < len(lines) and (not lines[k].strip() or _indent(lines[k]) > dash):
                k += 1
            step = lines[j:k]
            for _, inline, blk in _key_blocks(step, ("with",)):
                for off, txt in [(0, inline)] + [(ln - 1, t) for ln, t in blk]:
                    for e in _EXPR_RE.findall(txt):
                        bad = _unsafe_context(e)
                        if bad:
                            out.append(("S-WF-010", f"{rel}:{j + 1 + off}",
                                        f"unsafe context {bad} in with: of a docker:// step"))
        # S-WF-011: GitHub-hosted runner labels only (workflows only)
        if not is_action:
            for ln, inline, block in _key_blocks(lines, ("runs-on",)):
                labels = []
                bad_why = None
                inline = _strip_comment(inline)
                choice = RUNS_ON_CHOICE_RE.match(inline.strip()) if inline else None
                mac = RUNS_ON_MAC_RE.match(inline.strip()) if inline else None
                if choice:
                    labels += [choice.group(1), choice.group(2)]  # each still checked as a hosted label below
                elif mac:
                    labels.append(mac.group(1))  # the fallback label must be hosted
                elif inline:
                    labels += _scalars(inline)
                for lno, txt in block:
                    t = _strip_comment(txt).strip()
                    if t.startswith("- "):
                        labels.append(t[2:].strip().strip("'\""))
                    elif re.match(r"^group\s*:", t):
                        bad_why = "runner group"
                    elif re.match(r"^labels\s*:", t):
                        labels += _scalars(t.split(":", 1)[1])
                if bad_why:
                    out.append(("S-WF-011", f"{rel}:{ln}", f"{bad_why} (self-hosted)"))
                if not labels and not bad_why:
                    out.append(("S-WF-011", f"{rel}:{ln}", "cannot determine runner labels"))
                for lab in labels:
                    if "${{" in lab or not HOSTED_RUNNER_RE.match(lab):
                        out.append(("S-WF-011", f"{rel}:{ln}", f"runner label not GitHub-hosted: {lab}"))
        # S-WF-012: docker:// uses, container: and services: images need an @sha256 digest
        for n, l in code:
            for dm in re.finditer(r"docker://\S+", l):
                if not DIGEST_RE.search(dm.group(0)):
                    out.append(("S-WF-012", f"{rel}:{n}", "docker:// reference without @sha256 digest"))
            im = re.match(r"^\s*(?:-\s+)?(?:image|container)\s*:\s*(\S.*)$", l)
            if im:
                val = _strip_comment(im.group(1)).strip("'\"")
                if val and not DIGEST_RE.search(val):
                    out.append(("S-WF-012", f"{rel}:{n}", f"container image without @sha256 digest: {val}"))
        # S-WF-013: unsecure commands switch
        for n, l in code:
            if "ACTIONS_ALLOW_UNSECURE_COMMANDS" in l:
                out.append(("S-WF-013", f"{rel}:{n}", "ACTIONS_ALLOW_UNSECURE_COMMANDS"))
        # S-WF-014: cancel-in-progress without a PR-only condition
        for n, l in code:
            m = re.search(r"\bcancel-in-progress\s*:\s*(.*?)\s*(?:#.*)?$", l)
            if not m:
                continue
            val = m.group(1).strip("'\" ")
            if val.lower() == "true" or (val.startswith("${{") and "pull_request" not in val):
                out.append(("S-WF-014", f"{rel}:{n}", "cancel-in-progress: true without a PR-only condition"))
    return out


def _codeowners_regex(pattern: str):
    anchored = pattern.startswith("/") or "/" in pattern.rstrip("/")
    pat = pattern.lstrip("/")
    is_dir = pat.endswith("/")
    body = ""
    i = 0
    while i < len(pat):
        c = pat[i]
        if pat.startswith("**/", i):
            body += "(?:.*/)?"
            i += 3
            continue
        if pat.startswith("**", i):
            body += ".*"
            i += 2
            continue
        body += "[^/]*" if c == "*" else "[^/]" if c == "?" else re.escape(c)
        i += 1
    tail = ".*" if is_dir else "(?:/.*)?"
    return re.compile(("^" if anchored else "^(?:.*/)?") + body + tail + "$")


def codeowners_path(repo: Path) -> Path | None:
    for rel in (".github/CODEOWNERS", "CODEOWNERS", "docs/CODEOWNERS"):  # GitHub precedence
        if (repo / rel).is_file():
            return repo / rel
    return None


DEFAULT_HUMAN_OWNERS = frozenset({"@rmaheedharan"})
BOT_OWNERS = frozenset({"@mahee-agent"})
_CATCH_ALL = {"*", "/*", "**", "/**", "/", "**/*", "/**/*"}


def codeowners_coverage(repo: Path, globs=PROTECTED_GLOBS, human_owners=None) -> list[str]:
    """B4/G-8: problems in CODEOWNERS for the protected globs. Empty list = OK.

    Each entry is either a protected glob that is NOT covered, or a prefixed problem:
      "catch-all rule: <line>"    a `*` / `/*` / `**` rule (review must be scoped, REVIEW-001)
      "owner not allowed: <line>" a rule with no owner, a non-human owner, or the bot
    A glob is covered only if, for a concrete sample path of that glob, the LAST matching
    non-catch-all rule has owners and every owner is in `human_owners` (default {"@rmaheedharan"}).
    Missing CODEOWNERS (checked: .github/, root, docs/ in GitHub's order) means every glob is uncovered.
    """
    humans = set(DEFAULT_HUMAN_OWNERS if human_owners is None else human_owners) - BOT_OWNERS
    f = codeowners_path(repo)
    if f is None:
        return list(globs)
    problems: list[str] = []
    rules = []  # (regex, owners-ok)
    for raw in f.read_text(encoding="utf-8", errors="replace").splitlines():
        line = raw.split(" #")[0].strip()
        if not line or line.startswith("#"):
            continue
        parts = line.split()
        if parts[0] in _CATCH_ALL:
            problems.append(f"catch-all rule: {line}")
            continue
        owners = parts[1:]
        ok = bool(owners) and all(o in humans for o in owners)
        if not ok:
            problems.append(f"owner not allowed: {line}")
        rules.append((_codeowners_regex(parts[0]), ok))
    for g in globs:
        sample = g.replace("**/", "x/x/").replace("**", "x/x").replace("*", "x")
        owned = False
        for rx, ok in rules:  # last match wins
            if rx.match(sample):
                owned = ok
        if not owned:
            problems.append(g)
    return problems


def changed_paths(git, base: str) -> list[str]:
    changed = set(git.paths("diff", "--name-only", base))
    changed |= set(git.paths("diff", "--name-only", "--cached", base))
    changed |= set(git.paths("ls-files", "--others", "--exclude-standard"))
    return sorted(changed)


def protected_changes(paths: list[str]) -> list[str]:
    return [p for p in paths if _match(p, PROTECTED_GLOBS)]


def tracked_build_outputs(git) -> list[str]:
    return [f for f in git.paths("ls-files") if _match(f, BUILD_OUTPUT_GLOBS)]


def syntax_check(repo: Path, git) -> list[tuple[str, str]]:
    out = []
    with tempfile.TemporaryDirectory() as td:
        for f in git.paths("ls-files", "-co", "--exclude-standard", "--", "*.py"):
            p = repo / f
            if not p.is_file():
                continue
            try:
                py_compile.compile(str(p), cfile=str(Path(td) / "x.pyc"), doraise=True)
            except py_compile.PyCompileError as exc:
                out.append((f, str(exc).splitlines()[-1][:200]))
    shells = [f for f in git.paths("ls-files", "-co", "--exclude-standard")
              if f.endswith(".sh") or f in ("scripts/quality-gate", "scripts/install-hooks")
              or f.startswith(".githooks/")]
    for f in shells:
        p = repo / f
        if not p.is_file():
            continue
        res = subprocess.run(["bash", "-n", str(p)], capture_output=True, text=True)
        if res.returncode != 0:
            out.append((f, res.stderr.strip()[:200]))
    return out
