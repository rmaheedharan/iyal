#!/usr/bin/env python3
"""Generate spec/acceptance.toml from approved prose (M0-14, Iniya). Stdlib only.

Inputs (all in the repo): acceptance/ACCEPTANCE_SPECIFICATION.md (AC-*),
implementation/QUALITY_ENGINEERING_PLAN.md (ENG-* table rows),
implementation/audit/M0-07-ACCEPTANCE-TRACEABILITY-AUDIT.md (section 3 automation
class, section 4 fixture 'Used by' columns). Hashes come from hash_acceptance.py.
The only hand-written metadata is REQ (crosswalk fallback), TD_DEPS and P0 below.
Usage: gen_acceptance_toml.py [--root REPO] [--crosswalk PATH] [--requirements PATH] > spec/acceptance.toml
"""
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from hash_acceptance import text_sha256  # noqa: E402

AC_FILE = "acceptance/ACCEPTANCE_SPECIFICATION.md"
ENG_FILE = "implementation/QUALITY_ENGINEERING_PLAN.md"
M07_FILE = "implementation/audit/M0-07-ACCEPTANCE-TRACEABILITY-AUDIT.md"

# AC -> requirement links come from Kaviya's crosswalk (spec/crosswalk-ac-to-req.md, or --crosswalk PATH).
# ENG-* are mapped here (Iniya): gate/CI criteria -> REL-GATE-001 (tentative); GHA-008 and TEAM-* -> none.
ENG_REQ = {}
for _n in range(1, 11):
    ENG_REQ[f"ENG-BOOT-{_n:03d}"] = ["REL-GATE-001"]
for _n in range(1, 8):
    ENG_REQ[f"ENG-GHA-{_n:03d}"] = ["REL-GATE-001"]


def parse_crosswalk(path):
    req, tent = {}, {}
    for l in Path(path).read_text(encoding="utf-8").split("\n"):
        c = [x.strip() for x in l.split("|")]
        if len(c) > 4 and re.match(r"^AC-[A-Z]+-\d+$", c[1]):
            req[c[1][3:]] = [x.strip() for x in c[3].split(",") if x.strip()]
            if "tentative" in c[4] or "partial" in c[4]:
                tent[c[1][3:]] = c[4]
    return req, tent


def known_requirements(path):
    import tomllib
    return {r["id"] for r in tomllib.loads(Path(path).read_text(encoding="utf-8"))["requirement"]}


# Decision dependencies from M0-07 section 2.4 plus TD register (OPEN_TECHNICAL_DECISIONS.md).
TD_DEPS = {}
def _td(td, ids):
    for i in ids:
        TD_DEPS.setdefault(i, []).append(td)
_td("TD-004", ["DOC-003", "DOC-006", "DOC-007", "DOC-008", "IO-002", "IO-003"])
_td("TD-006", ["DIAG-004"]); _td("TD-007", ["DIAG-002", "DIAG-005"])
_td("TD-008", ["SVG-001", "SVG-002", "SVG-003", "SEC-001"]); _td("TD-018", ["IO-004", "IO-005"])
_td("TD-015", ["WORK-003"]); _td("TD-010", ["TERM-003"]); _td("TD-005", ["WORK-006", "WORK-013", "NFR-004"])

# Priority only where the approved prose states it (TEST_MAPPING_AND_COVERAGE.md).
P0 = {f"WORK-{n:03d}": "acceptance/TEST_MAPPING_AND_COVERAGE.md 'These are P0 criteria' (WORK-008..015 table)" for n in range(8, 16)}
P0.update({f"ENG-BOOT-{n:03d}": "acceptance/TEST_MAPPING_AND_COVERAGE.md 'These IDs are P0 engineering requirements'" for n in range(1, 11)})

ENV = {"U": ["linux-portable"], "I": ["linux-portable", "macos-hosted"], "X": ["macos-hosted"], "H": ["manual"], "P": ["personal-mac"]}
ENG_CLASS = {"ENG-GHA-004": "H", "ENG-GHA-008": "H"}
ENG_GATE = {1: "pr", 2: "commit", 3: "commit", 4: "commit", 5: "pr", 6: "commit", 7: "commit", 8: "commit", 9: "pr", 10: "commit"}
GHA_GATE = {1: "pr", 2: "commit", 3: "pr", 4: "release", 5: "commit", 6: "commit", 7: "commit", 8: "release"}


def q(s):
    return '"' + s.replace("\\", "\\\\").replace('"', '\\"') + '"'


def arr(xs):
    return "[" + ", ".join(q(x) for x in xs) + "]"


def slug(h):
    s = h.strip().lower()
    s = re.sub(r"[^\w\- ]", "", s, flags=re.U)
    return s.replace(" ", "-")


def expand_used_by(cell):
    out = []
    for dom, n0, rest in re.findall(r"([A-Z]+)-(\d+)((?:[/…]\d+)*)", cell):
        prev = int(n0)
        out.append(f"{dom}-{prev:03d}")
        for sep, num in re.findall(r"([/…])(\d+)", rest):
            n = int(num)
            rng = range(prev + 1, n + 1) if sep == "…" else [n]
            out += [f"{dom}-{k:03d}" for k in rng]
            prev = n
    return out


def parse_ac(root):
    lines = (root / AC_FILE).read_text(encoding="utf-8").split("\n")
    heads = [(i + 1, l) for i, l in enumerate(lines) if re.match(r"### AC-[A-Z]+-\d+ ", l)]
    res = []
    for idx, (ln, text) in enumerate(heads):
        j = ln  # 1-based line after heading
        end = ln
        while j < len(lines) and not lines[j].startswith("#"):
            if lines[j].strip():
                end = j + 1
            j += 1
        m = re.match(r"### (AC-[A-Z]+-\d+) — (.+?)\s*$", text)
        res.append(dict(id=m.group(1), title=m.group(2), file=AC_FILE, anchor=slug(text[4:]), line=ln, line_end=end))
    return res


def parse_eng(root):
    lines = (root / ENG_FILE).read_text(encoding="utf-8").split("\n")
    res = []
    for i, l in enumerate(lines):
        m = re.match(r"\| (ENG-[A-Z]+-\d{3}) \| (.+?) \| (.+?) \|\s*$", l)
        if m:
            res.append(dict(id=m.group(1), title=m.group(2), file=ENG_FILE, anchor=m.group(1), line=i + 1, line_end=i + 1))
    return res


def parse_m07(root):
    text = (root / M07_FILE).read_text(encoding="utf-8")
    sec3 = text[text.index("## 3. Automation classification"):text.index("## 4. Deterministic fixture")]
    cls = {}
    for l in sec3.split("\n"):
        c = [x.strip() for x in l.split("|")]
        if len(c) > 5 and re.match(r"^[A-Z]+-\d+$", c[1]):
            cls[c[1]] = dict(primary=c[2], also=c[3], pm=c[4].replace("*", ""))
    sec4 = text[text.index("## 4. Deterministic fixture"):text.index("## 5. Machine-readable")]
    fx = {}
    for l in sec4.split("\n"):
        c = [x.strip() for x in l.split("|")]
        if len(c) > 4 and re.match(r"^FX-[A-Z]+-\d+$", c[1]):
            for ac in expand_used_by(c[3]):
                fx.setdefault(ac, []).append(c[1])
    return cls, fx


def main():
    root = Path(".")
    if "--root" in sys.argv:
        root = Path(sys.argv[sys.argv.index("--root") + 1])
    arg = lambda k, d: sys.argv[sys.argv.index(k) + 1] if k in sys.argv else d
    REQ, TENT = parse_crosswalk(arg("--crosswalk", root / "spec/crosswalk-ac-to-req.md"))
    known = known_requirements(arg("--requirements", root / "spec/requirements.toml"))
    unknown = sorted({r for v in list(REQ.values()) + list(ENG_REQ.values()) for r in v} - known)
    if unknown:
        sys.exit(f"requirement IDs not in requirements.toml: {unknown}")
    cls, fx = parse_m07(root)
    out = ["# spec/acceptance.toml -- machine catalogue of approved acceptance criteria (M0-14).",
           "# GENERATED by tooling/spec/gen_acceptance_toml.py; text_sha256 per spec/README-acceptance-hash.md.",
           "# This file mirrors the approved prose; it never carries a second copy of criterion wording.",
           "# status: planned|active|retired (lead ruling 2026-12-06). Nothing is active until its task claims it.",
           "# requirement_ids: AC-* from Kaviya's crosswalk; ENG-* mapped by Iniya (see comments).",
           ""]
    crits = parse_ac(root) + parse_eng(root)
    n_ac = sum(c["id"].startswith("AC-") for c in crits)
    for c in crits:
        cid = c["id"]
        short = cid[3:] if cid.startswith("AC-") else None
        kind = "product" if short else "engineering"
        dom = cid.split("-")[1]
        notes = []
        if short:
            info = cls[short]
            klass = info["primary"]
            envs = list(ENV[klass])
            for a in info["also"].replace("—", "").split(","):
                a = a.strip()
                if a in ENV:
                    envs += [e for e in ENV[a] if e not in envs]
            if info["pm"].startswith("P"):
                envs.append("personal-mac")
                if info["pm"] == "P?":
                    notes.append("personal-mac is PROVISIONAL (P? in M0-07; resolve via hosted-runner capability spike)")
            reqs = REQ[short]
            if short in TENT:
                notes.append("crosswalk: " + TENT[short])
            if not reqs:
                notes.append("requirement_ids empty (V-REQ-002 expected)")
            fixtures = sorted(set(fx.get(short, [])))
            deps = TD_DEPS.get(short, [])
            gp = {"U": ["commit", "pr"], "I": ["commit", "pr"], "X": ["pr"], "H": ["release"], "P": ["release"]}[klass]
            if "personal-mac" in envs and "release" not in gp:
                gp = gp + ["release"]
        else:
            n = int(cid[-3:])
            fam = cid.split("-")[1]
            klass = ENG_CLASS.get(cid, "I")
            envs = ["manual"] if klass == "H" else (["linux-portable", "macos-hosted"] if fam != "GHA" else ["macos-hosted"])
            reqs, fixtures, deps = ENG_REQ.get(cid, []), [], []
            gate = ENG_GATE[n] if fam == "BOOT" else GHA_GATE[n] if fam == "GHA" else "pr"
            gp = [gate]
            notes.append("engineering criterion: no product requirement (charter/QE plan is the source); class 'I' used for CI/process checks, enum has no CI value")
        out.append("[[criterion]]")
        out.append(f"id = {q(cid)}")
        out.append(f"kind = {q(kind)}")
        out.append(f"title = {q(c['title'])}")
        if short:
            out.append(f"requirement_ids = {arr(reqs)}  # Kaviya crosswalk")
        else:
            out.append(f"requirement_ids = {arr(reqs)}  # Iniya mapping" + ("" if reqs else "; none (governance/process criterion)"))
        if short in P0 or cid in P0:
            out.append(f"priority = \"P0\"  # source: {P0.get(short) or P0[cid]}")
        else:
            out.append("# priority: not stated in approved prose; deliberately omitted (V-PRI-001 expected)")
        out.append(f"domain = {q(dom)}")
        out.append(f"source = {{ file = {q(c['file'])}, anchor = {q(c['anchor'])}, line = {c['line']}, line_end = {c['line_end']} }}")
        out.append(f"text_sha256 = {q(text_sha256(root / c['file'], c['line'], c['line_end']))}")
        out.append(f"automation = {{ class = {q(klass)}, status = \"planned\" }}")
        out.append(f"environments = {arr(envs)}")
        out.append(f"fixtures = {arr(fixtures)}")
        out.append(f"decision_deps = {arr(deps)}")
        out.append(f"gate_profiles = {arr(gp)}")
        out.append('status = "planned"')
        for nt in notes:
            out.append(f"# NOTE: {nt}")
        out.append("")
    sys.stdout.write("\n".join(out))
    sys.stderr.write(f"generated {len(crits)} criteria: AC {n_ac}, ENG {len(crits) - n_ac}\n")


if __name__ == "__main__":
    main()
