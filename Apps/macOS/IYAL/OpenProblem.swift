// M1-12f (UXC-SHELL-01 D07, D08, X17; FR-WS-002, AC-WORK-002): a file that cannot be opened is explained in the content area, not in a modal alert.
// The words say the reason class, what happened to the file ("The file was not changed."), and the buttons that make sense.
// Pure, so the tests run on Linux. Nothing here reads or writes a file.
import Foundation

struct OpenProblem: Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        case notUTF8          // D07
        case missing          // D08: the file is gone
        case noPermission     // D08
        case unreadable       // D08: any other read failure
        case linkOutside      // a link that leads out of the folder (never followed)
        case linkBroken       // a link whose target is missing
        case notAFile
    }

    let path: String          // the file's path in the workspace, as the sidebar shows it
    let kind: Kind

    var title: String { path.split(separator: "/").last.map(String.init) ?? path }

    var message: String {
        switch kind {
        case .notUTF8: return "This file isn\u{2019}t valid UTF-8 text, so IYAL won\u{2019}t open it as a document. The file was not changed."
        case .missing: return "The file no longer exists."
        case .noPermission: return "You don\u{2019}t have permission to read this file."
        case .unreadable: return "The file could not be read."
        case .linkOutside: return "This file is a link to a place outside the open folder, so IYAL does not open it. The file was not changed."
        case .linkBroken: return "This file is a link to a file that does not exist. The file was not changed."
        case .notAFile: return "This item is not an ordinary file, so IYAL does not open it."
        }
    }

    /// Try Again makes sense when the cause may go away (D08); not for a file that is not text or a link rule.
    var canTryAgain: Bool {
        switch kind {
        case .missing, .noPermission, .unreadable: return true
        case .notUTF8, .linkOutside, .linkBroken, .notAFile: return false
        }
    }

    /// Open with Default Application is offered for a file that exists but is not text IYAL can open (D07, D06).
    var canOpenWithDefaultApplication: Bool { kind == .notUTF8 }

    /// Reveal in Finder is not offered for a file that is gone.
    var canReveal: Bool { kind != .missing }

    static func kind(for error: Error) -> Kind {
        if let known = error as? WorkspaceFileError {
            switch known {
            case .notUTF8: return .notUTF8
            case .notAFile: return .notAFile
            case .linkOutsideWorkspace: return .linkOutside
            case .danglingLink: return .linkBroken
            case .readFailed(let reason): return kind(forReason: reason)
            default: return .unreadable
            }
        }
        return kind(forReason: WorkspaceFileError.reason(for: error))
    }

    private static func kind(forReason reason: String) -> Kind {
        let lower = reason.lowercased()
        if lower.contains("no longer exists") { return .missing }
        if lower.contains("permission") { return .noPermission }
        return .unreadable
    }
}
