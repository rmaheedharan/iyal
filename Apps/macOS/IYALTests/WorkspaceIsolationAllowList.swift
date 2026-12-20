// Allow-list for the "nothing is written in your folder" check (M0-19, owner decision D-17, DR-K1).
// Owner of this file: Iniya. Karthik proposes changes; Yazhini co-approves. Keep it short.
//
// D-17: files and attributes that macOS creates by itself are not app-managed data for AC-WORK-008/009/014.
// An item on this list is accepted only when the same change also happens in the without-app run of the same
// scenario (see WorkspaceIsolationProbe.violations). Being on the list alone never makes a change pass.
// Anything not on this list always fails.

enum WorkspaceIsolationAllowList {
    /// Extended attribute names that macOS may add to a file by itself.
    /// - `com.apple.provenance`: added by the OS to files that a process creates (M0-04 section 4.4, verified on Mac).
    static let xattrNames: Set<String> = [
        "com.apple.provenance",
        // Approved by Iniya and Yazhini under D-17 (PR 29, head f1b5ecf; found in CI run 49642601211).
        // Reason: the App Sandbox (ON, XC-REAL-001) puts this mark on every file the sandboxed process writes;
        // it comes from the sandbox setting, not from the OS on its own and not from IYAL code. So with the
        // sandbox ON, every file IYAL saves gets a quarantine mark (content and Git are not changed).
        // Tied to the M0-11i sandbox spike (LSFileQuarantineEnabled / sandbox setting, D-06): if the spike turns
        // quarantine off, remove this item.
        "com.apple.quarantine",
    ]

    /// Entry names that macOS (Finder) may create by itself in any folder. The check never runs Finder, so today
    /// this is not expected; it is listed so the rule matches D-17.
    static let entryNames: Set<String> = [
        ".DS_Store",
    ]

    /// Entry names that macOS creates only at the root of a volume (the Trash, Spotlight, FSEvents, the system's
    /// replacement folder). M0-19-F4: accepted only directly in the workspace root, which can be a volume root;
    /// the same name in a subfolder is never made by the OS and always fails. The check never uses a volume root.
    static let rootOnlyEntryNames: Set<String> = [
        ".Trashes",
        ".Spotlight-V100",
        ".fseventsd",
        ".TemporaryItems",
    ]

    /// True when an entry at `path` (relative to the workspace root) has an allow-listed name for its place.
    /// The with-app / without-app rule still applies on top of this.
    static func allowsEntry(_ path: String) -> Bool {
        let name = path.split(separator: "/").last.map(String.init) ?? path
        if entryNames.contains(name) { return true }
        return rootOnlyEntryNames.contains(name) && !path.contains("/")
    }
}
