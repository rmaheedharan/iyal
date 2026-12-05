# UX-01: First Launch and Onboarding

## Purpose
Get a new user to a usable local workspace quickly while explaining file ownership and AI privacy without overwhelming them.

## Principles
- No account required for core local use.
- Do not force AI setup before the user can write.
- Use native macOS file and permission flows.
- Explain that documents are ordinary Markdown and assets, not locked into a proprietary format.

## Flow
1. Welcome: concise product promise and primary action.
2. Create or open workspace: native folder picker.
3. Explain workspace structure and local ownership.
4. Optional AI setup: choose later, local model if available, or bring a provider key.
5. Privacy choice: local-only / ask before remote transmission / configured cloud provider.
6. Create first document or open sample workspace.

## Required states
- First launch
- Existing workspace detected
- Folder access denied
- Unsupported or read-only folder
- AI unavailable
- Local model unavailable or not ready
- Provider credentials invalid
- User skips AI setup

## Acceptance criteria
- User can reach a blank document without configuring AI.
- Workspace selection uses native macOS interaction.
- AI data-sharing choice is explicit.
- No API key is stored in project files.
- User can change AI settings later.
