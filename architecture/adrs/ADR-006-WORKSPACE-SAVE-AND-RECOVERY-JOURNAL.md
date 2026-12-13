# ADR-006: Workspace save strategy and external recovery journal

- **Status:** Proposed. Evidence is partial. It needs SPK-WS-01…06, SPK-ISO-01 and human approval (TD-005).
- **Date:** 2026-12-06
- **Proposed by:** Arul, consolidating KS-05…KS-15 (Karthik), YZ-02/03/21/22 (Yazhini), VG-12/13 and M0-05b Q1/Q5 (Vignesh)

## Context
ADR-004 (accepted) forbids any persistent app-managed file in a workspace, including temporary working files. The common macOS save idioms violate that, transiently or persistently:
- `Data.write(.atomic)` was observed creating a visible `<file>.sb-*` sibling in the workspace directory (Karthik's probe, 2026-12-06).
- `NSDocument` autosave/versions, replacement directories, AppleDouble files and `.DS_Store` are further leak paths (YZ-02).

Recovery data, multi-file renames (AC-WORK-007) and AI change-set apply (AC-AI-010/011) each need crash-safe journaling. Two separate journals would diverge (Vignesh and Yazhini agree).

## Proposed decision
1. **Save path.**
   - Stage the new bytes in an app-owned directory on the **same volume** as the target, never in the workspace: the volume's `NSItemReplacementDirectory` for that volume, outside the workspace tree.
   - Then call `FileManager.replaceItemAt` or `renamex_np(RENAME_SWAP)` under `NSFileCoordinator`.
   - After a swap, fingerprint the displaced file. If an external write landed in the race window, restore it or raise a conflict, so no bytes are lost (Vignesh, M0-05b Q5).
   - Where the volume cannot provide an outside-workspace staging location, fall back to an in-place coordinated write with a pre-image held in the journal. Document the residual risk.
2. **Single journal.**
   - One write-ahead journal in `~/Library/Application Support/<bundle-id>/journal/`, owned by `WorkspaceAccess`, with file mode 0600.
   - It covers save transients, multi-file rename/move and AI change-set apply (preflight all hashes → commit in order → roll forward or back).
3. **Cleanup safety.**
   - Recovery cleanup deletes only entries recorded in the journal, by identity and content hash.
   - It never deletes by filename pattern in a workspace (YZ-03).
4. **No `NSDocument` autosave-in-place or versions** unless SPK-SHELL-01's negative control proves them clean.

## Open human inputs
- DR-K1: whether OS-attached xattrs such as `com.apple.provenance` count as app-managed state.
- HD-05 / VG-14: the autosave model.
- YZ Q11: the symlink policy.

## Validation
SPK-WS-01…06 and SPK-ISO-01/02 thresholds as in `implementation/TECHNICAL_SPIKE_PLAN.md`, in particular **zero workspace artifacts at any instant** on APFS, measured by an FSEvents ledger.
