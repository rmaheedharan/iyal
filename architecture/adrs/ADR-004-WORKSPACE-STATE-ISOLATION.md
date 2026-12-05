# ADR-004: Keep application-managed state outside workspaces

**Status:** Accepted  
**Date:** 2026-12-05  
**Decision owners:** Product and architecture  
**Scope:** All clients; macOS is the reference implementation

## Context

Users must be able to place a workspace inside any Git repository and use the application without adding application-specific entries to `.gitignore`. The product must not repeat the Obsidian-style problem of creating a hidden application directory in every vault/repository.

The workspace is user-owned content. Application indexes, caches, temporary files, UI state, provider configuration, session data, and other implementation details are application-owned state and must not be mixed into that content.

## Decision

**The application MUST NOT create a persistent application-managed directory, database, cache, index, settings file, lock file, log, or temporary working file inside a user workspace.** No `.appname`, `.cache`, `.tmp`, or similar application folder may be required or automatically created in a workspace.

The application stores its state in platform-appropriate locations outside the workspace:

| Data class | macOS location | Durability / recovery |
|---|---|---|
| Durable app preferences and workspace registry | `~/Library/Application Support/<bundle-id>/` (or the app's sandbox container equivalent) | Durable; backed up according to macOS/user policy |
| Workspace indexes, search indexes, thumbnails, derived metadata | `~/Library/Application Support/<bundle-id>/Workspaces/<workspace-key>/` | Rebuildable; never authoritative |
| Regenerable caches | `~/Library/Caches/<bundle-id>/` | Disposable; safe to purge |
| Temporary staging, previews, conversion scratch data | App-owned temporary directory under the app container / system temporary area | Ephemeral; cleaned on completion and at startup |
| Logs and diagnostics | `~/Library/Logs/<bundle-id>/` or platform logging facilities | Rotated; no document content or secrets by default |
| Provider credentials | macOS Keychain | Never stored in workspace files |
| User documents and assets | The workspace itself | Authoritative source of truth |

`<bundle-id>` is the real application bundle identifier selected before implementation; do not invent or hard-code a placeholder as a filesystem path in production.

## Workspace contents contract

The application may create or modify only user-requested content files and their explicitly requested assets in the workspace. Examples include `.md`, `.svg`, and image files. It must not create application metadata folders or files there.

- No hidden application directory.
- No project-local SQLite database.
- No search index or thumbnail cache.
- No workspace-local AI conversation history, prompt cache, or provider credentials.
- No persistent lock, recovery, autosave, or staging files.
- No terminal session logs or application logs.
- No automatic project configuration file.
- No application-specific `.gitignore` entry is required.
- Opening, editing, saving, closing, and reopening a workspace must leave no application-generated untracked files behind.

If a future feature genuinely requires portable project configuration, it must use an openly documented, human-readable, optional file format, be explicitly created/accepted by the user, and be justified by a separate ADR. It must never be a hidden prerequisite for using the project.

## Workspace identity and relocation

Application-side workspace records are keyed using a stable internal workspace identifier held outside the repository. The registry may use a normalized location plus filesystem identity and a content-independent fingerprint to help recognize moved workspaces. Do not write an identity marker into the repository.

If a workspace is moved or cloned and the registry cannot confidently identify it, ask the user to reopen or re-link it. Rebuild derived indexes as needed. Never alter repository contents to make identity resolution easier.

macOS security-scoped bookmarks, where required, are stored in the application support area, not in the workspace. Handle stale bookmarks by requesting access again.

## Temporary writes and crash safety

Saving must be crash-safe without leaving persistent application artifacts in the repository.

- Prefer platform-supported coordinated/atomic replacement APIs and validate their actual filesystem behavior.
- Any unavoidable same-directory swap artifact used internally by an atomic replacement operation is strictly transient, has a collision-resistant name, is removed on success and failure, and is cleaned during startup recovery. It must never become a durable app data store or require a `.gitignore` rule.
- The app must not leave a persistent backup, journal, autosave, or recovery file beside a document. Recovery data belongs in the external application support area.
- External modifications must be detected before replacement; never overwrite a newer external version silently.
- Test normal saves, forced termination at each save phase, disk-full errors, permission failures, and concurrent external writes on APFS and supported external/network filesystems. Document any filesystem-specific guarantees and limitations.
- Do not claim atomicity on filesystems where it has not been demonstrated.

## Data lifecycle

- Durable application state is versioned and migrated independently of workspace content.
- Derived data can be deleted and rebuilt without losing user documents.
- Cache eviction must never delete user-owned files.
- Uninstalling the application must not delete workspace content.
- Provide a user-visible command to clear derived data; it must not affect source documents or assets.
- Provide a documented export/backup path for app-only settings if useful, without bundling workspace content unexpectedly.

## Consequences

### Benefits
- Git repositories remain clean without user-maintained ignore rules.
- Workspace content stays portable and independent of the application.
- Cache corruption or app reinstall cannot corrupt source documents.
- Multiple tools can work on ordinary files without application-specific repository state.
- Future clients can implement the same contract using their own OS-standard app-data locations.

### Trade-offs
- Workspace indexes and app-specific preferences do not automatically travel with a Git clone.
- Workspace relocation may require re-linking and index rebuilding.
- External app state requires careful lifecycle, migration, backup, and privacy handling.
- Atomic save behavior must be tested carefully across filesystem types.

## Rejected alternatives

1. **Hidden metadata folder in every workspace:** rejected because it pollutes repositories and requires `.gitignore` maintenance.
2. **Project-local SQLite database:** rejected because it creates a non-portable app-managed artifact and complicates Git workflows.
3. **Ask users to add ignore rules:** rejected; cleanliness must be guaranteed by product architecture.
4. **Store all app state in a single global database without workspace isolation:** rejected because per-workspace cleanup, migration, indexing, and privacy boundaries become harder to reason about.

## Required validation

- A newly opened clean Git repository receives no app-created files merely by opening it.
- Creating, editing, diagramming, indexing, using AI, using terminal, closing, and reopening creates no persistent app-managed repository artifacts.
- `git status --porcelain` is empty after opening and after app-only operations when no user content was intentionally changed.
- Cache deletion and app restart do not affect documents.
- Workspace move/clone/relink works without writing marker files.
- Crash injection during save recovers safely and leaves no persistent temporary artifacts.
- Run these tests with Git repositories at paths containing spaces and Unicode, nested repositories, symlinked paths (with a defined policy), and external volumes.
