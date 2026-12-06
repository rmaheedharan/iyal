"""Specification / traceability validator (Gate 0, `spec` mode).

Implements the V-* codes of implementation/audit/M0-07 §5.5 that can be decided
from the catalogue, the prose and the git base ref. Codes that need test results
(V-SKP-*) are checked by the `unit` stage in gate.py.

Standard library only.
"""
from __future__ import annotations

import datetime as dt
import re
from dataclasses import dataclass, field
from pathlib import Path

from catalog import (
    AC_ID_RE,
    PRIORITIES,
    REQ_ID_RE,
    Catalog,
    normalize_id,
    prd_tagged_lines,
    prose_criterion_ids,
    text_sha256,
)

# Exit-code family for each code prefix (QUALITY_GATE_DESIGN.md §3).
SPEC_CHANGE_CODES = {"V-SPC-001", "V-SPC-002", "V-SPC-003", "V-SPC-004"}
QUARANTINE_CODES_PREFIX = "V-QUA-"
QUARANTINE_MAX_DAYS = 14  # PROPOSED policy maximum (M0-07 V-QUA-005)

# A marker is a comment line `// covers: ID` or `# covers: ID`, or a Swift Testing tag `.ac("ID")`.
MARKER_RE = re.compile(r"(?m)(?:^[ \t]*(?://|#)[ \t]*covers:[ \t]*|\.ac\(\")((?:AC|ENG)[-_][A-Z]+[-_]\d{3})")


@dataclass
class Finding:
    code: str
    message: str
    ref: str = ""

    def as_dict(self) -> dict:
        return {"code": self.code, "message": self.message, "ref": self.ref}


@dataclass
class SpecResult:
    findings: list[Finding] = field(default_factory=list)
    counts: dict = field(default_factory=dict)
    coverage: dict = field(default_factory=dict)
    approvers_introduced: bool = False

    def add(self, code: str, message: str, ref: str = "") -> None:
        self.findings.append(Finding(code, message, ref))

    @property
    def exit_code(self) -> int:
        if not self.findings:
            return 0
        codes = {f.code for f in self.findings}
        # Non-spec-change failures take the generic spec code; an unapproved spec
        # change alone gives 15; quarantine violations alone give 14.
        if codes <= SPEC_CHANGE_CODES:
            return 15
        if all(c.startswith(QUARANTINE_CODES_PREFIX) for c in codes):
            return 14
        return 10


def _src(entry: dict) -> dict:
    s = entry.get("source") or {}
    return s if isinstance(s, dict) else {}


def _approval_values(a: dict) -> tuple[str | None, str | None]:
    """The exact old/new values an approval names (M0-09R G-3). Hashes win over plain values."""
    old = a.get("old_sha256", a.get("old"))
    new = a.get("new_sha256", a.get("new"))
    return (None if old is None else str(old)), (None if new is None else str(new))


def value_digest(value) -> str:
    """Stable digest of a structured value (e.g. thresholds) for exact approval matching."""
    import hashlib
    import json
    return hashlib.sha256(json.dumps(value, sort_keys=True, ensure_ascii=False).encode("utf-8")).hexdigest()


def _approved(cat: Catalog, target: str, change_type: str, old, new, approvers: set[str]) -> bool:
    """True only for an approval of exactly this old -> new change (M0-09R G-3).

    An approval without both values never matches; it is reported as V-SPC-004.
    """
    old_s = "" if old is None else str(old)
    new_s = "" if new is None else str(new)
    for a in cat.entries("approvals.toml", "approval"):
        if a.get("target_id") != target or a.get("change_type") != change_type:
            continue
        if a.get("id") in _USED_APPROVAL_IDS and change_type not in STATE_APPROVAL_TYPES:
            # Single use for change checks (V-SPC-*): an approval present at the base cannot approve a
            # new change. A state approval (priority_below_requirement) stays valid while its exact
            # old/new state holds (round 2 R2-1).
            continue
        a_old, a_new = _approval_values(a)
        if a_old is None or a_new is None:
            continue
        if a_old != old_s or a_new != new_s:
            continue
        if a.get("approved_by") in approvers and _decision_ok(a):
            return True
    return False


def _link_text(ids) -> str:
    """Canonical text of a requirement_ids list for approvals: sorted, comma-joined, no spaces."""
    return ",".join(sorted(str(i) for i in (ids or [])))


def _decision_ok(a: dict, accepted="__global__") -> bool:
    """GATE-APPR-001: decision_log_ref must be an accepted decision (ACCEPTED at base and in the log)."""
    ref = a.get("decision_log_ref")
    if not ref:
        return False
    acc = _ACCEPTED if isinstance(accepted, str) else accepted
    return acc is None or str(ref) in acc


_USED_APPROVAL_IDS: set = set()
_ACCEPTED: set | None = None  # decisions the gate honours; None = not checked (direct callers)


def xcode_approved(cat: Catalog | None, base: Catalog | None, code: str, file: str, shas,
                   accepted: set | None = None, owners=None, state: bool = False) -> str | None:
    """GATE-OD-001: id of an owner approval {type=xcode_setting, code, file, sha256} for this finding, or None.

    Rules: approved_by is a human approver read from the BASE catalogue (GATE-APPR-001) and decision_log_ref
    an accepted decision. A finding about a change is single use: an approval already present at the base
    cannot approve a new change (M0-09F G-3). A state finding (state=True: the flagged setting exists on every
    run) keeps its approval while the exact setting is unchanged (owner decision XC-EXC-001); the hash covers
    target, configuration, object id and the setting line, so any change needs a new approval.
    No shared state: the used-id set is local.
    """
    if cat is None:
        return None
    used = set() if state or not base else {a.get("id") for a in base.entries("approvals.toml", "approval")
                                              if a.get("id")}
    approvers, agents, _, _ = effective_approvers(cat, base, owners)
    want = set(shas)
    for a in cat.entries("approvals.toml", "approval"):
        if a.get("type") != "xcode_setting" or a.get("code") != code or a.get("file") != file:
            continue
        if not a.get("id") or a.get("id") in used or str(a.get("sha256", "")).lower() not in want:
            continue
        by = str(a.get("approved_by", ""))
        if by in approvers and by.lower() not in agents and _decision_ok(a, accepted):
            return str(a["id"])
    return None


STATE_APPROVAL_TYPES = {"priority_below_requirement"}


def _human_approvers(cat: Catalog) -> set[str]:
    out = set()
    for a in cat.entries("approvers.toml", "approver"):
        # GATE-APPR-001: kind = "human" must be explicit.
        if a.get("kind") == "human" and not a.get("agent", False):
            out.add(a.get("id") or a.get("github") or a.get("name"))
    out.discard(None)
    return out


def _owner_names(owners=None) -> set[str]:
    if owners is None:
        import static_checks
        owners = static_checks.DEFAULT_HUMAN_OWNERS - static_checks.BOT_OWNERS
    return {str(o).lstrip("@") for o in owners}


def effective_approvers(cat: Catalog, base: Catalog | None, owners=None):
    """GATE-APPR-001: who may approve. Returns (approvers, agents, introduced, problems).

    Approvers are read from the BASE catalogue, so a branch cannot add its own approver. When the base has no
    approvers.toml (first introduction, or no base), the head list counts only if every id is a human owner
    from CODEOWNERS; this is a protected path and needs human review (introduced = True).
    """
    agents = _agents(cat) | (_agents(base) if base is not None else set())
    if base is not None and "approvers.toml" in base.data:
        return _human_approvers(base), agents, False, []
    head_ids = {a.get("id") or a.get("github") or a.get("name") for a in cat.entries("approvers.toml", "approver")}
    head_ids.discard(None)
    if not head_ids:
        return set(), agents, False, []
    ok = _owner_names(owners)
    bad = sorted(str(i) for i in head_ids if str(i).lstrip("@") not in ok)
    problems = [f"approver {i!r} is not a human CODEOWNERS owner and the base has no approvers.toml" for i in bad]
    return ({i for i in _human_approvers(cat) if str(i).lstrip("@") in ok}), agents, True, problems


def _agents(cat: Catalog) -> set[str]:
    """Names that must never approve: agent roster plus anything marked agent."""
    roster = {"Arul", "Kaviya", "Nila", "Aravind", "Karthik", "Vignesh", "Yazhini", "Iniya",
              "mahee-agent", "claude"}
    for a in cat.entries("approvers.toml", "approver"):
        if a.get("agent") or a.get("kind") == "agent":
            roster.add(a.get("id") or a.get("name"))
    return {r.lower() for r in roster if r}


def validate(repo: Path, cat: Catalog, base: Catalog | None, today: dt.date | None = None,
             accepted: set | None = None, owners=None) -> SpecResult:
    global _ACCEPTED
    today = today or dt.date.today()
    r = SpecResult()
    reqs, crits, tests = cat.requirements, cat.criteria, cat.tests
    _ACCEPTED = accepted
    approvers, agents, introduced, appr_problems = effective_approvers(cat, base, owners)
    r.approvers_introduced = introduced
    for msg in appr_problems:
        r.add("V-SPC-003", msg, "approvers.toml")
    # Approvals are single-use (M0-09F round 1, G-3): only approvals added since the base can approve.
    _USED_APPROVAL_IDS.clear()
    if base is not None:
        _USED_APPROVAL_IDS.update(a.get("id") for a in base.entries("approvals.toml", "approval") if a.get("id"))
    seen_ids: set = set()
    for a in cat.entries("approvals.toml", "approval"):
        if not a.get("id"):
            r.add("V-SPC-004", "approval entry without an id cannot be tracked as single-use", "")
        elif a["id"] in seen_ids:
            r.add("V-SPC-004", f"duplicate approval id {a['id']}", str(a["id"]))
        else:
            seen_ids.add(a["id"])

    # ---------- V-ID ----------
    seen: dict[str, str] = {}
    for kind, items in (("requirement", reqs), ("criterion", crits)):
        for e in items:
            i = e.get("id", "")
            if i in seen:
                r.add("V-ID-001", f"duplicate ID {i} ({seen[i]} and {kind})", i)
            seen[i] = kind
            pattern = REQ_ID_RE if kind == "requirement" else AC_ID_RE
            if not isinstance(i, str) or not pattern.match(i):
                r.add("V-ID-002", f"invalid {kind} ID format: {i!r}", str(i))
    test_ids: dict[str, int] = {}
    for t in tests:
        tid = t.get("test_id")
        if not tid:
            r.add("V-ID-002", "test entry without test_id", str(t.get("name", "")))
        elif tid in test_ids:
            r.add("V-ID-001", f"duplicate test_id {tid}", tid)
        test_ids[tid] = 1

    crit_by_id = {c.get("id"): c for c in crits}
    req_by_id = {q.get("id"): q for q in reqs}
    prose = prose_criterion_ids(repo)
    for pid, (f, n) in prose.items():
        if pid not in crit_by_id:
            r.add("V-ID-003", f"{pid} is defined in {f}:{n} but missing from spec/acceptance.toml", pid)
    for cid, c in crit_by_id.items():
        if not cid or cid in prose or c.get("status") == "retired":
            continue
        # Criteria whose approved source lives outside acceptance/ (e.g. ENG-* rows in
        # implementation/QUALITY_ENGINEERING_PLAN.md) are anchored by their source hash instead.
        if str(_src(c).get("file", "")).startswith("acceptance/"):
            r.add("V-ID-003", f"{cid} is in spec/acceptance.toml but not defined in acceptance/*.md", cid)
        elif not _src(c).get("file"):
            r.add("V-ID-003", f"{cid} has no prose source", cid)

    # V-ID-004 numbering gaps within a domain (a missing, non-retired number is an error).
    by_domain: dict[str, set[int]] = {}
    for cid in crit_by_id:
        m = re.match(r"^((?:AC|ENG)-[A-Z]+)-(\d{3})$", str(cid))
        if m:
            by_domain.setdefault(m.group(1), set()).add(int(m.group(2)))
    for dom, nums in sorted(by_domain.items()):
        for n in range(1, max(nums) + 1):
            if n not in nums:
                r.add("V-ID-004", f"numbering gap: {dom}-{n:03d} is missing (IDs are never removed; retire instead)",
                      f"{dom}-{n:03d}")

    # Retired IDs are never reused (V-ID-004): a retired ID present twice, or an ID
    # that was retired at base and is active now.
    if base is not None:
        base_retired = {c.get("id") for c in base.criteria if c.get("status") == "retired"}
        base_retired |= {q.get("id") for q in base.requirements if q.get("status") in ("retired", "superseded")}
        for e in crits + reqs:
            if e.get("id") in base_retired and e.get("status") not in ("retired", "superseded"):
                r.add("V-ID-004", f"retired ID {e.get('id')} reused", e.get("id"))

    # ---------- source hashes (prose is the approved source) ----------
    for kind, items in (("requirement", reqs), ("criterion", crits)):
        for e in items:
            if e.get("status") in ("retired", "superseded"):
                continue
            s = _src(e)
            i = e.get("id", "?")
            if not s.get("file") or not s.get("line"):
                r.add("V-ID-002", f"{kind} {i} has no source.file/source.line", i)
                continue
            try:
                actual = text_sha256(repo, s["file"], int(s["line"]), s.get("line_end"))
            except (FileNotFoundError, IndexError, ValueError) as exc:
                r.add("V-ID-002", f"{kind} {i}: bad source anchor ({exc})", i)
                continue
            recorded = e.get("text_sha256")
            if recorded != actual and not _approved(cat, i, "wording", recorded, actual, approvers):
                r.add("V-SPC-001",
                      f"{kind} {i}: approved text hash {str(recorded)[:12]}… does not match "
                      f"{s['file']}:{s['line']} ({actual[:12]}…) and no approval entry exists", i)

    # ---------- V-REQ ----------
    linked: dict[str, int] = {}
    for c in crits:
        if c.get("status") == "retired":
            continue
        rids = c.get("requirement_ids") or []
        if not rids:
            r.add("V-REQ-002", f"{c.get('id')} has empty requirement_ids", c.get("id", ""))
        for rid in rids:
            q = req_by_id.get(rid)
            if q is None or q.get("status") in ("retired", "superseded"):
                # Distinct, never-baselineable code (M0-09F round 1, G-2).
                r.add("V-REQ-004", f"{c.get('id')} links to missing or retired requirement {rid}", c.get("id", ""))
            else:
                linked[rid] = linked.get(rid, 0) + 1
    deferrals = {d.get("requirement_id") for d in cat.entries("waivers.toml", "deferral")}
    for q in reqs:
        if q.get("status", "active") != "active":
            continue
        if not linked.get(q.get("id")) and q.get("id") not in deferrals:
            r.add("V-REQ-001", f"requirement {q.get('id')} has no acceptance criterion and no deferral entry",
                  q.get("id", ""))
    covered_lines: set[int] = set()
    for q in reqs:
        s = _src(q)
        if s.get("file") == "product/PRODUCT_REQUIREMENTS.md" and s.get("line"):
            end = s.get("line_end") or s["line"]
            covered_lines.update(range(int(s["line"]), int(end) + 1))
    for n, prio in prd_tagged_lines(repo):
        if n not in covered_lines:
            r.add("V-REQ-003", f"PRD bullet at product/PRODUCT_REQUIREMENTS.md:{n} ({prio}) has no requirement ID",
                  f"product/PRODUCT_REQUIREMENTS.md:{n}")

    # ---------- V-PRI ----------
    rank = {p: n for n, p in enumerate(PRIORITIES)}
    for c in crits:
        if c.get("status") == "retired":
            continue
        p = c.get("priority")
        if p not in rank:
            r.add("V-PRI-001", f"{c.get('id')} has no valid priority", c.get("id", ""))
            continue
        linked_p = [req_by_id[x].get("priority") for x in c.get("requirement_ids") or [] if x in req_by_id]
        linked_p = [x for x in linked_p if x in rank]
        if linked_p and rank[p] > min(rank[x] for x in linked_p) and not _approved(
                cat, c.get("id"), "priority_below_requirement", PRIORITIES[min(rank[x] for x in linked_p)], p,
                approvers):
            # Never baselineable: a distinct code from "no valid priority" (M0-09R G-2).
            r.add("V-PRI-002", f"{c.get('id')} priority {p} is lower than linked requirement priority "
                               f"{PRIORITIES[min(rank[x] for x in linked_p)]} without approval", c.get("id", ""))

    # ---------- V-SPC-002 (priority / status / threshold changed vs base) ----------
    if base is not None:
        base_c = {c.get("id"): c for c in base.criteria}
        for c in crits:
            b = base_c.get(c.get("id"))
            if not b:
                continue
            if b.get("priority") != c.get("priority") and not _approved(
                    cat, c.get("id"), "priority", b.get("priority"), c.get("priority"), approvers):
                r.add("V-SPC-002", f"{c.get('id')} priority changed {b.get('priority')}→{c.get('priority')} without approval",
                      c.get("id", ""))
            if b.get("status") == "active" and c.get("status") in ("planned", "retired") and not _approved(
                    cat, c.get("id"), "retire" if c.get("status") == "retired" else "status", b.get("status"),
                    c.get("status"), approvers):
                r.add("V-SPC-002", f"{c.get('id')} status lowered active→{c.get('status')} without approval",
                      c.get("id", ""))
            if b.get("thresholds") != c.get("thresholds") and not _approved(
                    cat, c.get("id"), "threshold", value_digest(b.get("thresholds")),
                    value_digest(c.get("thresholds")), approvers):
                r.add("V-SPC-002", f"{c.get('id')} thresholds changed without approval", c.get("id", ""))
            if b.get("text_sha256") != c.get("text_sha256") and not _approved(
                    cat, c.get("id"), "wording", b.get("text_sha256"), c.get("text_sha256"), approvers):
                r.add("V-SPC-001", f"{c.get('id')} text_sha256 changed versus base without approval", c.get("id", ""))
            # GATE-LINK-001: crosswalk links. Approval old/new = sorted ids joined by "," ("" for none).
            old_l, new_l = _link_text(b.get("requirement_ids")), _link_text(c.get("requirement_ids"))
            if old_l != new_l and not _approved(cat, c.get("id"), "requirement_ids", old_l, new_l, approvers):
                r.add("V-SPC-002", f"{c.get('id')} requirement_ids changed [{old_l}]→[{new_l}] without approval "
                                   "(change_type requirement_ids)", c.get("id", ""))

    # ---------- V-TST ----------
    known = set(crit_by_id)
    retired = {c.get("id") for c in crits if c.get("status") == "retired"}
    quarantined = {q.get("test_id") for q in cat.entries("quarantine.toml", "quarantine")}
    required_cover: dict[str, list[str]] = {}
    for t in tests:
        tid = t.get("test_id", "?")
        covers = [normalize_id(x) for x in t.get("covers") or []]
        if not covers:
            r.add("V-TST-005", f"test {tid} covers nothing", tid)
        for cid in covers:
            if cid not in known or cid in retired:
                r.add("V-TST-002", f"test {tid} covers unknown or retired {cid}", tid)
            elif t.get("required", True) and tid not in quarantined:
                required_cover.setdefault(cid, []).append(tid)
        path = t.get("path")
        if not path or not (repo / path).exists():
            r.add("V-TST-003", f"test {tid} path {path!r} does not exist", tid)
        else:
            src = (repo / path)
            if src.is_file():
                text = src.read_text(encoding="utf-8", errors="replace")
                markers = {normalize_id(m) for m in MARKER_RE.findall(text)}
                for cid in covers:
                    if cid not in markers:
                        r.add("V-TST-004", f"test {tid}: {path} has no `covers: {cid}` marker", tid)

    # Reverse direction of V-TST-004: markers in test sources not in tests.toml.
    mapped_pairs = {(t.get("path"), normalize_id(c)) for t in tests for c in t.get("covers") or []}
    for root in ("Tests", "Packages", "Apps"):
        base_dir = repo / root
        if not base_dir.is_dir():
            continue
        for f in base_dir.rglob("*"):
            if not f.is_file() or f.suffix not in (".swift", ".py", ".sh"):
                continue
            if "Fixtures" in f.parts:
                continue
            rel = str(f.relative_to(repo))
            for m in MARKER_RE.findall(f.read_text(encoding="utf-8", errors="replace")):
                if (rel, normalize_id(m)) not in mapped_pairs:
                    r.add("V-TST-004", f"{rel} marks `covers: {normalize_id(m)}` but spec/tests.toml has no such mapping", rel)

    waived = {w.get("ac_id") for w in cat.entries("waivers.toml", "waiver")}
    active_p01 = [c for c in crits if c.get("status") == "active" and c.get("priority") in ("P0", "P1")]
    for c in active_p01:
        if c.get("id") not in required_cover and c.get("id") not in waived:
            r.add("V-TST-001", f"active {c.get('priority')} criterion {c.get('id')} has no mapped required test "
                               "and no waiver", c.get("id", ""))

    # ---------- V-WVR ----------
    for w in cat.entries("waivers.toml", "waiver"):
        need = ("waiver_id", "ac_id", "reason_not_automatable", "automated_part_test_ids", "human_review",
                "approved_by", "approval_ref", "expires")
        miss = [k for k in need if not w.get(k)]
        if miss:
            r.add("V-WVR-001", f"waiver {w.get('waiver_id', '?')} missing {', '.join(miss)}", w.get("waiver_id", ""))
        elif w.get("approved_by") not in approvers:
            r.add("V-WVR-001", f"waiver {w.get('waiver_id')} approver {w.get('approved_by')!r} is not a listed human",
                  w.get("waiver_id", ""))

    # ---------- V-QUA ----------
    for q in cat.entries("quarantine.toml", "quarantine"):
        qid = q.get("id", "?")
        need = ("owner", "issue", "reason", "root_cause", "expiry", "approved_by", "affected_ac",
                "compensating_verification")
        miss = [k for k in need if not q.get(k)]
        if miss:
            r.add("V-QUA-001", f"quarantine {qid} missing {', '.join(miss)}", qid)
            continue
        appr = str(q.get("approved_by"))
        if appr not in approvers or appr == q.get("owner") or appr.lower() in agents:
            r.add("V-QUA-003", f"quarantine {qid} approver {appr!r} is not a listed human, is the owner, or is an agent", qid)
        try:
            exp = dt.date.fromisoformat(str(q.get("expiry")))
        except ValueError:
            r.add("V-QUA-001", f"quarantine {qid} expiry is not an ISO date", qid)
            continue
        if exp < today:
            r.add("V-QUA-002", f"quarantine {qid} expired on {exp}", qid)
        created = q.get("created")
        if created:
            try:
                if (exp - dt.date.fromisoformat(str(created))).days > QUARANTINE_MAX_DAYS:
                    r.add("V-QUA-005", f"quarantine {qid} lasts more than {QUARANTINE_MAX_DAYS} days", qid)
            except ValueError:
                r.add("V-QUA-001", f"quarantine {qid} created is not an ISO date", qid)

    # ---------- approvals ledger sanity ----------
    for a in cat.entries("approvals.toml", "approval"):
        by = str(a.get("approved_by", ""))
        if by not in approvers or by.lower() in agents:
            r.add("V-SPC-003", f"approval {a.get('id', '?')} approved_by {by!r} is not a human approver listed at the base",
                  a.get("id", ""))
        if not _decision_ok(a):
            r.add("V-SPC-003", f"approval {a.get('id', '?')} decision_log_ref {a.get('decision_log_ref')!r} is not an "
                               "accepted decision (ACCEPTED at the base and in project/DECISION_LOG.md)", a.get("id", ""))
        if a.get("type") == "xcode_setting":
            # GATE-OD-001: names code, file and sha256 of the flagged object instead of old/new values.
            if not (a.get("code") and a.get("file") and a.get("sha256")):
                r.add("V-SPC-004", f"approval {a.get('id', '?')} (xcode_setting) needs code, file and sha256; "
                                   "it approves nothing", a.get("id", ""))
            continue
        a_old, a_new = _approval_values(a)
        if a_old is None or a_new is None:
            r.add("V-SPC-004", f"approval {a.get('id', '?')} does not name the exact old and new values "
                               "(old/new or old_sha256/new_sha256); it approves nothing", a.get("id", ""))

    # ---------- V-FIX ----------
    fixtures = {f.get("id"): f for f in cat.entries("fixtures.toml", "fixture")}
    for fid, f in fixtures.items():
        p = f.get("path")
        if not p or not (repo / p).exists():
            r.add("V-FIX-001", f"fixture {fid} path {p!r} missing", fid or "")
            continue
        want = f.get("sha256")
        if (repo / p).is_dir():
            r.add("V-FIX-001", f"fixture {fid} path {p!r} is a directory; list each file with its sha256", fid or "")
            continue
        if not want:
            r.add("V-FIX-002", f"fixture {fid} has no sha256", fid or "")
        elif (repo / p).is_file():
            from catalog import file_sha256
            if file_sha256(repo / p) != want:
                r.add("V-FIX-001", f"fixture {fid} hash mismatch", fid or "")
    # Reverse check (M0-09R G-9): every file under Tests/Fixtures must be catalogued, except the
    # gate's own self-test fixtures (Tests/Fixtures/Spec), which are generated by
    # Tests/Gate and protected by CODEOWNERS.
    listed = {str(f.get("path")) for f in fixtures.values()}
    fx_root = repo / "Tests" / "Fixtures"
    if fx_root.is_dir():
        for fp in sorted(fx_root.rglob("*")):
            if not fp.is_file():
                continue
            rel = fp.relative_to(repo).as_posix()
            if rel.startswith("Tests/Fixtures/Spec/"):
                continue
            if rel not in listed and not any(rel.startswith(x.rstrip("/") + "/") for x in listed):
                r.add("V-FIX-003", f"{rel} is under Tests/Fixtures but not listed in spec/fixtures.toml", rel)
    # Fixture references must resolve for tests and for `active` criteria. A `planned`
    # criterion's fixture list is itself a plan (M0-18 builds the corpus); it becomes
    # binding when the criterion is activated (lead clarification, see QUALITY_GATE_NOTES).
    for e in [c for c in crits if c.get("status") == "active"] + tests:
        for fid in e.get("fixtures") or []:
            if fid not in fixtures:
                r.add("V-FIX-001", f"{e.get('id') or e.get('test_id')} references unknown fixture {fid}",
                      e.get("id") or e.get("test_id") or "")

    # ---------- counts / coverage ----------
    total = [c for c in crits if c.get("status") != "retired"]
    r.counts = {
        "requirements": len(reqs),
        "criteria": len(total),
        "criteria_active": sum(1 for c in total if c.get("status") == "active"),
        "criteria_planned": sum(1 for c in total if c.get("status") == "planned"),
        "prose_criteria": len(prose),
        "tests": len(tests),
        "prd_tagged_bullets": len(prd_tagged_lines(repo)),
    }
    with_tests = [c.get("id") for c in total if c.get("id") in required_cover]
    r.coverage = {
        "ac_total": len(total),
        "ac_with_required_tests": len(with_tests),
        "unmapped": sorted(c.get("id") for c in total if c.get("id") not in required_cover),
    }
    return r
