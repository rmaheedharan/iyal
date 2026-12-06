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
import py_compile
import re
import subprocess
import tempfile
from pathlib import Path

MAX_SCAN_BYTES = 2_000_000

# Patterns are built from fragments so that this file never matches itself.
_KEYWORDS = r"(?:API[_-]?KEY|SECRET|TOKEN|PASSW(?:OR)?D|PRIVATE[_-]?KEY|ACCESS[_-]?KEY|CLIENT[_-]?SECRET|AUTH[_-]?KEY)"
SECRET_PATTERNS = [
    ("github-token", re.compile(r"\b(gh[pousr]_[A-Za-z0-9]{36,}|github_pat_[A-Za-z0-9_]{60,})\b")),
    ("aws-access-key", re.compile(r"\b(AKIA|ASIA)[A-Z0-9]{16}\b")),
    ("anthropic-key", re.compile(r"\bsk-ant-[A-Za-z0-9_-]{20,}")),
    ("openai-project-key", re.compile(r"\bsk-(?:proj|svcacct|admin)-[A-Za-z0-9_-]{20,}")),
    ("openai-style-key", re.compile(r"\bsk-[A-Za-z0-9]{32,}\b")),
    ("google-api-key", re.compile(r"\bAIza[0-9A-Za-z_-]{35}\b")),
    ("slack-token", re.compile(r"\bxox[abposr]-[A-Za-z0-9-]{10,}")),
    ("private-key", re.compile(r"-----BEGIN (?:RSA |EC |OPENSSH |DSA |PGP |ENCRYPTED )?PRIVATE KEY( BLOCK)?-----")),
    # user:password@host inside a URL. Placeholders (<x>, ${x}, $X, {{x}}) are not matched.
    ("url-credentials", re.compile(r"\b[a-z][a-z0-9+.-]*://[^\s/:@'\"<>${}]+:[^\s/@'\"<>${}]{3,}@[A-Za-z0-9._\[-]+")),
    ("generic-assignment", re.compile(
        r"(?i)\b(?:api[_-]?key|secret|token|passw(?:or)?d)\b\s*[:=]\s*[\"']([A-Za-z0-9/+_=-]{24,})[\"']")),
    # Unquoted KEY=value / KEY: value for secret-ish key names. Value must be 20+ chars, contain a
    # digit and a letter, and no "(" or "$" (so code identifiers, calls and variable refs do not match).
    ("unquoted-assignment", re.compile(
        r"(?im)^[ \t]*(?:export[ \t]+)?[A-Z0-9_.-]*" + _KEYWORDS + r"[A-Z0-9_.-]*[ \t]*[:=][ \t]*"
        r"(?=[A-Za-z0-9/+_=.~-]*[0-9])(?=[A-Za-z0-9/+_=.~-]*[A-Za-z])[A-Za-z0-9/+_=.~-]{20,}[ \t]*(?:\#.*)?$")),
]
# Patterns that are only applied to file types where unquoted assignments are config, not code.
PATH_SCOPED_PATTERNS = {
    "unquoted-assignment": ("*.env", ".env*", "*/.env*", "*.yml", "*.yaml", "*.properties", "*.ini",
                            "*.cfg", "*.conf", "*.toml", "*.envrc", ".envrc"),
}

# Secret-type file names (S-SEC-003). Basename match, case-insensitive.
SECRET_FILENAME_GLOBS = ("*.p12", "*.pfx", "*.p8", "*.mobileprovision", "*.pem", "*.key",
                         "id_rsa*", "id_ed25519*", ".env", ".env.*", "*.env", ".netrc", ".git-credentials")
# Template names that are meant to be committed (they hold no values).
SECRET_FILENAME_ALLOW = (".env.example", ".env.sample", ".env.template", ".env.dist", "id_rsa*.pub", "id_ed25519*.pub")

# Protected paths (M0-09F, B4/G-8).
PROTECTED_GLOBS = (
    "spec/**", "scripts/**", "tooling/**", ".githooks/**", ".github/**", "Tests/Gate/**", "Tests/Fixtures/**",
    "implementation/QUALITY_GATE_DESIGN.md", "CLAUDE.md", ".claude/**", "CODEOWNERS", ".github/CODEOWNERS",
    ".gitattributes", ".gitmodules", ".gitignore",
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


def scan_text_for_secrets(text: str, path: str | None = None) -> list[str]:
    """Pattern names that match. `path` (optional) enables file-type scoped patterns."""
    return [name for name, pat in SECRET_PATTERNS if _pattern_applies(name, path) and pat.search(text)]


def redact(text: str) -> str:
    """Replace every secret match with [REDACTED:<pattern-name>] (R7). All patterns, no path scoping."""
    for name, pat in SECRET_PATTERNS:
        text = pat.sub(f"[REDACTED:{name}]", text)
    return text


def secret_filename_hit(path: str) -> bool:
    base = path.rsplit("/", 1)[-1].lower()
    if any(fnmatch.fnmatch(base, g) for g in SECRET_FILENAME_ALLOW):
        return False
    return any(fnmatch.fnmatch(base, g) for g in SECRET_FILENAME_GLOBS)


def secret_filenames(paths) -> list[str]:
    """S-SEC-003: the paths whose file name is a secret type."""
    return [p for p in paths if secret_filename_hit(p)]


def _scan_bytes(path: str, blob: bytes) -> list[str]:
    if len(blob) > MAX_SCAN_BYTES:
        return ["file-too-large"]  # S-SEC-004: never a silent skip
    return scan_text_for_secrets(blob.decode("utf-8", errors="replace"), path)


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


def history_secret_scan(git, base: str, head: str) -> list[tuple[str, str, str]]:
    """S-SEC-002: scan every commit in base..head. Returns [(commit_sha, path, pattern-name)].

    Only added lines are scanned (lines not present in the parent blob), so a secret that was
    added and removed again within the range is still found. Paths are read with -z. An
    unreadable blob is reported as pattern "unreadable-blob", a blob over 2 MB as "file-too-large",
    a secret-type file name as "secret-filename". A bad base/head raises (fail closed).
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

    raw = git.run("rev-list", "--reverse", f"{base}..{head}").stdout.decode().split()
    zeros = "0" * 40
    for commit in raw:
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
            new_lines = new.decode("utf-8", errors="replace").split("\n")
            if old_sha != zeros:
                old = blob_bytes(old_sha)
                if old is None:
                    add(commit, path, "unreadable-blob")
                    old_lines: set[str] = set()
                else:
                    old_lines = set(old.decode("utf-8", errors="replace").split("\n"))
                new_lines = [l for l in new_lines if l not in old_lines]
            for name in scan_text_for_secrets("\n".join(new_lines), path):
                add(commit, path, name)
    return findings


USES_RE = re.compile(r"^\s*-?\s*uses:\s*['\"]?([^'\"\s#]+)")
SHA_PIN_RE = re.compile(r"@[0-9a-f]{40}$")


def workflow_paths(git, staged: bool = False) -> list[str]:
    """Workflow files to lint: staged (index) in commit mode, else tracked + untracked."""
    if staged:
        files = git.paths("diff", "--cached", "--name-only", "--diff-filter=ACMRT")
        # Also lint workflows already in the index when only another file changed.
        files += git.paths("ls-files", "--cached")
        files = sorted(set(files))
    else:
        files = git.paths("ls-files", "-co", "--exclude-standard")
    return [f for f in files if re.match(r"^\.github/workflows/[^/]+\.ya?ml$", f)]


def _code_lines(lines: list[str]) -> list[tuple[int, str]]:
    return [(n, l) for n, l in enumerate(lines, start=1) if not l.lstrip().startswith("#")]


def _indent(line: str) -> int:
    return len(line) - len(line.lstrip(" "))


def _run_blocks(lines: list[str]) -> list[tuple[int, str]]:
    """(line number, text) of every `run:` value, inline or block scalar."""
    out = []
    n = 0
    while n < len(lines):
        line = lines[n]
        m = re.match(r"^(\s*)(-\s+)?run\s*:\s*(.*)$", line)
        if not m or line.lstrip().startswith("#"):
            n += 1
            continue
        base = len(m.group(1))  # block lines must be indented deeper than the key (or its dash)
        out.append((n + 1, m.group(3)))
        k = n + 1
        while k < len(lines) and (not lines[k].strip() or _indent(lines[k]) > base):
            if lines[k].strip():
                out.append((k + 1, lines[k]))
            k += 1
        n = k
    return out


def workflow_lint(repo: Path, read=None, paths=None) -> list[tuple[str, str, str]]:
    """Stdlib policy lint of workflow files. Returns [(code, file[:line], message)].

    `paths` lists repo-relative workflow files (default: .github/workflows/*.y(a)ml on disk).
    `read(path) -> bytes | None` returns the content to lint (default: the working file). Commit
    mode passes a reader of the staged blob; None is a finding (S-WF-000, fail closed).

    Line-based on purpose (no YAML library): the rules are about tokens that must
    never appear, so a textual check is conservative.
    """
    out = []
    if read is None:
        def read(rel: str):  # noqa: E306
            try:
                return (repo / rel).read_bytes()
            except OSError:
                return None
    if paths is None:
        wf_dir = repo / ".github" / "workflows"
        if not wf_dir.is_dir():
            return out
        paths = [str(w.relative_to(repo)) for w in sorted(list(wf_dir.glob("*.yml")) + list(wf_dir.glob("*.yaml")))]
    for rel in paths:
        raw = read(rel)
        if raw is None:
            out.append(("S-WF-000", rel, "workflow content unreadable (fail closed)"))
            continue
        text = raw.decode("utf-8", errors="replace")
        lines = text.split("\n")
        code = _code_lines(lines)
        if re.search(r"^\s*pull_request_target\s*:", text, re.M) or re.search(r"\bpull_request_target\b", text):
            out.append(("S-WF-001", rel, "pull_request_target is forbidden"))
        if not re.search(r"^permissions\s*:", text, re.M):
            out.append(("S-WF-002", rel, "no top-level permissions block"))
        elif re.search(r"^permissions\s*:\s*write-all", text, re.M):
            out.append(("S-WF-002", rel, "top-level permissions: write-all"))
        if re.search(r"\$\{\{\s*secrets\.", text):
            out.append(("S-WF-003", rel, "workflow references secrets.* (no repository secrets in routine workflows)"))
        for n, line in enumerate(lines, start=1):
            m = USES_RE.match(line)
            if not m:
                continue
            ref = m.group(1)
            if ref.startswith("./") or ref.startswith("docker://"):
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

        # S-WF-007: any secrets reference, including secrets: inherit
        for n, l in code:
            if re.search(r"\bsecrets\s*(?:\.|\[|\}\})", l) or re.search(r"^\s*secrets\s*:\s*inherit\b", l):
                out.append(("S-WF-007", f"{rel}:{n}", "secrets reference (including secrets: inherit)"))
        # S-WF-008: write-all, id-token: write, any write permission in a permissions block
        n = 0
        while n < len(lines):
            l = lines[n]
            m = re.match(r"^(\s*)permissions\s*:\s*(.*)$", l)
            if m and not l.lstrip().startswith("#"):
                inline = m.group(2).split("#")[0].strip()
                base = len(m.group(1))
                block = [(n + 1, inline)] if inline else []
                k = n + 1
                while k < len(lines) and (not lines[k].strip() or _indent(lines[k]) > base):
                    if lines[k].strip() and not lines[k].lstrip().startswith("#"):
                        block.append((k + 1, lines[k]))
                    k += 1
                for ln, txt in block:
                    if re.search(r"write-all", txt):
                        out.append(("S-WF-008", f"{rel}:{ln}", "permissions: write-all"))
                    elif re.search(r"id-token\s*:\s*['\"]?write", txt):
                        out.append(("S-WF-008", f"{rel}:{ln}", "id-token: write"))
                    elif re.search(r":\s*['\"]?write\b", txt):
                        out.append(("S-WF-008", f"{rel}:{ln}", "write permission in a workflow"))
                n = k
            else:
                n += 1
        # S-WF-009: privileged / comment-driven triggers
        for n, l in code:
            if re.search(r"\b(workflow_run|issue_comment|pull_request_review_comment|pull_request_review)\b", l):
                out.append(("S-WF-009", f"{rel}:{n}", "forbidden trigger (workflow_run / issue_comment / pull_request_review*)"))
        # S-WF-010: untrusted context inside run:
        for n, l in _run_blocks(lines):
            if l.lstrip().startswith("#"):
                continue
            if re.search(r"\$\{\{[^}]*\b(?:github\.event\.|github\.head_ref|inputs\.)", l):
                out.append(("S-WF-010", f"{rel}:{n}", "untrusted ${{ }} context expanded inside run:"))
        # S-WF-011: self-hosted runners
        for n, l in code:
            if re.search(r"\bruns-on\s*:.*\bself-hosted\b", l) or re.match(r"^\s*-\s*['\"]?self-hosted['\"]?\s*$", l):
                out.append(("S-WF-011", f"{rel}:{n}", "self-hosted runner"))
        # S-WF-012: docker:// without a sha256 digest
        for n, l in code:
            for dm in re.finditer(r"docker://\S+", l):
                if not re.search(r"@sha256:[0-9a-f]{64}", dm.group(0)):
                    out.append(("S-WF-012", f"{rel}:{n}", "docker:// reference without @sha256 digest"))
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


def codeowners_coverage(repo: Path, globs=PROTECTED_GLOBS) -> list[str]:
    """B4/G-8: protected globs NOT covered by an owned CODEOWNERS rule (last match wins).

    Missing CODEOWNERS means every glob is uncovered. A rule without owners does not cover.
    """
    f = codeowners_path(repo)
    if f is None:
        return list(globs)
    rules = []
    for raw in f.read_text(encoding="utf-8", errors="replace").splitlines():
        line = raw.split(" #")[0].strip()
        if not line or line.startswith("#"):
            continue
        parts = line.split()
        rules.append((_codeowners_regex(parts[0]), len(parts) > 1))
    uncovered = []
    for g in globs:
        sample = g.replace("**", "x/x").replace("*", "x")
        owned = False
        for rx, has_owner in rules:  # last match wins
            if rx.match(sample):
                owned = has_owner
        if not owned:
            uncovered.append(g)
    return uncovered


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
