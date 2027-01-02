// Words for VoiceOver (A11Y-1, AC-UX-002, AC-UX-001, FR-WS-008, AC-WORK-009). Pure label builders: each state of a
// sidebar row gives the same words in a fixed order, a long or Tamil name is kept whole, and no state gives an empty
// label. The Git mark is never the only signal: its meaning is spoken in words, and a folder with changes inside says so.
import Foundation

enum AccessibilityText {
    enum RowKind: Sendable, Equatable { case file, folder }

    /// The label of a sidebar row: name, kind, (folders: open or closed), then what is wrong or changed.
    /// Order: name, kind, open or closed, can't be read, Git words, unsaved changes.
    static func sidebarRow(name: String, kind: RowKind, isOpen: Bool = false, isUnreadable: Bool = false,
                           mark: GitMarkIndex.Mark? = nil, folderHasChanges: Bool = false, isEdited: Bool = false) -> String {
        var parts = [name.isEmpty ? "Unnamed" : name]
        switch kind {
        case .file: parts.append("file")
        case .folder: parts.append("folder")
            parts.append(isOpen ? "open" : "closed")
        }
        if isUnreadable { parts.append("can\u{2019}t be read") }
        if kind == .file, let mark { parts.append(words(for: mark)) }
        if kind == .folder, folderHasChanges { parts.append("has changes in Git") }
        if isEdited { parts.append("unsaved changes") }
        return parts.joined(separator: ", ")
    }

    /// What a Git mark means, in words (never the letter).
    static func words(for mark: GitMarkIndex.Mark) -> String {
        switch mark {
        case .modified: return "changed in Git"
        case .added: return "added in Git"
        case .untracked: return "new, not yet in Git"
        case .deleted: return "deleted in Git"
        case .renamed: return "renamed in Git"
        case .conflicted: return "has a merge conflict"
        }
    }

    /// The status bar's file format, for example "UTF-8, LF", with the line ending spelled out.
    static func fileFormat(_ format: String) -> String {
        format.split(separator: ",", omittingEmptySubsequences: true).map { piece -> String in
            let text = piece.trimmingCharacters(in: .whitespaces)
            switch text {
            case "LF": return "line ending line feed"
            case "CRLF": return "line ending carriage return and line feed"
            case "CR": return "line ending carriage return"
            default: return text
            }
        }.joined(separator: ", ")
    }
}
