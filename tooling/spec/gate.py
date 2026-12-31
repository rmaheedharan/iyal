"""IYAL canonical quality gate (M0-09). Entry point: ./scripts/quality-gate <mode>.

Standard library only (Python 3.11+). Design: implementation/QUALITY_GATE_DESIGN.md.
Contract clarifications A1–A20: recorded by Iniya in Tests/Gate/CONTRACT_QUESTIONS.md.

Principles enforced here:
  * fail closed: missing tool/catalogue/schema/runner -> exit 16, never a pass
  * NOT_RUN / DEFERRED_TO_CI are never PASS
  * reports are written outside the repository; git status must be identical
    before and after the gate (ENG-BOOT-008)
"""
from __future__ import annotations

import argparse
import contextlib
import datetime as dt
import hashlib
import json
import os
import platform
import re
import shutil
import subprocess
import sys
import tempfile
import time
import traceback
import unittest
from pathlib import Path

sys.dont_write_bytecode = True
HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))

import catalog  # noqa: E402
import docs_only  # noqa: E402
import static_checks  # noqa: E402
import validate  # noqa: E402
import xcresult  # noqa: E402
import xcode_checks  # noqa: E402

SCHEMA_VERSION = "1.0"
MODES = ("spec", "static", "unit", "acceptance", "impacted", "commit", "pr", "push", "release", "selftest")
BASELINEABLE = {"V-REQ-001", "V-REQ-002", "V-PRI-001"}
EXIT = {"ok": 0, "usage": 2, "spec": 10, "static": 11, "unit": 12, "acceptance": 13, "skip": 14,
        "spec_change": 15, "env": 16, "report": 17}
# NOT_NEEDED: only for macOS build/test results of a PR that the gate itself verified as docs-only
# (CI-DOCS-SKIP-001, see docs_only.py). Never set on any other path.
STATUSES = ("PASS", "FAIL", "BLOCKED", "NOT_RUN", "DEFERRED_TO_CI", "SKIPPED", "QUARANTINED", "WAIVED",
            "KNOWN_GAP", "NOT_NEEDED")


class Usage(Exception):
    pass


class EnvMissing(Exception):
    pass


DEFAULT_TEST_TIMEOUT_S = 600


def gate_jobs() -> int:
    """SHIP-03: how many Python test files run at the same time. Default: the number of CPUs.
    IYAL_GATE_JOBS (a whole number from 1 to 64) overrides it; any other value is ignored."""
    raw = os.environ.get("IYAL_GATE_JOBS", "")
    if raw.isdigit() and 1 <= int(raw) <= 64:
        return int(raw)
    return max(1, os.cpu_count() or 1)
DECISIONS = ("ALLOW", "ALLOW_LOCAL_DEFERRED", "BLOCK")

# Structured Python test runner (M0-09R G-6): one JSON line with per-test outcomes, so known
# issues, expected failures and skips are never read as PASS from free text.
PY_RUNNER = r"""
import json, sys, unittest
target = sys.argv[1]
loader = unittest.TestLoader()
if target.endswith('.py'):
    import importlib.util, os
    sys.path.insert(0, os.path.dirname(os.path.abspath(target)))
    spec = importlib.util.spec_from_file_location('iyal_gate_target', target)
    mod = importlib.util.module_from_spec(spec); spec.loader.exec_module(mod)
    suite = loader.loadTestsFromModule(mod)
else:
    suite = loader.discover(target, pattern='test_*.py', top_level_dir=target)
class R(unittest.TextTestResult):
    def __init__(self, *a, **k):
        super().__init__(*a, **k); self.out = []
    def addSuccess(self, t): super().addSuccess(t); self.out.append((t.id(), 'pass'))
    def addFailure(self, t, e): super().addFailure(t, e); self.out.append((t.id(), 'fail'))
    def addError(self, t, e): super().addError(t, e); self.out.append((t.id(), 'error'))
    def addSkip(self, t, r): super().addSkip(t, r); self.out.append((t.id(), 'skip'))
    def addExpectedFailure(self, t, e): super().addExpectedFailure(t, e); self.out.append((t.id(), 'expected_failure'))
    def addUnexpectedSuccess(self, t): super().addUnexpectedSuccess(t); self.out.append((t.id(), 'unexpected_success'))
    def addSubTest(self, t, st, e):
        super().addSubTest(t, st, e)
        if e is not None: self.out.append((st.id(), 'fail'))
runner = unittest.TextTestRunner(stream=sys.stderr, verbosity=2, resultclass=R)
res = runner.run(suite)
print('IYAL-GATE-RESULTS ' + json.dumps(res.out))
"""


def classify_outcomes(outcomes: list[tuple[str, str]]) -> str:
    """Aggregate per-test outcomes. Never PASS on zero tests, skips or known issues."""
    kinds = {k for _, k in outcomes}
    if not outcomes:
        return "NOT_RUN"
    if kinds & {"fail", "error", "unexpected_success"}:
        return "FAIL"
    if kinds & {"expected_failure", "known_issue"}:
        return "KNOWN_ISSUE"
    if "skip" in kinds:
        return "SKIPPED"
    return "PASS"


def _redact(text: str) -> str:
    """Redact secrets before anything reaches a report (M0-06d R7). Fails loudly if redact is missing."""
    return static_checks.redact(text)


def _tail(text: str, n: int) -> str:
    """Redact the WHOLE text first, then cut, so a token split at the cut cannot leak (M0-09F round 1)."""
    return _redact(text)[-n:]


MAX_NAMED = 40        # most failing test names listed in one evidence line
MAX_NAMES_CHARS = 1500  # cap for that line, so a huge failure list cannot flood the report


def failing_names_evidence(outcomes) -> list[str]:
    """Evidence line that always names the failing tests (kind "fail"; known issues listed apart), taken
    from the structured runner, not from the log tail. Redacted. Empty list when nothing failed."""
    out = []
    for kinds, label in ((("fail", "error", "unexpected_success"), "failing tests"),
                         (("known_issue", "expected_failure"), "known-issue tests")):
        names = sorted({str(n) for n, k in outcomes or [] if k in kinds})
        if not names:
            continue
        shown = names[:MAX_NAMED]
        line = f"{label} ({len(names)}): " + ", ".join(shown)
        if len(names) > len(shown):
            line += f", ... and {len(names) - len(shown)} more"
        line = _redact(line)
        if len(line) > MAX_NAMES_CHARS:
            line = line[:MAX_NAMES_CHARS] + " ...(truncated)"
        out.append(line)
    return out


def failure_evidence(log: str, outcomes, n: int = 400) -> list[str]:
    """Names of failing tests first (never cut away by the tail), then the redacted log tail."""
    return failing_names_evidence(outcomes) + [log[-n:]]


NESTED_ENV = "IYAL_GATE_NESTED_TOKEN"
SCRUB_ENV_PREFIXES = ("GIT_", "IYAL_GATE")  # never leak the hook's git/gate state into sandboxes


def scrubbed_env(extra: dict | None = None) -> dict:
    env = {k: v for k, v in os.environ.items() if not k.startswith(SCRUB_ENV_PREFIXES)}
    env["PYTHONDONTWRITEBYTECODE"] = "1"
    env.update(extra or {})
    return env


def run_bounded(cmd: list[str], cwd: Path, env: dict, timeout: int) -> tuple[int | None, str, str]:
    """Run with a timeout that kills the whole process group (M0-09F round 1, G-6). rc None = timeout."""
    import signal
    proc = subprocess.Popen(cmd, cwd=cwd, env=env, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                            stdin=subprocess.DEVNULL, text=True, start_new_session=True)
    try:
        out, err = proc.communicate(timeout=timeout)
        return proc.returncode, out, err
    except subprocess.TimeoutExpired:
        try:
            os.killpg(proc.pid, signal.SIGKILL)
        except OSError:
            pass
        out, err = proc.communicate()
        return None, out or "", err or ""


def _printable(text: str) -> str:
    """Text for logs: every non-printable character (controls, bidi marks, lone surrogates) as an escape."""
    return "".join(ch if ch.isprintable() else (f"\\x{ord(ch):02x}" if ord(ch) < 0x100 else
                                                 f"\\u{ord(ch):04x}" if ord(ch) < 0x10000 else f"\\U{ord(ch):08x}")
                   for ch in text)


def _toml_quote(text: str) -> str:
    """A TOML basic string: quote and backslash escaped, control and non-ASCII characters as \\UXXXXXXXX.
    Raises ValueError for a lone surrogate (no valid TOML form)."""
    out = []
    for ch in text:
        if 0xD800 <= ord(ch) <= 0xDFFF:
            raise ValueError("lone surrogate in the text; it cannot be written as valid TOML")
        if ch in '"\\':
            out.append("\\" + ch)
        elif ch.isascii() and ch.isprintable():
            out.append(ch)
        else:
            out.append(f"\\U{ord(ch):08X}")
    return '"' + "".join(out) + '"'


_WITHDRAW = r"(?i)\b(?:superseded|supersedes|revoked|rejected|withdrawn|retracted|replaced|cancell?ed|void|obsolete|reverted)\b"
# Closed rule: ACCEPTED, optionally WITH CONDITIONS, optionally ONE parenthesised note, optionally ", provisional",
# then a tail that is EXACTLY one of _STATUS_TAILS (round 5: an allow-list of the tails the logs already use; any
# other text after ACCEPTED voids the acceptance). The em dash is the only non-ASCII character allowed.
_STATUS_RE = re.compile(r"ACCEPTED(?: WITH CONDITIONS)?(?: \((?P<note>[^()]*)\))?(?:, provisional)?"
                        r"(?P<tail>.*)\Z", re.S)
_STATUS_TAILS = frozenset({
    "",
    "\u2014 Kaviya's option",
    "\u2014 audit first",
    "\u2014 team adds the paths to CODEOWNERS",
    "\u2014 temporary; list may only shrink; Kaviya proposes priorities for owner approval",
    "\u2014 reviews say CHANGES REQUIRED before merge to main / M0-10",
    "\u2014 conditions open",
    "; minimum OS = working assumption, confirm at SPK-TOOL-01",
    ": CI uses Xcode 26.6 on macos-26, minimum macOS 26; no Xcode 27-only features until GitHub ships Xcode 27",
    "as confirmed existing requirement",
    "\u2014 as confirmed existing requirement",
})
# Negative or conditional words in the parenthesised note void an acceptance ("ACCEPTED (not approved)").
_STATUS_NEG = (r"(?i)\b(?:not|no|pending|awaiting|proposed|draft|expired|expires|deprecated|on hold|suspended)\b|\?")


# Round 6: the parenthesised note is an allow-list too. These are the note forms the three decision logs use today;
# any other note (even a harmless-looking one) leaves the row not accepted until the owner adds the form here.
_STATUS_NOTES = frozenset({
    "team", "team, technical", "working assumption", "verified", "same", "partial", "bootstrap", "architecture",
    "Arul, team-level design", "human mandate, 2026-12-06 session prompt",
    "team; stricter wording of an owner-accepted condition",
    "scoped-review behaviour to be verified on first PRs",
    'owner: "choose the best recommended path"',
})
_STATUS_NOTE_DATED = re.compile(r"owner, (\d{4})-(\d{2})-(\d{2})\Z")


def _status_note_ok(note: str) -> bool:
    """True for a note form the logs use: one of _STATUS_NOTES, or "owner, YYYY-MM-DD" (a real date)."""
    if note in _STATUS_NOTES:
        return True
    m = _STATUS_NOTE_DATED.match(note)
    if not m:
        return False
    try:
        dt.date(int(m.group(1)), int(m.group(2)), int(m.group(3)))
    except ValueError:
        return False
    return True


def _status_accepted(cell: str) -> bool:
    """True when the Status cell is ACCEPTED in one of the closed forms the log uses: an optional ASCII note
    without negative or withdrawing words, then a tail from _STATUS_TAILS (exact). Non-ASCII look-alikes void it."""
    c = re.sub(r"[*_`]", "", cell).strip()
    if not c.replace("\u2014", "").isascii():
        return False
    m = _STATUS_RE.match(c)
    if not m:
        return False
    note = m.group("note")
    if note is not None and not _status_note_ok(note):
        return False
    note = note or ""
    raw_tail = m.group("tail") or ""
    tail = raw_tail.strip()
    if tail and tail[0] not in ";:" and not raw_tail[0].isspace():
        return False  # "ACCEPTEDas confirmed ..."
    return tail in _STATUS_TAILS and not (_re_search(note) or re.search(_STATUS_NEG, note))


def _re_search(t: str | None) -> bool:
    return bool(t) and re.search(_WITHDRAW, t) is not None


def decision_log_accepted(root: Path, text: str | None = None) -> set[str] | None:
    """IDs whose Status column in project/DECISION_LOG.md says ACCEPTED. None if the log is absent.

    `text` is the log content (the gate passes the file AT THE BASE, so a branch cannot edit its own
    approval; N5). Without it the working-tree file is read.

    The Status column is found from the header row of each table (a cell named Status) and is forgotten at
    the end of the table. A row counts only when that cell matches the closed ACCEPTED form
    (see _status_accepted; "ACCEPTED? no, REJECTED", "ACCEPTED (superseded ...)" and "ACCEPTED - pending ..." do
    not count: negative or conditional words in the note or the trailing text void it).
    A later table WITHOUT a Status column that holds a row for the same ID counts as a non-acceptance for that
    ID (fails closed): the LAST row wins, and a row without a Status cell is never an acceptance.
    Known limit: an ID must end in a digit, so rows such as D10-RES, D-07b and D-09(a) never match (old behaviour;
    nothing in spec/decisions.toml refers to them).
    Rows inside code blocks and HTML comments are ignored. The LAST row for an ID wins (the log records
    AWAITING first and ACCEPTED later, and a later "superseded" row cancels an acceptance).
    """
    if text is None:
        log = root / "project" / "DECISION_LOG.md"
        if not log.is_file():
            return None
        text = log.read_text(encoding="utf-8", errors="replace")
    text = re.sub(r"<!--.*?(?:-->|\Z)", "", text, flags=re.S)
    rows: dict[str, list[bool]] = {}
    status_col = None
    prev_low: list[str] = []
    in_fence = False
    for line in text.splitlines():
        if re.match(r"\s*(```|~~~)", line):
            in_fence = not in_fence
            status_col, prev_low = None, []
            continue
        if in_fence:
            continue
        if not line.strip():
            continue  # a blank line inside a table does not end it (the next heading or text does)
        if not line.lstrip().startswith("|"):
            status_col, prev_low = None, []  # the table ended
            continue
        if re.fullmatch(r"[-:| ]+", line.strip()):
            # separator row: the row before it is the header of a NEW table; forget the old Status column
            status_col = prev_low.index("status") if "status" in prev_low else None
            continue
        # a pipe inside a code span (`a|b`) or an escaped pipe (\\|) is not a cell separator
        flat = re.sub(r"`[^`]*`", lambda m: m.group(0).replace("|", "\x00"), line.strip()).replace("\\|", "\x00")
        cells = [c.strip() for c in flat.strip("|").split("|")]
        low = [re.sub(r"[*_` ]", "", c).lower() for c in cells]
        prev_low = low
        if low[0] == "id":  # header row (the separator row after it sets the column)
            continue
        m = re.match(r"^[*_` ]*([A-Z][A-Z0-9-]*[0-9])[*_` ]*$", cells[0])
        if m and status_col is not None and status_col < len(cells):
            rows.setdefault(m.group(1), []).append(_status_accepted(cells[status_col]))
        elif m:
            rows.setdefault(m.group(1), []).append(False)
    return {i for i, v in rows.items() if v and v[-1]}


def nested_token_valid() -> bool:
    """True only for a gate started by this gate's own self-test runner (never in CI).

    The parent writes a random token to a private file and passes "<path>:<token>". A bare
    environment flag is not enough (M0-09F round 1, Yazhini). Local runs remain spoofable by
    design; CI is the authority and never honours this.
    """
    if os.environ.get("GITHUB_ACTIONS") == "true" or os.environ.get("CI") == "true":
        return False
    val = os.environ.get(NESTED_ENV, "")
    path, _, token = val.rpartition(":")
    if not path or len(token) < 32:
        return False
    try:
        st = os.stat(path)
        if st.st_uid != os.getuid() or (st.st_mode & 0o077):
            return False
        return Path(path).read_text(encoding="utf-8").strip() == token
    except OSError:
        return False


# --------------------------------------------------------------------------- git
class Git:
    def __init__(self, repo: Path):
        self.repo = repo

    def run(self, *args: str, check: bool = True) -> subprocess.CompletedProcess:
        res = subprocess.run(["git", "-C", str(self.repo), *args], capture_output=True)
        if check and res.returncode != 0:
            raise EnvMissing(f"git {' '.join(args)} failed: {res.stderr.decode(errors='replace').strip()}")
        return res

    def out(self, *args: str) -> str:
        return self.run(*args).stdout.decode("utf-8", errors="replace")

    def lines(self, *args: str) -> list[str]:
        return [l for l in self.out(*args).split("\n") if l]

    def paths(self, *args: str) -> list[str]:
        """Path listings with -z, so non-ASCII and special names are never quoted (M0-06d B1)."""
        cmd = [args[0], "-z", *args[1:]]
        raw = self.run(*cmd).stdout
        return [p.decode("utf-8", errors="surrogateescape") for p in raw.split(b"\0") if p]

    def show_bytes(self, ref: str, path: str) -> bytes | None:
        spec = f"{ref}:{path}" if ref != ":0" else f":0:{path}"
        res = self.run("show", spec, check=False)
        return res.stdout if res.returncode == 0 else None

    def list_entries(self, ref: str, directory: str) -> list[tuple[str, str]]:
        """Sorted (mode, path) pairs of the files directly inside `directory` at a ref (":0" = the index).

        A failing git command raises EnvMissing: the caller must not treat it as "no files".
        """
        if ref == ":0":
            out = self.run("ls-files", "-s", "-z", "--", directory).stdout
        else:
            out = self.run("ls-tree", "-r", "-z", ref, "--", directory).stdout
        entries = []
        for rec in (r for r in out.split(b"\0") if r):
            head, _, path = rec.decode("utf-8", errors="surrogateescape").partition("\t")
            if "/" in path[len(directory) + 1:]:
                continue
            entries.append((head.split()[0], path))
        return sorted(entries, key=lambda e: e[1])

    def head(self) -> str | None:
        res = self.run("rev-parse", "--verify", "-q", "HEAD", check=False)
        return res.stdout.decode().strip() or None

    def status(self) -> str:
        return self.out("status", "--porcelain=v1", "--ignored", "--untracked-files=all")


def find_repo() -> Path:
    try:
        res = subprocess.run(["git", "rev-parse", "--show-toplevel"], capture_output=True, text=True)
    except FileNotFoundError as exc:
        raise EnvMissing("git is not installed") from exc
    if res.returncode != 0:
        raise EnvMissing("not inside a git repository")
    return Path(res.stdout.strip())


# --------------------------------------------------------------------------- environment
def detect_environment() -> dict:
    system = platform.system()
    ci = os.environ.get("CI") == "true" or os.environ.get("GITHUB_ACTIONS") == "true"
    if system == "Darwin" and ci and os.environ.get("RUNNER_OS") == "macOS":
        profile = "macos-hosted"
    elif system == "Darwin":
        profile = "macos-local"
    else:
        profile = "linux-portable"
    if os.environ.get("IYAL_GATE_FORCE_PROFILE") == "linux-portable":
        # Only the stricter profile can be forced (deferred work is never a pass). Lets the gate
        # self-tests behave the same on every OS. Any other value is ignored.
        profile = "linux-portable"

    def ver(cmd: list[str]) -> str | None:
        if not shutil.which(cmd[0]):
            return None
        try:
            r = subprocess.run(cmd, capture_output=True, text=True, timeout=60)
            return (r.stdout or r.stderr).strip().split("\n")[0] or None
        except (OSError, subprocess.SubprocessError):
            return None

    return {
        "profile": profile,
        "os": system,
        "os_version": platform.release(),
        "arch": platform.machine(),
        "python": platform.python_version(),
        "swift": ver(["swift", "--version"]),
        "xcode": ver(["xcodebuild", "-version"]) if system == "Darwin" else None,
        "runner_label": os.environ.get("RUNNER_LABEL") or os.environ.get("ImageOS"),
        "hardware_class": "github-hosted" if ci else "local",
        "ci": ci,
    }


# --------------------------------------------------------------------------- index snapshot
def index_snapshot(git: Git, dest: Path) -> None:
    """Materialise exactly what would be committed (M0-09R G-4; round 2 R2-5).

    `git write-tree` uses the hook's GIT_INDEX_FILE (commit -a / commit -- path), fails on unmerged
    entries and leaves out intent-to-add entries. Blobs are read raw with `ls-tree` + `cat-file`, so
    no `.gitattributes` setting (export-ignore, export-subst, filters) can hide or change a file.
    Submodule gitlinks are not materialised. Symlinks that leave the snapshot are refused.
    """
    tree = git.out("write-tree").strip()
    raw = git.run("ls-tree", "-r", "-z", "--full-tree", tree).stdout
    entries = []
    for rec in raw.split(b"\0"):
        if not rec:
            continue
        meta, _, path = rec.partition(b"\t")
        mode, kind, sha = meta.decode().split()
        if kind != "blob":
            continue  # gitlink (submodule): not materialised
        entries.append((mode, sha, path.decode("utf-8", errors="surrogateescape")))
    if not entries:
        return
    proc = subprocess.run(["git", "-C", str(git.repo), "cat-file", "--batch"], capture_output=True,
                          input=b"".join(f"{sha}\n".encode() for _, sha, _ in entries))
    if proc.returncode != 0:
        raise EnvMissing("git cat-file --batch failed while building the index snapshot")
    out, pos = proc.stdout, 0
    root = dest.resolve()
    for mode, sha, rel in entries:
        header_end = out.index(b"\n", pos)
        size = int(out[pos:header_end].split()[2])
        data = out[header_end + 1: header_end + 1 + size]
        pos = header_end + 1 + size + 1
        target = dest / rel
        if not str(target.resolve(strict=False)).startswith(str(root) + os.sep):
            raise EnvMissing(f"staged path {rel!r} escapes the snapshot")
        target.parent.mkdir(parents=True, exist_ok=True)
        if mode == "120000":
            link = data.decode("utf-8", errors="surrogateescape")
            resolved = (target.parent / link).resolve(strict=False)
            if os.path.isabs(link) or not str(resolved).startswith(str(root) + os.sep):
                raise EnvMissing(f"staged symlink {rel} points outside the repository")
            os.symlink(link, target)
        else:
            target.write_bytes(data)
            if mode == "100755":
                os.chmod(target, 0o755)


# --------------------------------------------------------------------------- report location
def worktree_fingerprint(git: Git) -> str:
    h = hashlib.sha256()
    h.update(git.run("diff", "HEAD", "--binary", check=False).stdout)
    h.update(git.run("diff", "--cached", "--binary", check=False).stdout)
    for f in git.paths("ls-files", "--others", "--exclude-standard"):
        h.update(f.encode())
        p = git.repo / f
        if p.is_file():
            h.update(catalog.file_sha256(p).encode())
    return h.hexdigest()[:12]


def report_dir(git: Git, env: dict, status_before: str) -> tuple[Path, str]:
    head = git.head() or "nohead"
    dirty = any(not l.startswith("!!") for l in status_before.split("\n") if l)
    rid = head if not dirty else f"{head}-wt{worktree_fingerprint(git)}"
    if os.environ.get("IYAL_GATE_REPORT_DIR"):
        base = Path(os.environ["IYAL_GATE_REPORT_DIR"])
        return base, rid
    if env["ci"] and os.environ.get("RUNNER_TEMP"):
        base = Path(os.environ["RUNNER_TEMP"]) / "iyal-quality"
    elif platform.system() == "Darwin" and not os.environ.get("XDG_CACHE_HOME"):
        base = Path.home() / "Library" / "Caches" / "iyal-dev" / "quality"
    else:
        base = Path(os.environ.get("XDG_CACHE_HOME") or Path.home() / ".cache") / "iyal-dev" / "quality"
    return base / rid, rid


# --------------------------------------------------------------------------- minimal JSON-schema check
def schema_errors(value, schema: dict, path: str = "$") -> list[str]:
    errs: list[str] = []
    t = schema.get("type")
    types = {"object": dict, "array": list, "string": str, "integer": int, "number": (int, float),
             "boolean": bool, "null": type(None)}
    if t:
        allowed = t if isinstance(t, list) else [t]
        if not any(isinstance(value, types[x]) and not (x in ("integer", "number") and isinstance(value, bool))
                   for x in allowed):
            return [f"{path}: expected {t}"]
    if "enum" in schema and value not in schema["enum"]:
        errs.append(f"{path}: {value!r} not in enum")
    if isinstance(value, dict):
        for k in schema.get("required", []):
            if k not in value:
                errs.append(f"{path}: missing required field {k!r}")
        for k, sub in (schema.get("properties") or {}).items():
            if k in value:
                errs += schema_errors(value[k], sub, f"{path}.{k}")
    if isinstance(value, list) and "items" in schema:
        for i, item in enumerate(value):
            errs += schema_errors(item, schema["items"], f"{path}[{i}]")
    return errs


# --------------------------------------------------------------------------- the run
class Run:
    def __init__(self, mode: str, args, repo: Path, git: Git, env: dict):
        self.mode, self.args, self.repo, self.git, self.env = mode, args, repo, git, env
        # Content root: the working tree, or in commit mode a snapshot of the index (M0-09R G-4).
        self.root = repo
        self.selftest_done = False
        self.findings: list[dict] = []
        self.results: list[dict] = []
        self.stage_codes: list[int] = []
        self.counts: dict = {}
        self.coverage: dict = {"ac_total": 0, "ac_with_required_tests": 0, "unmapped": []}
        self.skipped: list = []
        self.quarantined: list = []
        self.deferred: list = []
        self.security_scan: dict = {"status": "NOT_RUN"}
        self.spec_change_check: dict = {"status": "NOT_RUN"}
        self.env_missing: list[str] = []
        self.stage_timings: list[dict] = []  # GATE-OD-002 item 1: elapsed time per stage; no gate decision uses it
        self.docs_only = False  # True only after verify_docs_only() checked the diff itself (CI-DOCS-SKIP-001)

    @contextlib.contextmanager
    def timed(self, name: str):
        t0 = time.monotonic()
        try:
            yield
        finally:
            secs = round(time.monotonic() - t0, 3)
            self.stage_timings.append({"stage": name, "elapsed_s": secs})
            print(f"gate-stage-time {name}: {secs} s", file=sys.stderr)

    # findings ---------------------------------------------------------------
    def finding(self, stage: str, code: str, message: str, ref: str = "", status: str = "FAIL") -> None:
        message = _redact(message)
        self.findings.append({"code": code, "message": message, "ref": ref, "stage": stage, "status": status})
        if status == "FAIL":
            print(f"{code}: {message}", file=sys.stderr)

    def result(self, rid: str, kind: str, status: str, test_ids=None, evidence=None) -> None:
        assert status in STATUSES
        self.results.append({"id": rid, "kind": kind, "status": status, "test_ids": test_ids or [],
                             "evidence": [_redact(str(e)) for e in evidence or []]})

    def fail_stage(self, code: int) -> None:
        self.stage_codes.append(code)

    # docs-only (CI-DOCS-SKIP-001) -------------------------------------------------
    def verify_docs_only(self) -> None:
        """pr mode with --docs-only: the gate reads base..HEAD itself and accepts no xcresult only if every changed
        path is on the docs_only allow-list. Anything else fails closed (V-GATE-010); CI's own answer is not trusted."""
        raw = self.git.run("diff", "--raw", "-z", "--no-renames", "--no-abbrev", "--no-ext-diff",
                           self.args.base, "HEAD").stdout
        entries = docs_only.parse_raw_z(raw)
        bad = ["<unparsable git diff --raw output>"] if entries is None else docs_only.offending(entries)
        if bad:
            shown = ", ".join(_printable(b) for b in bad[:5])
            self.finding("xcode", "V-GATE-010", f"--docs-only given but {len(bad)} changed path(s) are not on the "
                                                f"{docs_only.RULE} allow-list (first: {shown}); the macOS build "
                                                "and tests are required")
            self.result("docs-only", "environment", "BLOCKED", evidence=[f"{len(bad)} path(s) not allowed"])
            raise EnvMissing("--docs-only rejected: the diff is not docs-only")
        self.docs_only = True
        self.result("docs-only", "environment", "PASS",
                    evidence=[f"{docs_only.RULE}: {len(entries)} changed path(s), all on the docs-only allow-list"])

    # stage: spec -------------------------------------------------------------
    def stage_spec(self) -> None:
        base_ref = self.args.base or "HEAD"
        if self.git.run("rev-parse", "--verify", "-q", f"{base_ref}^{{commit}}", check=False).returncode != 0:
            if self.args.base or self.git.head():
                raise EnvMissing(f"base ref {base_ref!r} does not resolve to a commit")
            base_ref = None
        try:
            cat = catalog.load_catalog(self.root)
        except catalog.MissingInput as exc:
            self.finding("spec", "V-GATE-000", str(exc))
            raise EnvMissing(str(exc)) from exc
        except catalog.CatalogError as exc:
            self.finding("spec", "V-CAT-001", str(exc))
            self.result("spec", "spec", "FAIL")
            self.fail_stage(EXIT["spec"])
            return
        base = catalog.load_catalog_at_ref(self.repo, base_ref, self.git) if base_ref else None
        self.accepted = self._accepted_decisions(cat, base, base_ref)
        res = validate.validate(self.root, cat, base, accepted=self.accepted)
        if getattr(res, "approvers_introduced", False):
            self.result("approvers-introduced", "spec", "PASS",
                        evidence=["spec/approvers.toml is new versus the base: protected path, human review required"])
        self.counts.update(res.counts)
        self.coverage = res.coverage
        failing = self._apply_baseline(cat, res.findings, base_ref)
        spc = [f for f in failing if f.code.startswith("V-SPC-")]
        # No base compared means V-SPC-001/002 did not run: NOT_RUN, never PASS (M0-09R G-1).
        self.spec_change_check = {"status": ("FAIL" if spc else "PASS") if base is not None else "NOT_RUN",
                                  "base_ref": base_ref, "changes": [f.as_dict() for f in spc]}
        for q in cat.entries("quarantine.toml", "quarantine"):
            self.quarantined.append({k: q.get(k) for k in ("id", "test_id", "owner", "expiry", "affected_ac")})
        if failing:
            codes = {f.code for f in failing}
            if codes <= validate.SPEC_CHANGE_CODES:
                code = EXIT["spec_change"]
            elif all(c.startswith("V-QUA-") for c in codes):
                code = EXIT["skip"]
            else:
                code = EXIT["spec"]
            self.result("spec", "spec", "FAIL")
            self.fail_stage(code)
        else:
            self.result("spec", "spec", "PASS")

    def _accepted_decisions(self, cat: catalog.Catalog, base, base_ref: str | None) -> set[str]:
        """Decisions the gate honours (M0-09F round 1, G-2).

        A decision counts only if it is ACCEPTED in spec/decisions.toml AT THE BASE (so a change cannot
        accept its own decision) and its row in project/DECISION_LOG.md says ACCEPTED. When the base has
        no decisions.toml at all (first introduction), head entries count and the file is a protected
        path that needs human review; this is recorded as evidence.
        """
        head = {str(d.get("id")) for d in cat.entries("decisions.toml", "decision")
                if str(d.get("status", "")).upper() == "ACCEPTED"}
        base_has = base is not None and "decisions.toml" in base.data
        if base_has:
            acc = head & {str(d.get("id")) for d in base.entries("decisions.toml", "decision")
                          if str(d.get("status", "")).upper() == "ACCEPTED"}
        else:
            acc = head
            if head and base_ref:
                self.result("decisions-introduced", "spec", "PASS",
                            evidence=[f"spec/decisions.toml is new versus {base_ref}: protected path, "
                                      "human review required"])
        # N5: the log is read AT THE BASE (a branch cannot edit its own approval). If decisions.toml exists at the
        # base the log must exist there too; otherwise nothing is accepted (fail closed).
        if base_ref and base_has:
            raw = self.git.show_bytes(base_ref, "project/DECISION_LOG.md")
            if raw is None:
                return set()
            log = decision_log_accepted(self.root, raw.decode("utf-8", errors="replace"))
        else:
            log = decision_log_accepted(self.root)
        if log is not None:
            acc &= log
        return acc

    def _apply_baseline(self, cat: catalog.Catalog, findings: list, base_ref: str | None = None) -> list:
        path = self.root / "spec" / "baseline.toml"
        known: dict[tuple[str, str], dict] = {}
        accepted = getattr(self, "accepted", set())
        base_keys = None
        if base_ref:
            raw = self.git.show_bytes(base_ref, "spec/baseline.toml")
            if raw is None and self.git.show_bytes(base_ref, "spec/requirements.toml") is not None:
                # The catalogue exists at the base but the baseline does not: treat it as empty, so a
                # deleted-then-re-added baseline cannot bypass the ratchet (M0-09T finding 1).
                base_keys = set()
            if raw is not None:
                try:
                    base_keys = {(k.get("code"), k.get("ref"))
                                 for k in catalog.load_toml_bytes(raw, f"{base_ref}:spec/baseline.toml").get("known", [])}
                except catalog.CatalogError:
                    base_keys = set()
        if path.is_file():
            try:
                data = catalog.load_toml_bytes(path.read_bytes(), "spec/baseline.toml")
            except catalog.CatalogError as exc:
                self.finding("spec", "V-CAT-001", str(exc))
                data = {}
            for k in data.get("known", []):
                code, ref = k.get("code"), k.get("ref")
                if code not in BASELINEABLE:
                    self.finding("spec", "V-GATE-002", f"baseline entry {code} {ref}: code may not be baselined "
                                                       f"(allowed: {', '.join(sorted(BASELINEABLE))})", str(ref))
                    continue
                if not k.get("reason") or not k.get("decision_ref"):
                    self.finding("spec", "V-GATE-002", f"baseline entry {code} {ref} lacks reason or decision_ref",
                                 str(ref))
                    continue
                if str(k.get("decision_ref")) not in accepted:
                    self.finding("spec", "V-GATE-007", f"baseline entry {code} {ref}: decision_ref "
                                 f"{k.get('decision_ref')!r} is not ACCEPTED in spec/decisions.toml at the base "
                                 "and in project/DECISION_LOG.md", str(ref))
                if base_keys is not None and (code, ref) not in base_keys:
                    # Ratchet (M0-09R G-2): the baseline may only shrink relative to the base.
                    self.finding("spec", "V-GATE-006", f"baseline entry {code} {ref} is new versus {base_ref}; "
                                 "the baseline may only shrink", str(ref))
                # Still recorded so stale entries (V-GATE-003) are reported too; V-GATE-006/007 already block.
                known[(code, ref)] = k
        used = set()
        failing = []
        for f in findings:
            key = (f.code, f.ref)
            if key in known:
                used.add(key)
                self.finding("spec", f.code, f.message + " [known gap: " + known[key]["decision_ref"] + "]", f.ref,
                             status="KNOWN_GAP")
            else:
                self.finding("spec", f.code, f.message, f.ref)
                failing.append(f)
        for key in known:
            if key not in used:
                self.finding("spec", "V-GATE-003", f"stale baseline entry {key[0]} {key[1]}: no longer found; remove it",
                             key[1])
        if base_ref and base_keys is None and known:
            self.result("baseline-ratchet", "spec", "PASS",
                        evidence=[f"spec/baseline.toml is new versus {base_ref}: protected path, human review required"])
        if any(x["code"] in ("V-GATE-002", "V-GATE-003", "V-GATE-006", "V-GATE-007", "V-CAT-001")
               and x["stage"] == "spec"
               and x["status"] == "FAIL" for x in self.findings):
            failing.append(validate.Finding("V-GATE-002", "baseline invalid"))
        self.counts["known_gaps"] = len(used)
        return failing

    # stage: static -----------------------------------------------------------
    SEC_CODES = {"secret-filename": "S-SEC-003", "file-too-large": "S-SEC-004"}

    def xcode_check(self, staged_only: bool) -> bool:
        """GATE-OD-001: dangerous Xcode settings (S-XC-*). Blocks in every mode. Returns True when it failed."""
        head = self.git.head()
        is_push = self.mode == "push"
        head_ref = (self.args.head or "HEAD") if is_push else None
        if is_push:
            paths = self.git.paths("ls-tree", "-r", "--name-only", head_ref)
        elif staged_only:
            paths = self.git.paths("ls-files", "--cached")
        else:
            paths = self.git.paths("ls-files", "-co", "--exclude-standard")
        all_paths = sorted(set(paths))
        # Git submodules (gitlinks) are not scanned, so they are not allowed (S-XC-000).
        if is_push:
            tree = self.git.run("ls-tree", "-r", "-z", head_ref).stdout
        else:
            tree = self.git.run("ls-files", "-s", "-z").stdout
        gitlinks = sorted({e.split(b"\t", 1)[1].decode("utf-8", errors="surrogateescape")
                           for e in tree.split(b"\0") if e.startswith(b"160000 ") and b"\t" in e})
        paths = sorted({p for p in all_paths if xcode_checks.is_xcode_file(p)})
        files: dict = {}
        deleted_wt: set = set()
        for p in paths:
            if is_push:
                files[p] = self.git.show_bytes(head_ref, p)
            elif staged_only:
                files[p] = self.git.show_bytes(":0", p)
            else:
                fp = self.repo / p
                if not fp.is_file() and not fp.is_symlink():
                    deleted_wt.add(p)  # tracked but deleted in the working tree
                    continue
                try:
                    files[p] = fp.read_bytes()
                except OSError:
                    files[p] = None
        base_ref = (self.args.base or "HEAD") if head else None
        base_files: dict = {}
        base_cat = None
        base_ok = bool(base_ref) and self.git.run("rev-parse", "--verify", "-q", f"{base_ref}^{{commit}}",
                                                    check=False).returncode == 0
        if base_ref and not base_ok:
            # Not reachable through the CLI today: V-GATE-000 (exit 16) stops an unresolvable base earlier.
            # Kept as defence in depth for other callers; exit behaviour is unchanged.
            # An unresolvable base (for example an all-zero SHA) would make every approval look new and
            # lose single use (Vignesh 14): fail closed.
            raise EnvMissing(f"Xcode check: base {base_ref!r} cannot be resolved; fetch full history "
                             "(CI: fetch-depth: 0) or pass a valid --base")
        if base_ok:
            base_files = {p: self.git.show_bytes(base_ref, p) for p in files}
            base_cat = catalog.load_catalog_at_ref(self.repo, base_ref, self.git)
        # Files at the base that are gone at head (deleted or moved): deleting a lock file, test plan or
        # entitlements file is a change (Vignesh 6).
        deleted = set()
        if base_ok:
            base_paths = set(self.git.paths("ls-tree", "-r", "--name-only", base_ref))
            path_set = set(all_paths)
            deleted = {p for p in base_paths if xcode_checks.is_xcode_file(p) and p not in path_set}
            deleted |= {p for p in deleted_wt}
        found = xcode_checks.scan(files, base_files, all_paths, gitlinks, deleted)
        cat = None
        if found:
            try:
                cat = (catalog.load_catalog_at_ref(self.repo, head_ref, self.git) if is_push
                       else catalog.load_catalog(self.root))
            except (catalog.MissingInput, catalog.CatalogError):
                cat = None
        failed, approved = [], []
        accepted = getattr(self, "accepted", None)
        if accepted is None and found:
            accepted = self._accepted_decisions(cat, base_cat, base_ref if base_ok else None) if cat is not None else set()
        for f in found:
            aid = None if f.code == "S-XC-000" else validate.xcode_approved(cat, base_cat, f.code, f.file, f.shas, accepted=accepted, state=f.state)
            if aid:
                approved.append(f"{f.code} {_printable(f.file)}: approved by owner approval {aid}")
            else:
                failed.append(f)
                self.finding("static", f.code, _printable(f.message), _printable(f.file))
                if f.code != "S-XC-000" and f.shas:
                    # Print the exact approval line unredacted (a hash is not a secret, and a secret filter
                    # must not hide what the owner has to copy).
                    safe = "".join(ch if ch.isprintable() else "?" for ch in f.file)
                    print(f"  approval line: type=xcode_setting code={f.code} file={safe} sha256={f.shas[0]}"
                          f"{' (state approval: stays valid while the setting is unchanged)' if f.state else ''}",
                          file=sys.stderr)
                    try:
                        quoted = _toml_quote(f.file)
                    except ValueError as exc:
                        print(f"  no approval snippet: the file name holds a character that cannot be written as "
                              f"TOML ({exc}); rename the file", file=sys.stderr)
                        continue
                    print("  paste into spec/approvals.toml (add id, approved_by and decision_log_ref):",
                          file=sys.stderr)
                    print("    [[approval]]\n"
                          '    type = "xcode_setting"\n'
                          f'    code = "{f.code}"\n'
                          f"    file = {quoted}\n"
                          f'    sha256 = "{f.shas[0]}"',
                          file=sys.stderr)
        self.result("S-XC", "static", "FAIL" if failed else "PASS",
                    evidence=[f"checked {len(files)} Xcode file(s) against {base_ref or 'no base'}"] + approved)
        return bool(failed)

    def stage_static(self, staged_only: bool) -> None:
        bad = False
        head = self.git.head()
        if self.args.base and head:
            shallow = self.git.out("rev-parse", "--is-shallow-repository").strip()
            if shallow == "true":
                # base..head would silently drop commits (M0-09F round 1): fail closed.
                raise EnvMissing("shallow clone: history scan needs full history (CI: fetch-depth: 0)")
        if self.mode == "push":
            # Pre-push: only the commits being pushed matter, not untracked working files.
            history = static_checks.history_secret_scan(self.git, self.args.base, self.args.head or "HEAD")
            for c, p, n in history:
                self.finding("static", self.SEC_CODES.get(n, "S-SEC-002"),
                             f"possible secret ({n}) in {p} at commit {c[:12]}", p)
            self.security_scan = {"status": "FAIL" if history else "PASS", "scanner": "stdlib-regex",
                                  "scope": f"history {self.args.base}..{self.args.head or 'HEAD'}",
                                  "hits": [{"path": p, "pattern": n, "commit": c} for c, p, n in history]}
            self.result("S-SEC", "static", "FAIL" if history else "PASS")
            xc_bad = self.xcode_check(False)
            if history or xc_bad:
                self.fail_stage(EXIT["static"])
            return
        hits = static_checks.secret_scan(self.repo, self.git, staged_only)
        history: list[tuple[str, str, str]] = []
        # M0-06d B2 / M0-09R G-11: with a base, scan every commit in base..HEAD, not only the final tree.
        if self.args.base and head:
            history = static_checks.history_secret_scan(self.git, self.args.base, self.args.head or "HEAD")
        self.security_scan = {"status": "FAIL" if hits or history else "PASS", "scanner": "stdlib-regex",
                              "scope": ("staged" if staged_only else "tracked+untracked")
                              + (f" + history {self.args.base}..{self.args.head or 'HEAD'}"
                                 if self.args.base and head else ""),
                              "hits": [{"path": p, "pattern": n} for p, n in hits]
                              + [{"path": p, "pattern": n, "commit": c} for c, p, n in history]}
        for p, n in hits:
            self.finding("static", self.SEC_CODES.get(n, "S-SEC-001"), f"possible secret ({n}) in {p}", p)
        for c, p, n in history:
            code = self.SEC_CODES.get(n, "S-SEC-002")
            self.finding("static", code, f"possible secret ({n}) in {p} at commit {c[:12]}", p)
        bad |= bool(hits or history)
        self.result("S-SEC", "static", "FAIL" if hits or history else "PASS")
        if staged_only:
            # Lint the staged workflow content, not the working tree (M0-06d B5).
            wf = static_checks.workflow_lint(self.repo, read=lambda path: self.git.show_bytes(":0", path),
                                             paths=static_checks.workflow_paths(self.git, staged=True))
        else:
            wf = static_checks.workflow_lint(self.repo)
        for code, ref, msg in wf:
            self.finding("static", code, msg, ref)
        self.result("S-WF", "static", "FAIL" if wf else "PASS")
        bad |= bool(wf)
        bad |= self.xcode_check(staged_only)
        outs = static_checks.tracked_build_outputs(self.git)
        for p in outs:
            self.finding("static", "S-OUT-001", f"build output is tracked: {p}", p)
        self.result("S-OUT", "static", "FAIL" if outs else "PASS")
        bad |= bool(outs)
        syn = static_checks.syntax_check(self.root, self.git)
        for p, msg in syn:
            self.finding("static", "S-SYN-001", f"{p}: {msg}", p)
        self.result("S-SYN", "static", "FAIL" if syn else "PASS")
        bad |= bool(syn)
        base_ref = self.args.base or "HEAD"
        if head:
            changed = static_checks.changed_paths(self.git, base_ref)
            prot = static_checks.protected_changes(changed)
            self.counts["protected_paths_changed"] = prot
            uncovered = static_checks.codeowners_coverage(self.root)
            evidence = [f"protected path changed: {p}" for p in prot]
            if uncovered:
                msg = (f"CODEOWNERS problem(s) ({len(uncovered)}): missing coverage, catch-all rule or non-human owner: "
                       f"{', '.join(uncovered[:6])}")
                if self.mode == "pr":
                    # M0-09R G-8: until CODEOWNERS covers every protected glob, pr mode blocks.
                    self.finding("static", "S-PP-002", msg)
                    self.result("S-PP", "static", "FAIL", evidence=evidence)
                    bad = True
                else:
                    self.finding("static", "S-PP-002", msg, status="WARN")
                    self.result("S-PP", "static", "PASS", evidence=evidence + [msg + " (blocks in pr mode)"])
            else:
                self.result("S-PP", "static", "PASS", evidence=evidence)
        if self.mode == "commit" and os.environ.get("GITHUB_ACTIONS") != "true":
            # Local commits must go through the hook. (An env variable can be spoofed locally;
            # CI is the authority, so this check is a convenience, not a control.)
            hooks = self.git.run("config", "--get", "core.hooksPath", check=False).stdout.decode().strip()
            if hooks != ".githooks":
                self.finding("static", "S-HOOK-001",
                             f"pre-commit hook not installed (core.hooksPath={hooks or 'unset'}); run ./scripts/install-hooks")
                self.result("S-HOOK", "static", "FAIL")
                bad = True
            else:
                self.result("S-HOOK", "static", "PASS")
        if self.env["profile"] == "linux-portable":
            for d in ("xcodebuild-build", "macos-static-analysis"):
                if self.docs_only:  # CI-DOCS-SKIP-001: verified docs-only PR, no macOS build to defer to
                    self.result(d, "static", "NOT_NEEDED", evidence=[f"{docs_only.RULE}: docs-only PR"])
                    continue
                self.result(d, "static", "DEFERRED_TO_CI")
                self.deferred.append(d)
        if bad:
            self.fail_stage(EXIT["static"])

    # stage: unit -------------------------------------------------------------
    def _tests_for(self, ids: set[str] | None = None, profile: str | None = None) -> list[dict] | None:
        try:
            cat = catalog.load_catalog(self.root)
        except catalog.MissingInput as exc:
            raise EnvMissing(str(exc)) from exc
        except catalog.CatalogError as exc:
            # A corrupt catalogue fails the stage; it never means "no tests" (M0-09R G-5).
            self.finding("unit", "V-CAT-001", str(exc))
            self.fail_stage(EXIT["spec"])
            return None
        self._cat = cat
        out = []
        for t in cat.tests:
            covers = {catalog.normalize_id(c) for c in t.get("covers") or []}
            if ids is not None and not covers & ids:
                continue
            if profile and profile not in (t.get("profiles") or ["unit"]):
                continue
            out.append(t)
        self._quarantined_ids = {q.get("test_id") for q in cat.entries("quarantine.toml", "quarantine")}
        return out

    def _python_env(self, nested_token: bool = False) -> dict:
        env = scrubbed_env({"IYAL_GATE": str(self.root / "scripts" / "quality-gate")})
        if not nested_token:
            return env  # only the gate's own self-tests receive the nested-run token (round 2 R2-7)
        if not getattr(self, "_nonce", None):
            import secrets
            d = Path(tempfile.mkdtemp(prefix="iyal-gate-nonce-"))
            os.chmod(d, 0o700)
            tok = secrets.token_hex(24)
            f = d / "token"
            f.write_text(tok, encoding="utf-8")
            os.chmod(f, 0o600)
            self._nonce = (d, f"{f}:{tok}")
        env[NESTED_ENV] = self._nonce[1]
        return env

    def cleanup(self) -> None:
        if getattr(self, "_nonce", None):
            shutil.rmtree(self._nonce[0], ignore_errors=True)
            self._nonce = None

    def _run_python(self, target: Path, timeout: int,
                    nested_token: bool = False) -> tuple[str, str, list[tuple[str, str]]]:
        """Returns (status, log, outcomes). status: PASS FAIL SKIPPED NOT_RUN KNOWN_ISSUE TIMEOUT."""
        rc, out, err = run_bounded([sys.executable, "-B", "-c", PY_RUNNER, str(target)], self.root,
                                   self._python_env(nested_token), timeout)
        text = out + err
        if rc is None:
            return "TIMEOUT", _tail(text, 2000), []
        outcomes = None
        for line in out.splitlines():
            if line.startswith("IYAL-GATE-RESULTS "):
                outcomes = [tuple(x) for x in json.loads(line[len("IYAL-GATE-RESULTS "):])]
        if outcomes is None:
            return "FAIL", _tail(text, 2000), []  # runner crashed (e.g. import error): never a pass
        status = classify_outcomes(outcomes)
        if status == "PASS" and rc != 0:
            status = "FAIL"
        return status, _tail(text, 2000), outcomes

    def _run_swift_package(self, pkg: Path, timeout: int) -> tuple[str, str, list[tuple[str, str]]]:
        if not shutil.which("swift"):
            raise EnvMissing("swift toolchain not installed (required for portable Swift tests)")
        cache = Path(os.environ.get("XDG_CACHE_HOME") or Path.home() / ".cache") / "iyal-dev" / "swiftpm" / \
            hashlib.sha256(str(pkg).encode()).hexdigest()[:16]
        xunit = cache / "xunit.xml"
        events = cache / "events.jsonl"
        cache.mkdir(parents=True, exist_ok=True)
        for old in list(cache.glob("xunit*.xml")) + [events]:
            if old.exists():
                old.unlink()
        rc, out, err = run_bounded(["swift", "test", "--scratch-path", str(cache / "build"), "--xunit-output",
                                    str(xunit), "--experimental-event-stream-output", str(events),
                                    "--experimental-event-stream-version", "0"], pkg, scrubbed_env(), timeout)
        text = out + err
        if rc is None:
            return "TIMEOUT", _tail(text, 2000), []
        if not events.is_file():
            # Known issues are only visible in the event stream (xunit writes them as passes): fail closed.
            raise EnvMissing("swift test did not write the event stream (--experimental-event-stream-output); "
                             "known issues cannot be detected")
        outcomes: list[tuple[str, str]] = []
        import xml.etree.ElementTree as ET
        for xf in sorted(cache.glob("xunit*.xml")):
            try:
                root = ET.parse(xf).getroot()
            except ET.ParseError:
                return "FAIL", _tail(text, 2000), []
            for tc in root.iter("testcase"):
                name = f"{tc.get('classname', '')}.{tc.get('name', '')}"
                if tc.find("failure") is not None or tc.find("error") is not None:
                    outcomes.append((name, "fail"))
                elif tc.find("skipped") is not None:
                    outcomes.append((name, "skip"))
                else:
                    outcomes.append((name, "pass"))
        # Swift Testing known issues: from the event stream ("isKnown": true), never PASS (M0-09R G-6).
        for line in events.read_text(encoding="utf-8", errors="replace").splitlines():
            try:
                ev = json.loads(line)
            except json.JSONDecodeError:
                continue
            issue = ((ev.get("payload") or {}).get("issue") or {}) if isinstance(ev, dict) else {}
            if ev.get("kind") == "event" and issue.get("isKnown") is True:
                outcomes.append(((ev.get("payload") or {}).get("testID", "<package>"), "known_issue"))
        status = classify_outcomes(outcomes)
        if status == "PASS" and rc != 0:
            status = "FAIL"
        return status, _tail(text, 2000), outcomes

    def _will_run_python(self, t: dict) -> bool:
        """True when run_tests below would call _run_python for this entry (same checks, same order)."""
        if t.get("test_id", "?") in getattr(self, "_quarantined_ids", set()):
            return False
        if t.get("environment", "linux-portable") != "linux-portable" and self.env["profile"] == "linux-portable":
            return False
        return t.get("framework", "") in ("python", "gate-selftest") and bool(t.get("cases"))

    def _prefetch_python(self, tests: list[dict], stage: str) -> dict[int, tuple[float, tuple[str, str, list]]]:
        """SHIP-03: start the Python test files in parallel. Each file already runs in its own process with its own
        timeout and its own sandboxes, so only the wall-clock time changes. run_tests reads every result in
        catalogue order and judges it exactly as before."""
        todo = [i for i, t in enumerate(tests) if self._will_run_python(t)]
        if not todo:
            return {}
        if any(tests[i].get("framework") == "gate-selftest" for i in todo):
            self._python_env(nested_token=True)  # create the per-run token once, before any thread starts

        def one(i: int) -> tuple[float, tuple[str, str, list]]:
            t = tests[i]
            t0 = time.monotonic()
            res = self._run_python(self.root / t["path"], int(t.get("timeout_s") or DEFAULT_TEST_TIMEOUT_S),
                                   nested_token=(t.get("framework") == "gate-selftest"))
            return round(time.monotonic() - t0, 3), res

        workers = max(1, min(gate_jobs(), len(todo)))
        print(f"gate-test-workers: {workers}", file=sys.stderr)
        from concurrent.futures import ThreadPoolExecutor
        with self.timed(f"{stage}:python-parallel"), ThreadPoolExecutor(max_workers=workers) as pool:
            futures = {i: pool.submit(one, i) for i in todo}
            return {i: f.result() for i, f in futures.items()}

    def run_tests(self, tests: list[dict], stage: str, fail_code: int) -> None:
        bad = skip_bad = False
        swift_done: dict[Path, tuple[str, str]] = {}
        ready = self._prefetch_python(tests, stage)
        for idx, t in enumerate(tests):
            tid, env_req = t.get("test_id", "?"), t.get("environment", "linux-portable")
            required = t.get("required", True)
            if tid in getattr(self, "_quarantined_ids", set()):
                self.result(tid, stage, "QUARANTINED", [tid])
                continue
            if self.docs_only and env_req == "macos-hosted" and t.get("framework") in ("swift-testing", "xctest"):
                # CI-DOCS-SKIP-001: the gate verified the diff is docs-only; the macOS build/test job did not run.
                self.result(tid, stage, "NOT_NEEDED", [tid], [f"{docs_only.RULE}: docs-only PR, no macOS build"])
                continue
            if env_req != "linux-portable" and self.env["profile"] == "linux-portable":
                self.result(tid, stage, "DEFERRED_TO_CI", [tid])
                self.deferred.append(tid)
                continue
            fw = t.get("framework", "")
            timeout = int(t.get("timeout_s") or DEFAULT_TEST_TIMEOUT_S)
            cases = [str(c) for c in t.get("cases") or []]
            if fw in ("python", "gate-selftest"):
                if not cases:
                    # Every entry lists its cases, so a deleted or renamed test cannot hide (round 2 R2-2).
                    self.finding(stage, "V-TST-009", f"{tid}: a test entry must list `cases` so its own "
                                                     "tests can be found in the results", tid)
                    self.result(tid, stage, "BLOCKED", [tid])
                    bad = True
                    continue
                if idx in ready:
                    secs, (status, log, outcomes) = ready[idx]
                    self.stage_timings.append({"stage": f"{stage}:{tid}", "elapsed_s": secs})
                    print(f"gate-stage-time {stage}:{tid}: {secs} s", file=sys.stderr)
                else:
                    with self.timed(f"{stage}:{tid}"):
                        status, log, outcomes = self._run_python(self.root / t["path"], timeout,
                                                                 nested_token=(fw == "gate-selftest"))
                if fw == "gate-selftest":
                    self.selftest_done = True
            elif fw in ("swift-testing", "xctest") and env_req == "linux-portable":
                root = self.root.resolve()
                pkg = (self.root / t["path"]).resolve()
                while pkg != root and not (pkg / "Package.swift").is_file():
                    pkg = pkg.parent
                if not (pkg / "Package.swift").is_file():
                    self.finding(stage, "V-TST-003", f"{tid}: no Swift package found for {t['path']}", tid)
                    bad = True
                    continue
                if not cases:
                    # One package result must not stand in for every test_id (M0-09R G-6).
                    self.finding(stage, "V-TST-009", f"{tid}: a Swift test entry must list `cases` so its own "
                                                     "tests can be found in the results", tid)
                    self.result(tid, stage, "BLOCKED", [tid])
                    bad = True
                    continue
                if pkg not in swift_done:
                    swift_done[pkg] = self._run_swift_package(pkg, timeout)
                status, log, outcomes = swift_done[pkg]
            elif fw in ("swift-testing", "xctest") and env_req == "macos-hosted" and \
                    self.env["profile"] != "linux-portable" and getattr(self.args, "xcresult", None):
                if not cases:
                    self.finding(stage, "V-TST-009", f"{tid}: a Swift test entry must list `cases` so its own "
                                                     "tests can be found in the results", tid)
                    self.result(tid, stage, "BLOCKED", [tid])
                    bad = True
                    continue
                outcomes = self._xcresult_outcomes()
                mine = [(n, k) for n, k in outcomes if any(xcresult.matches(c, n) for c in cases)] if cases else []
                status, log, outcomes = classify_outcomes(mine), f"{len(mine)} matching xcresult test case(s)", mine
                if cases and not mine:
                    # None of the catalogued cases is in the xcresult: a missing case, not a skipped test.
                    status = "FAIL"
            else:
                self.result(tid, stage, "NOT_RUN", [tid], [f"no runner for framework {fw!r} in {self.env['profile']}"])
                if required:
                    self.finding(stage, "V-SKP-001", f"required test {tid} could not run (framework {fw!r})", tid)
                    skip_bad = True
                continue
            if status == "TIMEOUT":
                self.finding(stage, "V-TST-008", f"test {tid} exceeded its timeout of {timeout} s", tid)
                self.result(tid, stage, "FAIL", [tid], [log[-400:]])
                bad = True
                continue
            if cases and status not in ("NOT_RUN",):
                seen = [n for n, _ in outcomes]
                missing = [c for c in cases if not any(c == n or n.endswith("." + c) for n in seen)]
                if missing:
                    self.finding(stage, "V-TST-009", f"test {tid}: catalogued case(s) not in the results: "
                                                     f"{', '.join(missing[:5])}", tid)
                    self.result(tid, stage, "FAIL", [tid], failure_evidence(log, outcomes))
                    bad = True
                    continue
            if status == "KNOWN_ISSUE":
                # Known issue / expected failure: SKIPPED unless a KNOWN_GAP or quarantine entry exists.
                self.result(tid, stage, "SKIPPED", [tid], failure_evidence(log, outcomes))
                self.skipped.append(tid)
                self.finding(stage, "V-SKP-003", f"test {tid} has a known issue or expected failure and no "
                                                 "quarantine entry", tid)
                skip_bad = True
                continue
            self.result(tid, stage, status, [tid], failure_evidence(log, outcomes) if status != "PASS" else [])
            if status == "FAIL":
                self.finding(stage, "T-FAIL", f"test {tid} failed", tid)
                bad = True
            elif status in ("SKIPPED", "NOT_RUN") and required:
                self.skipped.append(tid)
                self.finding(stage, "V-SKP-002" if status == "SKIPPED" else "V-SKP-001",
                             f"required test {tid} was {status.lower()}", tid)
                skip_bad = True
        if bad:
            self.fail_stage(fail_code)
        elif skip_bad:
            self.fail_stage(EXIT["skip"])

    def _unmapped_test_files(self, cat: catalog.Catalog) -> list[str]:
        """Test source files under the test roots that spec/tests.toml does not map (M0-09R G-5)."""
        mapped = [str(t.get("path", "")).rstrip("/") for t in cat.tests if t.get("path")]
        out = []
        for rel in self.git.paths("ls-files", "--", "Tests", "Packages", "Apps"):
            if "/Fixtures/" in f"/{rel}" or "/Fixture/" in f"/{rel}":
                continue
            name = rel.rsplit("/", 1)[-1]
            is_test = (name.startswith("test_") and name.endswith(".py")) or \
                (name.endswith(".swift") and (name.endswith("Tests.swift") or name.endswith("Test.swift")))
            if is_test and not any(rel == m or rel.startswith(m + "/") for m in mapped):
                out.append(rel)
        return out

    def stage_unit(self) -> None:
        tests = self._tests_for(profile=None)
        if tests is None:
            self.result("unit", "unit", "FAIL", evidence=["spec/tests.toml could not be read"])
            return
        tests = [t for t in tests if t.get("kind", "unit") in ("unit", "component", "selftest")]
        self.counts["unit_tests_selected"] = len(tests)
        unmapped = self._unmapped_test_files(self._cat)
        for rel in unmapped:
            self.finding("unit", "V-TST-007", f"test file {rel} is not mapped in spec/tests.toml", rel)
        if unmapped:
            self.fail_stage(EXIT["unit"])
        if not tests:
            boot = self._cat.table("tests.toml").get("bootstrap") or {}
            raw = self.git.show_bytes(self.args.base or "HEAD", "spec/tests.toml") if self.git.head() else None
            try:
                base_boot = (catalog.load_toml_bytes(raw, "base spec/tests.toml").get("bootstrap") or {}) if raw else {}
            except catalog.CatalogError:
                base_boot = {}
            # The exemption may only be removed, never added (M0-09F round 1, G-5).
            if not hasattr(self, "accepted"):
                ref = self.args.base or ("HEAD" if self.git.head() else None)
                base_cat = catalog.load_catalog_at_ref(self.repo, ref, self.git) if ref else None
                self.accepted = self._accepted_decisions(self._cat, base_cat, ref)
            if boot.get("zero_tests_allowed") is True and base_boot.get("zero_tests_allowed") is True and \
                    str(boot.get("decision_ref")) in self.accepted:
                self.result("unit", "unit", "WAIVED",
                            evidence=[f"zero tests allowed by accepted decision {boot.get('decision_ref')}"])
            else:
                # Zero selected tests is not a pass (M0-09R G-5).
                self.result("unit", "unit", "NOT_RUN", evidence=["no unit tests are mapped in spec/tests.toml"])
                self.finding("unit", "V-TST-006", "no unit tests are mapped in spec/tests.toml; the stage did not run")
                self.fail_stage(EXIT["skip"])
            return
        self.run_tests(tests, "unit", EXIT["unit"])

    def stage_acceptance(self, ids: set[str]) -> None:
        try:
            cat = catalog.load_catalog(self.root)
        except catalog.CatalogError as exc:
            self.finding("acceptance", "V-CAT-001", str(exc))
            self.result("acceptance", "acceptance", "FAIL")
            self.fail_stage(EXIT["spec"])
            return
        known = {c.get("id") for c in cat.criteria}
        unknown = sorted(ids - known)
        for u in unknown:
            self.finding("acceptance", "V-ACC-001", f"unknown criterion ID {u}", u)
        tests = self._tests_for(ids=ids)
        if tests is None:
            return
        mapped = {catalog.normalize_id(c) for t in tests for c in t.get("covers") or []}
        for i in sorted(ids & known):
            if i not in mapped:
                self.finding("acceptance", "V-TST-001", f"{i} has no mapped test", i)
                self.result(i, "acceptance", "BLOCKED")
        self.run_tests(tests, "acceptance", EXIT["acceptance"])
        if unknown or any(r["status"] != "PASS" for r in self.results if r["kind"] == "acceptance"):
            self.fail_stage(EXIT["acceptance"])

    def stage_selftest(self) -> None:
        if self.selftest_done:
            return
        if self.mode in ("commit", "pr") and nested_token_valid():
            # A gate started by the gate's own self-tests (fixture repos) does not recurse. Recorded
            # as WAIVED with evidence, never as PASS.
            self.result("selftest", "selftest", "WAIVED",
                        evidence=["nested gate run inside the gate self-tests (valid per-run token)"])
            return
        tdir = self.root / "Tests" / "Gate"
        if not tdir.is_dir():
            raise EnvMissing("Tests/Gate is missing; gate self-tests cannot run")
        status, log, outcomes = self._run_python(tdir, DEFAULT_TEST_TIMEOUT_S * 3, nested_token=True)
        self.selftest_done = True
        self.counts["selftest_tests"] = len(outcomes)
        mapped = {"TIMEOUT": "FAIL", "KNOWN_ISSUE": "SKIPPED"}
        rstatus = mapped.get(status, status)
        self.result("selftest", "selftest", rstatus, evidence=failing_names_evidence(outcomes) + [log[-1500:]])
        if status == "TIMEOUT":
            self.finding("selftest", "V-TST-008", "gate self-tests exceeded their timeout")
        elif status == "KNOWN_ISSUE":
            self.finding("selftest", "V-SKP-003", "gate self-tests contain an expected failure")
        elif status == "NOT_RUN":
            self.finding("selftest", "V-TST-006", "gate self-tests ran zero tests")
        elif status != "PASS":
            self.finding("selftest", "T-FAIL" if rstatus == "FAIL" else "V-SKP-002", "gate self-tests did not pass")
        if rstatus != "PASS":
            self.fail_stage(EXIT["unit"] if rstatus == "FAIL" else EXIT["skip"])

    def _xcresult_outcomes(self) -> list[tuple[str, str]]:
        """Structured results of the macOS build/test job. Missing, unreadable or stale input fails closed."""
        if getattr(self, "_xc", None) is not None:
            return self._xc
        path = getattr(self.args, "xcresult", None)
        try:
            if not path:
                raise xcresult.XcresultError("no --xcresult input: the macOS profile needs the build/test job's results")
            outcomes, stamp_dir = xcresult.load(Path(path), self.env["os"] == "Darwin")
            stamp = (stamp_dir / xcresult.COMMIT_NAME) if stamp_dir else None
            head = self.git.head()
            if stamp is not None and stamp.is_file():
                if stamp.read_text(encoding="utf-8").strip() != head:
                    raise xcresult.XcresultError(f"xcresult is for commit {stamp.read_text().strip()[:12]}, "
                                                 f"not {str(head)[:12]}")
            elif self.env["ci"]:
                raise xcresult.XcresultError(f"{xcresult.COMMIT_NAME} is missing: cannot tie the results to this commit")
        except xcresult.XcresultError as exc:
            self.finding("xcode", "V-GATE-009", f"xcresult input unusable: {exc}")
            self.result("xcodebuild-test", "unit", "BLOCKED", evidence=[str(exc)])
            raise EnvMissing(f"xcresult input unusable: {exc}") from exc
        self._xc = outcomes
        return outcomes

    def stage_xcode(self) -> None:
        if self.docs_only:  # CI-DOCS-SKIP-001: verified by verify_docs_only(); on any profile
            for d in ("xcodebuild-test", "xcuitest"):
                self.result(d, "unit", "NOT_NEEDED",
                            evidence=[f"{docs_only.RULE}: docs-only PR verified by the gate; macOS build/test not run"])
            return
        if self.env["profile"] == "linux-portable":
            for d in ("xcodebuild-test", "xcuitest"):
                self.result(d, "unit", "DEFERRED_TO_CI")
                self.deferred.append(d)
            return
        outcomes = self._xcresult_outcomes()
        kinds = [k for _, k in outcomes]
        counts = {k: kinds.count(k) for k in sorted(set(kinds))}
        self.counts["xcresult_tests"] = len(outcomes)
        status = classify_outcomes(outcomes)
        if status == "NOT_RUN":
            self.finding("xcode", "V-TST-006", "the xcresult holds zero test cases")
            self.result("xcodebuild-test", "unit", "NOT_RUN", evidence=["zero test cases"])
            self.fail_stage(EXIT["skip"])
        elif status == "FAIL":
            self.finding("xcode", "T-FAIL", f"xcresult has failing test cases: {counts}")
            self.result("xcodebuild-test", "unit", "FAIL", evidence=[str(counts)])
            self.fail_stage(EXIT["unit"])
        elif status in ("KNOWN_ISSUE", "SKIPPED"):
            self.finding("xcode", "V-SKP-003" if status == "KNOWN_ISSUE" else "V-SKP-002",
                         f"xcresult has skipped or known-issue test cases: {counts}")
            self.result("xcodebuild-test", "unit", "SKIPPED", evidence=[str(counts)])
            self.fail_stage(EXIT["skip"])
        else:
            self.result("xcodebuild-test", "unit", "PASS", evidence=[str(counts)])


# --------------------------------------------------------------------------- report
def write_report(run: Run, started: float, status_before: str, status_after: str, rdir: Path, rid: str,
                 decision: str, exit_code: int) -> int:
    schema_path = run.root / "spec" / "schema" / "quality-report.schema.json"
    report = {
        "schema_version": SCHEMA_VERSION,
        "mode": run.mode,
        "decision": decision,
        "complete": decision == "ALLOW",
        "exit_code": exit_code,
        "commit_sha": run.git.head(),
        "worktree_fingerprint": rid if "-wt" in rid else None,
        "base_ref": run.args.base or "HEAD",
        "environment": run.env,
        "started_at": dt.datetime.fromtimestamp(started, dt.timezone.utc).isoformat(),
        "duration_s": round(time.time() - started, 3),
        "stage_timings": run.stage_timings,
        "results": run.results,
        "findings": run.findings,
        "counts": {**run.counts,
                   "results": {s: sum(1 for r in run.results if r["status"] == s) for s in STATUSES},
                   "findings_blocking": sum(1 for f in run.findings if f["status"] == "FAIL"),
                   "findings_known_gap": sum(1 for f in run.findings if f["status"] == "KNOWN_GAP")},
        "skipped": run.skipped,
        "quarantined": run.quarantined,
        "deferred": run.deferred,
        "coverage": run.coverage,
        "spec_change_check": run.spec_change_check,
        "git_status_before": status_before.split("\n") if status_before else [],
        "git_status_after": status_after.split("\n") if status_after else [],
        "security_scan": run.security_scan,
        "human_review": {"status": "NOT_EVALUATED",
                         "note": "CODEOWNERS + ruleset enforce human review on protected paths (REVIEW-001)",
                         "protected_paths_changed": run.counts.get("protected_paths_changed", [])},
        "artifacts": [],
    }
    rdir.mkdir(parents=True, exist_ok=True)
    md = render_markdown(report)
    (rdir / "quality-report.md").write_text(md, encoding="utf-8")
    report["artifacts"].append({"path": str(rdir / "quality-report.md"),
                                "sha256": hashlib.sha256(md.encode()).hexdigest()})
    if not schema_path.is_file():
        (rdir / "quality-report.json").write_text(json.dumps(report, indent=2), encoding="utf-8")
        print("V-GATE-000: spec/schema/quality-report.schema.json is missing", file=sys.stderr)
        return EXIT["env"]
    schema = json.loads(schema_path.read_text(encoding="utf-8"))
    errs = schema_errors(report, schema)
    if errs:
        report["decision"], report["exit_code"] = "BLOCK", EXIT["report"]
        report["findings"].append({"code": "V-RPT-001", "message": "; ".join(errs[:5]), "ref": "", "stage": "report",
                                   "status": "FAIL"})
        print("V-RPT-001: report fails its schema: " + "; ".join(errs[:5]), file=sys.stderr)
    (rdir / "quality-report.json").write_text(json.dumps(report, indent=2, ensure_ascii=False), encoding="utf-8")
    print(f"quality report: {rdir / 'quality-report.json'}", file=sys.stderr)
    return EXIT["report"] if errs else exit_code


def render_markdown(r: dict) -> str:
    lines = [f"# IYAL quality gate — {r['mode']} — {r['decision']} (exit {r['exit_code']})", "",
             f"- commit: `{r['commit_sha']}`  base: `{r['base_ref']}`  profile: `{r['environment']['profile']}`",
             f"- started: {r['started_at']}  duration: {r['duration_s']} s", "",
             *(["## Stage times", ""] + [f"- {t['stage']}: {t['elapsed_s']} s" for t in r.get("stage_timings", [])] + [""]
               if r.get("stage_timings") else []),
             "## Results", "", "| id | kind | status |", "|---|---|---|"]
    lines += [f"| {x['id']} | {x['kind']} | {x['status']} |" for x in r["results"]]
    blocking = [f for f in r["findings"] if f["status"] == "FAIL"]
    known = [f for f in r["findings"] if f["status"] == "KNOWN_GAP"]
    lines += ["", f"## Blocking findings ({len(blocking)})", ""]
    lines += [f"- `{f['code']}` {f['message']}" for f in blocking[:300]]
    lines += ["", f"## Known gaps — baselined, NOT passing ({len(known)})", ""]
    lines += [f"- `{f['code']}` {f['ref']}" for f in known[:300]]
    if r["deferred"]:
        lines += ["", "## Deferred to CI (not a pass)", ""] + [f"- {d}" for d in r["deferred"]]
    return "\n".join(lines) + "\n"


# --------------------------------------------------------------------------- main
def parse(argv: list[str]):
    p = argparse.ArgumentParser(prog="quality-gate", add_help=True)
    p.add_argument("mode", choices=MODES)
    p.add_argument("--base")
    p.add_argument("--ids")
    p.add_argument("--xcresult", help="macOS profile: xcresult-tests.json, a .xcresult bundle, or the downloaded "
                                      "artifact directory of the macOS build/test job")
    p.add_argument("--head", help="push mode: the commit being pushed (default HEAD)")
    p.add_argument("--docs-only", action="store_true",
                   help="pr mode, any profile: no xcresult because the PR changes only docs (CI-DOCS-SKIP-001); "
                        "the gate verifies the diff itself and fails closed otherwise")
    try:
        args = p.parse_args(argv)
    except SystemExit as exc:
        raise Usage(str(exc)) from exc
    if args.mode == "acceptance" and not args.ids:
        raise Usage("acceptance mode requires --ids")
    if args.mode in ("pr", "impacted", "push") and not args.base:
        # M0-09R G-1: comparing HEAD with itself silently disables V-SPC-001/002.
        raise Usage(f"{args.mode} mode requires --base (the merge-base with the target branch)")
    if args.docs_only and (args.mode != "pr" or args.xcresult):
        raise Usage("--docs-only is only for pr mode and cannot be combined with --xcresult")
    return args


def main(argv: list[str]) -> int:
    try:
        args = parse(argv)
    except Usage:
        return EXIT["usage"]
    started = time.time()
    try:
        repo = find_repo()
    except EnvMissing as exc:
        print(f"V-GATE-000: {exc}", file=sys.stderr)
        return EXIT["env"]
    git = Git(repo)
    env = detect_environment()
    status_before = git.status()
    rdir, rid = report_dir(git, env, status_before)
    run = Run(args.mode, args, repo, git, env)
    env_fail = False
    snapshot: Path | None = None
    try:
        m = args.mode
        if m == "commit":
            # Validate what is being committed: a snapshot of the index (M0-09R G-4).
            snapshot = Path(tempfile.mkdtemp(prefix="iyal-gate-index-"))
            index_snapshot(git, snapshot)
            run.root = snapshot
        if m == "release":
            if env["profile"] != "macos-hosted":
                raise EnvMissing("release mode runs only on the macos-hosted protected environment")
            raise EnvMissing("release mode is not implemented yet; failing closed")
        if m == "pr" and args.docs_only:
            run.verify_docs_only()  # before any stage: a rejected claim stops the run (fail closed)
        if m in ("spec", "commit", "pr", "impacted"):
            with run.timed("spec"):
                run.stage_spec()
        if m in ("static", "push"):
            with run.timed("static"):
                run.stage_static(staged_only=False)
        if m in ("commit", "pr"):
            with run.timed("static"):
                run.stage_static(staged_only=(m == "commit"))
        if m in ("unit", "commit", "pr", "impacted"):
            with run.timed("unit"):
                run.stage_unit()
        if m in ("commit", "pr"):
            with run.timed("selftest"):
                run.stage_selftest()  # M0-09R G-5
        if m == "impacted":
            run.result("impact-analysis", "impacted", "PASS",
                       evidence=["no module map yet: fell back to the full unit family (pipeline §4)"])
        if m == "pr":
            with run.timed("xcode"):
                run.stage_xcode()
        if m == "acceptance":
            ids = {catalog.normalize_id(x.strip()) for x in args.ids.split(",") if x.strip()}
            with run.timed("acceptance"):
                run.stage_acceptance(ids)
        if m == "selftest":
            with run.timed("selftest"):
                run.stage_selftest()
    except EnvMissing as exc:
        env_fail = True
        if not any(f["code"] == "V-GATE-000" for f in run.findings):
            run.finding(args.mode, "V-GATE-000", str(exc))
        run.result("environment", "environment", "BLOCKED")
    except Exception as exc:  # noqa: BLE001 — M0-09R G-10: an internal error still writes a report
        env_fail = True
        tb = traceback.format_exc(limit=3)
        run.finding(args.mode, "V-GATE-009", _redact(f"internal gate error: {type(exc).__name__}: {exc}"))
        run.result("internal-error", "environment", "BLOCKED", evidence=[_redact(tb[-1500:])])
    finally:
        run.cleanup()
        if snapshot is not None:
            shutil.rmtree(snapshot, ignore_errors=True)
            run.root = repo
    if run.deferred and (args.mode == "pr" or env["ci"]):
        # M0-09R G-7: in pr mode or CI, deferred work is not done; BLOCK.
        run.finding("gate", "V-GATE-008", f"{len(run.deferred)} result(s) deferred to CI in {args.mode} mode "
                                          f"({', '.join(run.deferred[:6])}); deferred is not a pass here")
        env_fail = True
    status_after = git.status()
    if status_after != status_before:
        run.finding("hygiene", "V-GATE-005", "the gate changed `git status --porcelain --ignored` (ENG-BOOT-008)")
        run.fail_stage(EXIT["static"])
    if env_fail:
        exit_code = EXIT["env"]
    elif run.stage_codes:
        exit_code = run.stage_codes[0]
    else:
        exit_code = 0
    if exit_code == 0 and any(r["status"] in ("FAIL", "BLOCKED", "NOT_RUN", "SKIPPED") for r in run.results):
        exit_code = EXIT["skip"]  # never ALLOW with an unexplained non-pass result
    if exit_code == 0 and any(f["status"] == "FAIL" for f in run.findings):
        exit_code = EXIT["skip"]  # M0-09R G-10: a FAIL finding never ALLOWs
    if exit_code != 0:
        decision = "BLOCK"
    elif run.deferred:
        decision = "ALLOW_LOCAL_DEFERRED"  # M0-09R G-7: locally useful, not complete
    else:
        decision = "ALLOW"
    try:
        final = write_report(run, started, status_before, status_after, rdir, rid, decision, exit_code)
    except Exception as exc:  # noqa: BLE001 — report could not be written: fail closed with a clear code
        print(f"V-GATE-009: could not write the quality report: {type(exc).__name__}: {exc}", file=sys.stderr)
        return EXIT["env"]
    blocking = sum(1 for f in run.findings if f["status"] == "FAIL")
    known = sum(1 for f in run.findings if f["status"] == "KNOWN_GAP")
    deferred = len(run.deferred)
    shown = decision if final == exit_code else "BLOCK"
    print(f"quality-gate {args.mode}: {shown} (exit {final}); "
          f"blocking findings {blocking}, known gaps {known}, deferred to CI {deferred}", file=sys.stderr)
    return final


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
