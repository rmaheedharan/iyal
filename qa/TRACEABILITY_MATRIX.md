# Requirement Traceability Matrix

| Requirement area | PRD | UX spec | Architecture | Acceptance |
|---|---|---|---|---|
| Native macOS shell | FR workspace | UX-03 | ADR-001 | First-use, visual QA |
| WYSIWYG Markdown | FR editor | UX-04 | ADR-002 | Document editing |
| Source preservation | NFR integrity | UX-04 | ADR-002 | Unsupported syntax tests |
| Mermaid visual editing | FR diagrams | UX-07 | Architecture diagram | Mermaid tests |
| SVG safety/editing | FR diagrams | UX-07 / SVG screen pending | Architecture diagram | SVG tests |
| AI provider abstraction | FR AI | UX-09 | ADR-003 | AI tests |
| AI review/undo | FR AI | UX-10 | Change-set service | AI tests |
| Local-first | Goals/NFR | UX-01/03 | Persistence | Workspace tests |
| Git compatibility | FR workspace/export | UX-03 | Git service | Git tests |
| Accessibility | NFR accessibility | UX spec | Platform layer | Accessibility tests |

Update this matrix whenever requirements or screen specifications change.


## Workspace cleanliness / state isolation

| Requirement | Acceptance criteria | Test suite |
|---|---|---|
| No app-owned files in repositories | AC-WORK-008, AC-WORK-009, AC-WORK-014 | Workspace cleanliness integration suite |
| External app state storage | AC-WORK-010, AC-WORK-011 | Storage contract and cache rebuild suite |
| Relocation without marker files | AC-WORK-012 | Workspace relocation suite |
| Crash-safe clean saves | AC-WORK-013 | Save fault-injection suite |
| App lifecycle independent of user content | AC-WORK-015 | Upgrade/reinstall/cache purge suite |
