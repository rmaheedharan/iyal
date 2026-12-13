# AC to requirement crosswalk (M0-14, input for Iniya's spec/acceptance.toml)

Status: PROPOSED by Kaviya (PM). The authoritative AC to requirement link is `requirement_ids` in `spec/acceptance.toml` (Iniya). This table is a hand-off, not a second source of truth; delete or regenerate it once acceptance.toml exists. Requirement wording and AC wording are unchanged.

Scope: the 92 `AC-*` criteria in `acceptance/ACCEPTANCE_SPECIFICATION.md`. `ENG-*` criteria are engineering criteria and are not mapped here.

Mapping basis: every mapping is a judgement of the closest PRD (or UX/design) requirement. Rows marked `tentative` need Iniya's check.

| AC | Title | requirement_ids | Note |
|---|---|---|---|
| AC-WORK-001 | Create workspace | FR-WS-001 |  |
| AC-WORK-002 | Open existing workspace | FR-WS-001, FR-WS-002 |  |
| AC-WORK-003 | Native folder selection | FR-WS-001 |  |
| AC-WORK-004 | Offline core operation | QM-006 | QM-006 is a quality metric (unprioritised) |
| AC-WORK-005 | Relative asset references | PORT-004 |  |
| AC-WORK-006 | External modification detection | REL-003, TINT-002, TINT-003 |  |
| AC-WORK-007 | Safe file operations | FR-WS-003 |  |
| AC-DOC-001 | WYSIWYG editing | FR-DOC-001, QM-003 |  |
| AC-DOC-002 | Core formatting | FR-DOC-001 |  |
| AC-DOC-003 | Tables | FR-DOC-005, FR-EXP-002 |  |
| AC-DOC-004 | Images | FR-DOC-005, FR-DOC-007, PORT-004 |  |
| AC-DOC-005 | Undo and redo | FR-DOC-002 |  |
| AC-DOC-006 | Save and reopen | FR-DOC-003, FR-EXP-001, QM-004 |  |
| AC-DOC-007 | Unsupported syntax preservation | FR-DOC-004, REL-004 |  |
| AC-DOC-008 | Localized edits | FR-DOC-004, REL-004 |  |
| AC-DOC-009 | Keyboard editing | FR-DOC-002, A11Y-002 |  |
| AC-DOC-010 | Autosave and recovery | FR-WS-005, REL-002 |  |
| AC-DIAG-001 | Create flowchart visually | FR-DIAG-001, QM-002 |  |
| AC-DIAG-002 | Edit semantic properties | FR-DIAG-001 |  |
| AC-DIAG-003 | Serialize to standard Mermaid | FR-DIAG-002, PORT-002 |  |
| AC-DIAG-004 | GitHub compatibility | FR-DIAG-002, FR-EXP-002 |  |
| AC-DIAG-005 | Round-trip graph semantics | FR-DIAG-001, QM-004 |  |
| AC-DIAG-006 | Unsupported Mermaid preservation | FR-DIAG-003, REL-004 |  |
| AC-DIAG-007 | Diagram undo/redo | FR-DIAG-001 |  |
| AC-DIAG-008 | Accessibility alternative | A11Y-001, FR-DIAG-001 |  |
| AC-SVG-001 | Import and preview | FR-DIAG-005 |  |
| AC-SVG-002 | Safe rendering | SEC-005, SEC-006 |  |
| AC-SVG-003 | Basic visual editing | FR-DIAG-006 |  |
| AC-SVG-004 | Source preservation | FR-DIAG-006, REL-004 |  |
| AC-SVG-005 | Portable embedding | FR-DIAG-007, PORT-004 |  |
| AC-AI-001 | Provider configuration | FR-AI-001, SEC-001 |  |
| AC-AI-002 | Secure credentials | FR-AI-001, SEC-001, SEC-002 |  |
| AC-AI-003 | Context visibility | FR-AI-002 |  |
| AC-AI-004 | Local model availability | FR-AI-006, SEC-003 |  |
| AC-AI-005 | Local model fallback | FR-AI-006, SEC-003, SEC-004 |  |
| AC-AI-006 | Remote disclosure | FR-AI-005, SEC-004 |  |
| AC-AI-007 | Reviewable changes | FR-AI-004, QM-005 |  |
| AC-AI-008 | Reject proposal | FR-AI-004 |  |
| AC-AI-009 | Selective acceptance | FR-AI-004 |  |
| AC-AI-010 | Undo accepted change | FR-AI-004, QM-005 |  |
| AC-AI-011 | Invalid model output | FR-AI-003, SEC-005 |  |
| AC-AI-012 | Tool permissions | SEC-007 |  |
| AC-AI-013 | Untrusted content | SEC-005 |  |
| AC-IO-001 | Search | FR-WS-007 |  |
| AC-IO-002 | Stable Git diffs | QM-007 | QM-007 is a quality metric (unprioritised) |
| AC-IO-003 | No proprietary syntax | PORT-001, PORT-002, FR-EXP-002 |  |
| AC-IO-004 | PDF export | FR-EXP-003 |  |
| AC-IO-005 | DOCX export | FR-EXP-004 |  |
| AC-UX-001 | Keyboard operability | A11Y-002 |  |
| AC-UX-002 | VoiceOver semantics | A11Y-001 |  |
| AC-UX-003 | Focus management | A11Y-003 |  |
| AC-UX-004 | Appearance | A11Y-005 | partial: PRD A11Y-005 says contrast; Light/Dark is from the design system |
| AC-UX-005 | Reduced motion | A11Y-005 |  |
| AC-UX-006 | Window resizing | UXR-001 | UXR-001 is a UX-spec requirement, not PRD |
| AC-UX-007 | Visual consistency | UXR-002 | UXR-002 is a design-system requirement, not PRD |
| AC-NFR-001 | Main-thread responsiveness | PERF-002, PERF-004 |  |
| AC-NFR-002 | Large document behavior | PERF-002, PERF-005 |  |
| AC-NFR-003 | Large diagram behavior | PERF-003, PERF-005 |  |
| AC-NFR-004 | Crash safety | REL-001, REL-002, FR-WS-005 |  |
| AC-NFR-005 | Resource cleanup | PERF-002 | tentative: no PRD requirement covers resource cleanup; PERF-002 is the nearest |
| AC-SEC-001 | SVG sanitization | SEC-005, SEC-006 |  |
| AC-SEC-002 | Credential isolation | SEC-001, SEC-002 |  |
| AC-SEC-003 | Filesystem scope | SEC-007 |  |
| AC-SEC-004 | Remote transmission policy | SEC-004, FR-AI-005 |  |
| AC-SEC-005 | Dependency security | REL-GATE-001 | tentative: PRD has no dependency-scanning requirement; only the release-gate sentence (REL-GATE-001) is close. Candidate for a requirement gap |
| AC-REL-001 | Clean install | REL-GATE-001 | tentative: no PRD requirement for clean install; REL-GATE-001 only |
| AC-REL-002 | Upgrade | REL-005, REL-GATE-001 | REL-005 covers migrations; upgrade of credentials/settings not stated in PRD |
| AC-REL-003 | Rollback/recovery | REL-GATE-001 | tentative: no PRD requirement for update rollback |
| AC-REL-004 | Release evidence | REL-GATE-001 | tentative: release evidence is not stated in the PRD |
| AC-TERM-001 | Launch shell in workspace | FR-TERM-000, FR-TERM-001, FR-TERM-002, FR-TERM-003 |  |
| AC-TERM-002 | Launch in current folder | FR-TERM-009 |  |
| AC-TERM-003 | Interactive TUI support | FR-TERM-004 |  |
| AC-TERM-004 | Resize behavior | FR-TERM-004 |  |
| AC-TERM-005 | Multiple sessions | FR-TERM-005 |  |
| AC-TERM-006 | Hide and restore | FR-TERM-006 |  |
| AC-TERM-007 | Detach window | FR-TERM-012 |  |
| AC-TERM-008 | Launch profile | FR-TERM-008 |  |
| AC-TERM-009 | Command privilege disclosure | TSEC-001 |  |
| AC-TERM-010 | No implicit AI shell execution | TSEC-002, TSEC-003 |  |
| AC-TERM-011 | Credential isolation | TSEC-005 |  |
| AC-TERM-012 | No default session recording | TSEC-004 |  |
| AC-TERM-013 | External file changes | TINT-001, TINT-002, TINT-003, TINT-004 |  |
| AC-TERM-014 | Terminal lifecycle | FR-TERM-011, TSEC-008, FR-TERM-005 |  |
| AC-TERM-015 | Standard terminal interactions | FR-TERM-010 |  |
| AC-WORK-008 | No application directory in workspace | ISO-001, ISO-004 |  |
| AC-WORK-009 | App-only operations do not dirty Git | ISO-005 |  |
| AC-WORK-010 | External storage for app state | ISO-003 |  |
| AC-WORK-011 | Rebuildable derived state | ISO-006 |  |
| AC-WORK-012 | Workspace relocation and clone | ISO-007 |  |
| AC-WORK-013 | Crash-safe save cleanliness | ISO-008, ISO-009, REL-002 |  |
| AC-WORK-014 | No ignore-file dependency | ISO-002 |  |
| AC-WORK-015 | App lifecycle independence | ISO-004, ISO-006, PORT-001 |  |

## Requirements with no AC in this crosswalk (V-REQ-001 candidates)

| Requirement | Priority | Title |
|---|---|---|
| FR-WS-004 | P0 | Open multiple documents in tabs or an equivalent native-feeling model |
| FR-WS-006 | P1 | Recent and pinned workspaces/documents |
| FR-WS-008 | P1 | Git status visibility and basic commit workflow |
| FR-WS-009 | P2 | Advanced Git branching, merge conflict UX, remote integrations |
| FR-DOC-006 | P1 | Document outline and section navigation |
| FR-DOC-008 | P1 | Internal document links and cross-references |
| FR-DOC-009 | P2 | Templates, reusable snippets, advanced references and publishing features |
| FR-DIAG-004 | P1 | Sequence diagrams, ER diagrams, state diagrams, class diagrams, and mind maps... |
| FR-DIAG-008 | P2 | Advanced paths, boolean operations, gradients, symbols, reusable components, and... |
| FR-AI-007 | P1 | Agent and skill registry |
| FR-AI-008 | P1 | Generate document outlines, sections, and supported diagrams |
| FR-AI-009 | P1 | Review documents for clarity, consistency, and technical gaps |
| FR-AI-010 | P2 | MCP integrations, custom skills, multi-agent orchestration, and advanced research... |
| FR-EXP-005 | P1 | Compatibility diagnostics for unsupported syntax |
| FR-EXP-006 | P2 | Additional publishing targets |
| FR-TERM-007 | P0 | Clearly distinguish terminal commands/processes from built-in application AI agents |
| FR-TERM-013 | P2 | Configurable environment variables, startup commands, and workspace-specific profiles... |
| PERF-001 | unspecified | App launch and workspace opening should feel responsive on supported Mac hardware |
| A11Y-004 | unspecified | Dynamic Type/system text scaling where appropriate |
| A11Y-006 | unspecified | Do not encode meaning through color alone |
| PORT-003 | unspecified | Keep app-specific metadata outside user-facing Markdown unless the user explicitly... |
| TSEC-006 | unspecified | Workspace terminal profiles and startup scripts are executable content and must be... |
| TSEC-007 | unspecified | Do not silently modify shell startup files or global shell configuration |
| QM-001 | unspecified | First-time user can create and save a formatted document without reading documentation |
| QM-008 | unspecified | Accessibility and visual QA pass release gates |
