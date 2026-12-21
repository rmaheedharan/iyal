# ADR-005: Distribution channel and sandbox trust boundary

- **Status:** Partly accepted. **Sandbox part: ACCEPTED** by the owner (SBX-OFF-001, 2026-12-19) and applied in M1-35 (`implementation/audit/M1-35-SANDBOX-OFF.md`): the direct-download build is not sandboxed, hardened runtime stays ON. It takes effect when the M1-35 PR, with its Yazhini and Vignesh reviews and the owner's approval, is merged. **Signing and notarization part: still Proposed**, because the owner has a free Apple account only (D-07b); test downloads stay ad-hoc signed under TESTBUILD-001 (follow-up M1-35-F5). TD-016 (updates) is still open.
- **Earlier status:** Proposed. A working assumption for spikes, not binding (TD-015, TD-016, D-item HD-07).
- **Date:** 2026-12-06
- **Proposed by:** Arul, consolidating AR-09/AR-10 (Aravind), UX-F39 (Nila), KS-16 (Karthik), YZ-25 and M0-06b Q2 (Yazhini), VG-15 (Vignesh)
- **Decides:** TD-015 (P0) and TD-016 (P1, a dependency of TD-015)

## Context
The product requires a real PTY-backed terminal that runs the user's login shell and arbitrary tools with the user's OS privileges (AC-TERM-001/003, Blueprint §3.8–9). Mac App Store distribution requires the App Sandbox, and processes spawned by a sandboxed app inherit the sandbox. In that case `~/.zshrc`, user tools on `PATH`, `git` over SSH and files outside the granted folders are unavailable to the shell. All four specialists who examined this independently reached the same conclusion. Vignesh (VG-15) notes that the bundle identifier and entitlements must be fixed before the Xcode project is created (E1-02).

## Options
1. **Mac App Store, sandboxed.** The terminal is crippled or must be removed. This conflicts with an approved P0 requirement.
2. **Developer ID, notarized, Hardened Runtime, not sandboxed.** The terminal works as specified, and the app has no OS-level file-scope backstop.
3. **Dual build:** a sandboxed store build without the terminal, plus a Developer ID build with it. This doubles the test matrix and creates a product-scope split.

## Proposed decision
**Option 2**, with these compensating controls. Each must be verified before M1:
- Hardened Runtime with **no** `disable-library-validation`, `allow-dyld-environment-variables` or `allow-unsigned-executable-memory` entitlements.
- No Full Disk Access request, ever.
- Workspace access goes only through `WorkspaceAccess`, which enforces the path-escape policy (YZ-13) in place of an OS backstop.
- Credentials use the data-protection Keychain with an access group. This needs the Apple Team ID, which is decision TD-022.
- PTY spawn rules (YZ-14): a scrubbed environment, no provider secrets, and close-on-exec on all app file descriptors (VG-11.5).
- Updates use a signed update channel to be chosen in TD-016 follow-up. Any third-party updater is a human dependency decision.

## Validation (SPK-SBX-01)
Build both a sandboxed and a hardened-runtime build. Run Karthik's probe suite (§10.8 of M0-04) and Aravind's gates (§6.7 of M0-03). This option is viable only if the login shell, `git`, `~/.zshrc`, the native workspace panel and ADR-004 cleanliness all pass.

## Consequences
- No Mac App Store presence for v1. This is a product and business decision for the human.
- The security posture relies on the app's own path enforcement and code-signing integrity, so the Yazhini review gate is mandatory.
- Notarization and signing need a protected CI environment; signing secrets are never in PR jobs (YZ-06, TD-021).
