# GitHub macOS Runner Policy

- GitHub-hosted macOS Actions runners are the primary automated Mac build/test service.
- Required PR workflows must run on a pinned macOS runner label and produce a result bundle/log artifact.
- Default candidate runner is `macos-26` (Apple Silicon); OS/Intel compatibility matrix is selected only after the deployment target and architecture support ADRs are accepted.
- Use `execution/github-actions/MACOS_CI_WORKFLOW_TEMPLATE.yml` as a starting point only. It must be tested with the actual project/scheme before activation.
- GitHub Actions workflow status and artifacts are the durable queue/evidence for hosted runner tasks; do not duplicate these in the personal Mac queue.
- Personal Mac queue `MAC_RUNNER_QUEUE.md` is only for checks that hosted runners cannot perform.
- The cloud team must monitor required check status and attach results to the relevant task/PR.
- The workflow must run least-privilege, without signing/API secrets in routine PR jobs.
- Cost and workflow frequency must follow `execution/GITHUB_MACOS_RUNNER_STRATEGY.md`.
