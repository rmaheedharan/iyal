# Product Handoff v0.9

## Added

- GitHub-hosted macOS Actions runners as the primary automated Mac build/test environment.
- Three-environment operating model: Claude Cloud, GitHub macOS runners, personal Mac on demand.
- Current runner-label selection guidance and explicit runner/toolchain decision records.
- macOS CI workflow template with least-privilege permissions, commit metadata, Xcode test execution and result artifacts.
- Required status-check, branch-protection, artifact retention, timeout and concurrency policies.
- GitHub Actions usage/cost controls.
- New engineering acceptance IDs ENG-GHA-001 through ENG-GHA-008.
- Personal Mac now reserved for validation that hosted CI cannot perform.

## Important implementation note

The Xcode project and scheme do not yet exist at handoff time. The workflow is therefore supplied as a template, not an active `.github/workflows` file. M0 must adapt, run and verify it against the actual Xcode project before enabling it as a required branch-protection check.
