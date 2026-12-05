# Architecture Spike Playbook

## Purpose

Use short, disposable prototypes to answer high-risk questions before the technology becomes embedded in the product. A spike is research code; it is not production code and cannot weaken acceptance criteria.

## Standard spike report

Every spike contains the decision ID, question/context, options, source versions/links, test machine/OS/toolchain, exact steps, results/evidence, performance measurements, accessibility/security/license findings, failure cases, recommendation, remaining uncertainty and ADR draft.

## Evaluation scorecard

Score each candidate 1–5 with evidence and confidence.

| Dimension | Weight | What to inspect |
|---|---:|---|
| User workflow correctness | 25% | Supports actual product tasks without workarounds |
| Native Mac integration | 20% | Keyboard, focus, menus, pasteboard, accessibility, windows |
| Data correctness/portability | 20% | Round-trip, source preservation, file compatibility |
| Reliability/security | 15% | Failure behavior, sandbox, untrusted input, process boundary |
| Performance | 10% | Latency, memory, large files and rendering |
| Maintainability/ecosystem | 10% | License, releases, tests, community, replacement cost |

A numerical score supports discussion; it does not automatically select the highest-scoring option. A P0 failure in data correctness or security is disqualifying.

## Spike environment

- Use synthetic or public-domain fixtures.
- Do not place spike artifacts inside a real user workspace.
- Store temporary work outside source repositories or in a clearly disposable spike directory.
- Pin dependency versions.
- Commit only approved fixtures, reports and final ADRs.
- Do not copy prototype code into production without separate review.

## Required spikes

### 1. Native shell
Test launch, multi-window, menus, shortcuts, sidebar, inspector, resizing, full-screen, focus, VoiceOver and system appearance.

### 2. Markdown round-trip
Test exact source preservation and minimal edits. Retain original bytes/source spans. Include malformed, extended and Unicode content.

### 3. Rich editor
Compare native and embedded structured editors on a common task script. Include native integration, accessibility, undo, source diffs and external-change conflicts.

### 4. Mermaid
Pin a renderer. Test security configuration, GitHub compatibility, source errors, one flowchart edit and serializer round-trip. Verify unsupported source is untouched.

### 5. SVG
Run an adversarial SVG corpus through import, preview, editing and export. Ensure no script/event execution, uncontrolled network fetch or silent destruction of unknown content.

### 6. Terminal
Connect candidate emulator to a genuine PTY. Test interactive shell, alternate screen, resize, Unicode, cursor control, keyboard input, process signals, multiple sessions and fake TUI. Include a process that externally edits an open document.

### 7. Workspace I/O
Exercise save with external edits, app crash at every save phase, full disk, permission failures, network/external volumes and simultaneous writers. Record actual guarantees by filesystem.

### 8. AI operation contract
Use mocked model responses to create structured operations. Validate malformed JSON, wrong target IDs, stale version, oversized changes, unsafe links and prompt-injection content. Prove review and rollback.

## Decision closure

A spike closes only when required scenarios are executed, results/limitations are documented, a recommendation is made, ADR is approved or explicitly deferred, and follow-up acceptance tests/backlog tasks are created.
