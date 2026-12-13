#!/usr/bin/env python3
"""Regenerate Tests/Fixtures/Spec/** (stdlib only). Written from the contract only
(QUALITY_GATE_DESIGN.md s3/s6/s8, M0-07 s5), never from the gate implementation.

Layout produced:
  Tests/Fixtures/Spec/good/tree/...          a minimal, fully valid mini-repo content tree
  Tests/Fixtures/Spec/bad-<CODE>/overlay/... files added or replaced on top of good/tree
  Tests/Fixtures/Spec/bad-<CODE>/expected.toml   exit_code, code, optional delete=[...], base="good"|"self"
All hashes are computed with tooling/spec/hash_acceptance.py. Nothing is hand-typed.
"""
import hashlib
import shutil
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
sys.path.insert(0, str(ROOT / "tooling" / "spec"))
from hash_acceptance import text_sha256  # noqa: E402

OUT = ROOT / "Tests" / "Fixtures" / "Spec"

AC_FILE = "acceptance/ACCEPTANCE_SPECIFICATION.md"
PRD_FILE = "product/PRODUCT_REQUIREMENTS.md"
FX_FILE = "Tests/Fixtures/Markdown/basic.md"
TEST_FILE = "Tests/Fixture/SampleTests.swift"

PROSE = """# Mini Acceptance Specification

### AC-DOC-001 — Save and reopen
Given a document is saved, when it is reopened, then content is preserved.

### AC-DOC-002 — Keyboard editing
Core editing is operable by keyboard.
"""
PRD = """# Mini PRD

- P0: Documents can be saved and reopened without loss.
- P1: Editing is fully keyboard operable.
"""
# Marker lines are assembled so that no source line here is itself a marker (rule A10).
MARK = "// cov" + "ers: "
SWIFT = (MARK + "AC-DOC-001\n// test-id: T-DOC-1\n" + MARK + "AC-DOC-002\n// test-id: T-DOC-2\n")
FXBODY = "# fixture\nhello\n"


def q(s):
    return '"' + str(s).replace("\\", "\\\\").replace('"', '\\"') + '"'


def arr(xs):
    return "[" + ", ".join(q(x) for x in xs) + "]"


def write(base, rel, text):
    p = base / rel
    p.parent.mkdir(parents=True, exist_ok=True)
    p.write_text(text, encoding="utf-8")


def sha_file(text):
    return hashlib.sha256(text.encode()).hexdigest()


def block(tree, rel, line, line_end):
    return text_sha256(tree / rel, line, line_end)


def req_toml(tree, extra="", drop_prd_line2=False):
    l1, l2 = 3, 4
    s = ""
    reqs = [("FR-DOC-001", "P0", l1, "Documents can be saved and reopened without loss."),
            ("FR-DOC-002", "P1", l2, "Editing is fully keyboard operable.")]
    for rid, pri, ln, title in reqs:
        if drop_prd_line2 and ln == l2:
            continue
        s += (f'[[requirement]]\nid = {q(rid)}\nkind = "functional"\ntitle = {q(title)}\npriority = {q(pri)}\n'
              f'source = {{ file = {q(PRD_FILE)}, anchor = {q("prd-" + rid.lower())}, line = {ln}, line_end = {ln} }}\n'
              f'text_sha256 = {q(block(tree, PRD_FILE, ln, ln))}\nstatus = "active"\nrelease = "R1"\ntd_refs = []\n\n')
    return s + extra


def ac_entry(tree, cid, title, line, line_end, reqs, pri, fixtures=(), status="active", extra=""):
    s = f'[[criterion]]\nid = {q(cid)}\nkind = "product"\ntitle = {q(title)}\nrequirement_ids = {arr(reqs)}\n'
    if pri:
        s += f"priority = {q(pri)}\n"
    s += (f'domain = {q(cid.split("-")[1])}\n'
          f'source = {{ file = {q(AC_FILE)}, anchor = {q(cid.lower())}, line = {line}, line_end = {line_end} }}\n'
          f'text_sha256 = {q(block(tree, AC_FILE, line, line_end))}\n'
          f'automation = {{ class = "U", status = "automated" }}\nenvironments = ["linux-portable"]\n'
          f'fixtures = {arr(fixtures)}\ndecision_deps = []\ngate_profiles = ["commit"]\nstatus = {q(status)}\n{extra}\n')
    return s


def ac_toml(tree, drop=(), pri_missing=(), empty_reqs=(), ids=None, fx1=("FX-MD-01",)):
    ids = ids or {}
    specs = [("AC-DOC-001", "Save and reopen", 3, 4, ["FR-DOC-001"], "P0", fx1),
             ("AC-DOC-002", "Keyboard editing", 6, 7, ["FR-DOC-002"], "P1", ())]
    s = ""
    for cid, title, a, b, r, p, f in specs:
        if cid in drop:
            continue
        s += ac_entry(tree, ids.get(cid, cid), title, a, b, [] if cid in empty_reqs else r,
                      None if cid in pri_missing else p, f)
    return s


def tests_toml(tests=None):
    tests = tests or [("T-DOC-1", ["AC-DOC-001"]), ("T-DOC-2", ["AC-DOC-002"]), ("T-DOC-3", ["AC-DOC-001", "AC-DOC-002"])]
    s = ""
    for tid, covers in tests:
        s += (f'[[test]]\ntest_id = {q(tid)}\nname = {q(tid)}\npath = {q(TEST_FILE)}\nframework = "xctest"\nkind = "unit"\n'
              f'environment = "linux-portable"\ncovers = {arr(covers)}\nfixtures = []\nrequired = true\nprofiles = ["commit"]\n'
              f'owner = "karthik"\nexpected_runtime_s = 1\nevidence = "junit"\n\n')
    return s


def fixtures_toml(sha):
    return (f'[[fixture]]\nid = "FX-MD-01"\nversion = "1"\npath = {q(FX_FILE)}\nsha256 = {q(sha)}\nowner = "iniya"\n')


APPROVERS = '[[approver]]\nid = "rmaheedharan"\nkind = "human"\n'
QUA_OK = dict(id="Q-1", test_id="T-DOC-3", owner="karthik", issue="ISSUE-1", reason="flaky timing", root_cause="race in watcher",
              affected_ac=["AC-DOC-001"], compensating_verification="T-DOC-1", created="2099-01-01", expiry="2099-01-10",
              approved_by="rmaheedharan", approval_ref="D-99")
WVR_OK = dict(waiver_id="W-1", ac_id="AC-DOC-002", reason_not_automatable="visual judgement",
              automated_part_test_ids=["T-DOC-2"], human_review={"role": "reviewer", "checklist_ref": "CL-1", "evidence_required": ["screenshot"]},
              release_gate_status="advisory", approved_by="rmaheedharan", approval_ref="D-98", expires="2099-12-31")


def table(name, d, omit=()):
    s = f"[[{name}]]\n"
    for k, v in d.items():
        if k in omit:
            continue
        if isinstance(v, dict):
            s += f"{k} = {{ " + ", ".join(f"{a} = {q(b) if not isinstance(b, list) else arr(b)}" for a, b in v.items()) + " }\n"
        elif isinstance(v, list):
            s += f"{k} = {arr(v)}\n"
        else:
            s += f"{k} = {q(v)}\n"
    return s


def build_tree(tree, prose=PROSE, prd=PRD, fxbody=FXBODY):
    write(tree, AC_FILE, prose)
    write(tree, PRD_FILE, prd)
    write(tree, TEST_FILE, SWIFT)
    write(tree, FX_FILE, fxbody)
    write(tree, "spec/requirements.toml", req_toml(tree))
    write(tree, "spec/acceptance.toml", ac_toml(tree))
    write(tree, "spec/tests.toml", tests_toml())
    write(tree, "spec/fixtures.toml", fixtures_toml(sha_file(fxbody)))
    write(tree, "spec/approvers.toml", APPROVERS)
    for n in ("waivers", "quarantine", "approvals"):
        write(tree, f"spec/{n}.toml", "# none\n")


def expected(name, code, exit_code, delete=(), base="self", args=("spec",)):
    d = OUT / name
    s = f'code = {q(code)}\nexit_code = {exit_code}\nbase = {q(base)}\nargs = {arr(args)}\ndelete = {arr(delete)}\n'
    write(d, "expected.toml", s)
    return d / "overlay"


def main():
    if OUT.exists():
        shutil.rmtree(OUT)
    good = OUT / "good" / "tree"
    build_tree(good)
    write(OUT / "good", "expected.toml", 'code = ""\nexit_code = 0\nbase = "self"\nargs = ["spec"]\ndelete = []\n')

    def ov(code, rel, text, exit_code=10, **kw):
        o = expected("bad-" + code, code, exit_code, **kw)
        write(o, rel, text)
        return o

    ov("V-ID-001", "spec/acceptance.toml", ac_toml(good) + ac_entry(good, "AC-DOC-001", "Save and reopen", 3, 4, ["FR-DOC-001"], "P0"))
    ov("V-ID-002", "spec/acceptance.toml", ac_toml(good, ids={"AC-DOC-002": "XX-DOC-002"}))
    o = ov("V-ID-003", "spec/acceptance.toml", ac_toml(good, drop=("AC-DOC-002",)))
    write(o, "spec/tests.toml", tests_toml([("T-DOC-1", ["AC-DOC-001"]), ("T-DOC-3", ["AC-DOC-001"])]))
    # gap: DOC-001 and DOC-003 exist, DOC-002 neither present nor retired (prose renumbered to match)
    prose = PROSE.replace("AC-DOC-002", "AC-DOC-003")
    o = ov("V-ID-004", AC_FILE, prose)
    write(o, "spec/acceptance.toml", ac_toml(good, ids={"AC-DOC-002": "AC-DOC-003"}).replace("anchor = \"ac-doc-002\"", "anchor = \"ac-doc-003\""))
    write(o, "spec/tests.toml", tests_toml([("T-DOC-1", ["AC-DOC-001"]), ("T-DOC-2", ["AC-DOC-003"])]))
    # requirement with no active AC
    extra = ('[[requirement]]\nid = "FR-DOC-003"\nkind = "functional"\ntitle = "Orphan requirement"\npriority = "P1"\n'
             f'source = {{ file = {q(PRD_FILE)}, anchor = "prd-fr-doc-003", line = 4, line_end = 4 }}\n'
             f'text_sha256 = {q(block(good, PRD_FILE, 4, 4))}\nstatus = "active"\nrelease = "R1"\ntd_refs = []\n')
    ov("V-REQ-001", "spec/requirements.toml", req_toml(good, extra="\n" + extra))
    ov("V-REQ-002", "spec/acceptance.toml", ac_toml(good, empty_reqs=("AC-DOC-002",)))
    prd3 = PRD + "- P0: A bullet that carries a priority tag but has no requirement ID.\n"
    ov("V-REQ-003", PRD_FILE, prd3)
    ov("V-PRI-001", "spec/acceptance.toml", ac_toml(good, pri_missing=("AC-DOC-002",)))
    o = ov("V-TST-001", "spec/tests.toml", tests_toml([("T-DOC-2", ["AC-DOC-002"])]))
    write(o, TEST_FILE, MARK + "AC-DOC-002\n// test-id: T-DOC-2\n")
    ov("V-TST-002", "spec/tests.toml", tests_toml([("T-DOC-1", ["AC-DOC-001"]), ("T-DOC-2", ["AC-DOC-002"]), ("T-DOC-3", ["AC-DOC-001", "AC-DOC-099"])]))
    ov("V-TST-005", "spec/tests.toml", tests_toml([("T-DOC-1", ["AC-DOC-001"]), ("T-DOC-2", ["AC-DOC-002"]), ("T-DOC-3", [])]))
    # unapproved wording change relative to the committed base (good): prose + hash change, no approvals entry
    prose2 = PROSE.replace("content is preserved", "content is preserved exactly")
    t2 = OUT / "_scratch"
    build_tree(t2, prose=prose2)
    o = expected("bad-V-SPC-001", "V-SPC-001", 15, base="good")
    write(o, AC_FILE, prose2)
    write(o, "spec/acceptance.toml", (t2 / "spec/acceptance.toml").read_text())
    shutil.rmtree(t2)
    wv = table("waiver", WVR_OK, omit=("expires",))
    ov("V-WVR-001", "spec/waivers.toml", wv)
    q1 = table("quarantine", QUA_OK, omit=("owner",))
    ov("V-QUA-001", "spec/quarantine.toml", q1, exit_code=14)
    q3 = table("quarantine", dict(QUA_OK, approved_by="mahee-agent"))
    o = ov("V-QUA-003", "spec/quarantine.toml", q3, exit_code=14)
    write(o, "spec/approvers.toml", APPROVERS + '\n[[approver]]\nid = "mahee-agent"\nkind = "agent"\n')
    q5 = table("quarantine", dict(QUA_OK, created="2099-01-01", expiry="2099-03-01"))
    ov("V-QUA-005", "spec/quarantine.toml", q5, exit_code=14)
    ov("V-FIX-001", FX_FILE, "# fixture\nTAMPERED\n")
    # lead clarification 3: missing required input = exit 16 V-GATE-000; unparsable = exit 10 V-CAT-001
    o = expected("bad-V-GATE-000", "V-GATE-000", 16, delete=("spec/requirements.toml",))
    write(o, "README.txt", "overlay is empty; spec/requirements.toml is deleted by expected.toml\n")
    ov("V-CAT-001", "spec/acceptance.toml", "[[criterion]\nid = \n")
    # baseline mechanism (lead answer Q16+): only V-REQ-001/002 and V-PRI-001 may be baselined
    def baseline(code, ref):
        return table("known", dict(code=code, ref=ref, reason="pre-existing gap owned by the human", decision_ref="D-97"))

    d = OUT / "ok-known-gap-V-PRI-001"
    write(d, "expected.toml", 'code = "V-PRI-001"\nexit_code = 0\nbase = "self"\nargs = ["spec"]\ndelete = []\nstatus = "KNOWN_GAP"\n')
    write(d / "overlay", "spec/acceptance.toml", ac_toml(good, pri_missing=("AC-DOC-002",)))
    write(d / "overlay", "spec/baseline.toml", baseline("V-PRI-001", "AC-DOC-002"))
    write(d / "overlay", "spec/decisions.toml", '[[decision]]\nid = "D-97"\nstatus = "ACCEPTED"\n')
    o = ov("V-GATE-002", "spec/baseline.toml", baseline("V-ID-001", "AC-DOC-001"))
    o = ov("V-GATE-003", "spec/baseline.toml", baseline("V-PRI-001", "AC-DOC-002"))  # nothing matches: good has the priority
    print("fixtures written to", OUT)


if __name__ == "__main__":
    main()
