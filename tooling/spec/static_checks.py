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

SECRET_PATTERNS = [
    ("github-token", re.compile(r"\b(gh[pousr]_[A-Za-z0-9]{36,}|github_pat_[A-Za-z0-9_]{60,})\b")),
    ("aws-access-key", re.compile(r"\b(AKIA|ASIA)[A-Z0-9]{16}\b")),
    ("anthropic-key", re.compile(r"\bsk-ant-[A-Za-z0-9_-]{20,}")),
    ("openai-style-key", re.compile(r"\bsk-(?:proj-)?[A-Za-z0-9]{32,}\b")),
    ("google-api-key", re.compile(r"\bAIza[0-9A-Za-z_-]{35}\b")),
    ("slack-token", re.compile(r"\bxox[abposr]-[A-Za-z0-9-]{10,}")),
    ("private-key", re.compile(r"-----BEGIN (?:RSA |EC |OPENSSH |DSA |PGP |ENCRYPTED )?PRIVATE KEY( BLOCK)?-----")),
    ("generic-assignment", re.compile(
        r"""(?i)\b(?:api[_-]?key|secret|token|passw(?:or)?d)\b\s*[:=]\s*["']([A-Za-z0-9/+_=-]{24,})["']""")),
]
# Paths whose purpose is to hold deliberately fake secrets for scanner tests.
SECRET_ALLOW_GLOBS = ("Tests/Fixtures/Secrets/**",)

PROTECTED_GLOBS = (
    "product/**", "acceptance/**", "qa/**", "spec/requirements*", "spec/acceptance*", "spec/approv*",
    "scripts/quality-gate*", "tooling/spec/**", ".githooks/**", "spec/gate-profiles*", "spec/quarantine*",
    "spec/waivers*", "spec/baseline*", ".github/**", ".claude/**", "CLAUDE.md", "team/**", "automation/**",
    "architecture/**", "**/*.entitlements", "**/Info.plist", "**/PrivacyInfo.xcprivacy", "**/Package.swift",
    "**/Package.resolved", "**/package.json", "**/package-lock.json", "**/Vendor/**", "LICENSE*", "NOTICE*",
    "SECURITY.md",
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


def scan_text_for_secrets(text: str) -> list[str]:
    hits = []
    for name, pat in SECRET_PATTERNS:
        if pat.search(text):
            hits.append(name)
    return hits


def secret_scan(repo: Path, git, staged_only: bool) -> list[tuple[str, str]]:
    """Return [(path, pattern-name)]. Never returns the secret itself."""
    findings = []
    if staged_only:
        files = git.paths("diff", "--cached", "--name-only", "--diff-filter=ACMRT")
        for f in files:
            if _match(f, SECRET_ALLOW_GLOBS):
                continue
            blob = git.show_bytes(":0", f)  # staged content
            if blob is None:
                # Fail closed: an unreadable staged file is never silently skipped (M0-06d B1).
                findings.append((f, "unreadable-staged-file"))
                continue
            for name in scan_text_for_secrets(blob.decode("utf-8", errors="replace")):
                findings.append((f, name))
    else:
        for f in git.paths("ls-files", "-co", "--exclude-standard"):
            p = repo / f
            if _match(f, SECRET_ALLOW_GLOBS) or not p.is_file() or p.stat().st_size > 2_000_000:
                continue
            for name in scan_text_for_secrets(p.read_text(encoding="utf-8", errors="replace")):
                findings.append((f, name))
    return findings


USES_RE = re.compile(r"^\s*-?\s*uses:\s*['\"]?([^'\"\s#]+)")
SHA_PIN_RE = re.compile(r"@[0-9a-f]{40}$")


def workflow_lint(repo: Path) -> list[tuple[str, str, str]]:
    """Stdlib policy lint of .github/workflows/*.yml. Returns [(code, file, message)].

    Line-based on purpose (no YAML library): the rules are about tokens that must
    never appear, so a textual check is conservative.
    """
    out = []
    wf_dir = repo / ".github" / "workflows"
    if not wf_dir.is_dir():
        return out
    for wf in sorted(list(wf_dir.glob("*.yml")) + list(wf_dir.glob("*.yaml"))):
        rel = str(wf.relative_to(repo))
        text = wf.read_text(encoding="utf-8")
        lines = text.split("\n")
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
    return out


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
