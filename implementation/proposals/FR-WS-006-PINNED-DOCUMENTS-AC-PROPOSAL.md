# Proposal: acceptance criterion for pinned documents (FR-WS-006)

Status: PROPOSED. Owner: Karthik (draft). Acceptance criteria change only with the owner's approval, so this is a draft text, not an edit of `spec/acceptance.toml`.

## Gap
FR-WS-006 says "Recent and pinned workspaces/documents". Recent workspaces are done (File > Open Recent). Pinned documents have no criterion, no UX contract and no code.

## Proposed criterion (new, next free number in the WORK domain)
**AC-WORK-0xx - Pinned documents.**
A user can pin and unpin a document of the open workspace. Pinned documents are listed first, in the order the user chose, and open with one action. A pin follows the file when the app renames or moves it. A pin whose file is gone is shown as missing and can be removed, and it never blocks or changes any file. Pins are stored in application-owned storage, not in the workspace.

## Rules this needs (all from existing invariants)
1. Nothing is written in the workspace (AC-WORK-009 stays true; no `.gitignore` rule).
2. Pins are kept per workspace, by the workspace's identity in application storage. A copy of the folder does not carry pins.
3. A rename or move done outside the app is not followed. The pin shows as missing (the same rule as the "linked from" lists: identify, never rewrite).
4. At most 50 pins per workspace; the 51st is refused with a short message.
5. A pin to a path outside the workspace, or through a symlink that leaves it, is refused (SYMLINK-001).

## Checks
- Linux: a pure pin list (add, remove, reorder, follow a rename, mark missing, limit, bad paths), and its file format round trip in a temporary folder that is not the workspace.
- Mac: a UI check that the list shows pinned documents first and opens one. Needs a UX contract from Nila first (where the list lives; Quick Open could show pinned documents first, with no new window).

## Questions for the owner
1. Approve the criterion text above (or change it)? **Recommended: approve.**
2. Pins first in Quick Open (no new screen) as the first UI? **Recommended: yes.** Sidebar section later, with the sidebar thread.
