# Product Handoff v0.6

## Added

- Named autonomous product team: Arul, Kaviya, Nila, Aravind, Karthik, Vignesh, Yazhini and Iniya.
- Project-level Claude Code agent definitions in `.claude/agents/`.
- Project-scoped setting enabling the experimental Agent Teams feature.
- Team charter with role responsibilities, decision rights, collaboration and autonomy boundaries.
- Start-team prompt requiring the seven exact named teammates.
- Durable team board, decision log and session handoff to preserve work across sessions.
- Review independence and acceptance test sign-off rules.
- Team governance engineering acceptance criteria.

## Important limitation

Claude Code Agent Teams are session-scoped and experimental. The project preserves reusable role definitions and durable task state, but the live team must be reconstructed when a new interactive Claude Code session starts. The team does not continue working after the session ends.
