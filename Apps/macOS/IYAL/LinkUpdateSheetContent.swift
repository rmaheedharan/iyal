// LINKS-UI (UXC-FILEOPS-01 section 8, L05 to L12): what the "Update links?" sheet says, built from the plan of a rename
// or move. Plain values only (no UI, no files), so the words and the counts are tested on Linux. The sheet view and the
// rename flow use it; the engine types are mapped to `LinkUpdateInput` in one small place (`LinkUpdateFlow`).
import Foundation

/// The facts of a link update plan that the sheet needs.
struct LinkUpdateInput: Equatable, Sendable {
    struct Change: Equatable, Sendable {
        let document: String
        let line: Int
        let oldLink: String
        let newLink: String
    }
    enum UnchangedReason: Equatable, Sendable { case indentedLine, oddEscape }
    struct Unchanged: Equatable, Sendable {
        let document: String
        let line: Int
        let link: String
        let reason: UnchangedReason
    }
    enum NotCheckedReason: Equatable, Sendable { case folderUnreadable, folderTooDeep, fileUnreadable, fileTooBig }
    struct NotChecked: Equatable, Sendable {
        let path: String
        let reason: NotCheckedReason
    }

    /// In document order, then line order.
    var changes: [Change] = []
    /// Links left alone, and how many there are in all (the list may be shorter).
    var unchanged: [Unchanged] = []
    var unchangedCount = 0
    var notChecked: [NotChecked] = []
    /// Documents too big for the link scanner itself (same words as a file that is too big).
    var notRead: [String] = []
    /// Links written as HTML, which are not checked.
    var unseenLinkCount = 0
}

struct LinkUpdateSheetContent: Equatable, Sendable {
    /// L08: at most this many change rows show.
    static let maxRows = 200
    /// L07: more documents than this start collapsed.
    static let openLimit = 5
    /// L07: a long link is cut in the middle after this many characters.
    static let linkLimit = 64

    struct Row: Equatable, Sendable, Identifiable {
        let id: Int
        let line: Int
        let oldLink: String
        let newLink: String
        /// What the screen shows (cut in the middle when long); the full links are in the fields above (tooltip, VoiceOver).
        let shownOld: String
        let shownNew: String
        /// VoiceOver (L20): "Line 12. Was ../a.md. Now ../b/a.md."
        let spoken: String
    }

    struct Group: Equatable, Sendable, Identifiable {
        var id: String { document }
        let document: String
        /// The folder part with its slash ("notes/"), dimmed on screen; empty for a document at the top.
        let folder: String
        let name: String
        let rows: [Row]
        let startsOpen: Bool
    }

    struct LeftAlone: Equatable, Sendable, Identifiable {
        let id: Int
        let document: String
        let line: Int
        let link: String
        let reason: String
    }

    struct Problem: Equatable, Sendable, Identifiable {
        var id: String { path }
        let path: String
        let reason: String
    }

    /// L02: false when nothing changes and nothing was left unchecked; the rename or move then runs at once.
    let showsSheet: Bool
    let title: String
    /// L05. Empty when there are no changes (only the warning of L11 shows).
    let message: String
    let groups: [Group]
    /// L08: "and N more changes in M documents." when rows were cut.
    let moreLine: String?
    /// L09.
    let leftAloneTitle: String?
    let leftAlone: [LeftAlone]
    /// L11: the yellow block and the paths with their reasons.
    let warning: String?
    let problems: [Problem]
    /// L12.
    let unseenLine: String?
    /// The true number of changes and documents (the text of L05 always uses these).
    let changeCount: Int
    let documentCount: Int

    static func make(_ input: LinkUpdateInput, itemName: String, itemCount: Int = 1) -> LinkUpdateSheetContent {
        let changeCount = input.changes.count
        var order: [String] = []
        var byDocument: [String: [LinkUpdateInput.Change]] = [:]
        for change in input.changes {
            if byDocument[change.document] == nil { order.append(change.document) }
            byDocument[change.document, default: []].append(change)
        }
        let documentCount = order.count

        // Rows are cut at `maxRows` in document order.
        var groups: [Group] = []
        var shown = 0
        var hiddenChanges = 0
        var hiddenDocuments = 0
        for document in order {
            let changes = byDocument[document] ?? []
            let room = max(0, maxRows - shown)
            let take = Array(changes.prefix(room))
            hiddenChanges += changes.count - take.count
            if take.count < changes.count { hiddenDocuments += 1 }
            guard !take.isEmpty else { continue }
            let rows = take.enumerated().map { index, change in
                Row(id: shown + index, line: change.line, oldLink: change.oldLink, newLink: change.newLink,
                    shownOld: shortened(change.oldLink), shownNew: shortened(change.newLink),
                    spoken: "Line \(change.line). Was \(change.oldLink). Now \(change.newLink).")
            }
            shown += take.count
            let (folder, name) = splitDocument(document)
            groups.append(Group(document: document, folder: folder, name: name, rows: rows, startsOpen: documentCount <= openLimit))
        }
        let moreLine: String? = hiddenChanges > 0
            ? "and \(hiddenChanges) more change\(hiddenChanges == 1 ? "" : "s") in \(hiddenDocuments) document\(hiddenDocuments == 1 ? "" : "s")."
            : nil

        let title = itemCount == 1 ? "Update links to \u{201C}\(itemName)\u{201D}?" : "Update links to \(itemCount) items?"
        let message = changeCount == 0 ? "" :
            "\(changeCount) link\(changeCount == 1 ? "" : "s") in \(documentCount) document\(documentCount == 1 ? "" : "s") "
            + "\(changeCount == 1 ? "points" : "point") to this. IYAL can update them now. You can undo this with one Undo."

        let left = input.unchanged.enumerated().map { index, item in
            LeftAlone(id: index, document: item.document, line: item.line, link: item.link, reason: leftAloneReason(item.reason))
        }
        let leftCount = max(input.unchangedCount, input.unchanged.count)
        let leftTitle: String? = leftCount > 0
            ? (leftCount == 1 ? "1 link will stay as it is." : "\(leftCount) links will stay as they are.") : nil

        var problems = input.notChecked.map { Problem(path: $0.path, reason: notCheckedReason($0.reason)) }
        problems += input.notRead.sorted().map { Problem(path: $0, reason: notCheckedReason(.fileTooBig)) }
        let warning: String? = problems.isEmpty ? nil
            : "IYAL could not check \(problems.count) item\(problems.count == 1 ? "" : "s"). Some links may not be updated."

        let unseen: String? = input.unseenLinkCount > 0
            ? (input.unseenLinkCount == 1 ? "1 link written as HTML is not checked." : "\(input.unseenLinkCount) links written as HTML are not checked.")
            : nil

        return LinkUpdateSheetContent(
            showsSheet: changeCount > 0 || !problems.isEmpty,
            title: title, message: message, groups: groups, moreLine: moreLine,
            leftAloneTitle: leftTitle, leftAlone: left, warning: warning, problems: problems, unseenLine: unseen,
            changeCount: changeCount, documentCount: documentCount)
    }

    static func leftAloneReason(_ reason: LinkUpdateInput.UnchangedReason) -> String {
        switch reason {
        case .indentedLine: return "It is in an indented block."
        case .oddEscape: return "It uses a special character form."
        }
    }

    static func notCheckedReason(_ reason: LinkUpdateInput.NotCheckedReason) -> String {
        switch reason {
        case .folderUnreadable: return "The folder can\u{2019}t be read."
        case .folderTooDeep: return "The folder is nested too deeply."
        case .fileUnreadable: return "The file can\u{2019}t be read."
        case .fileTooBig: return "The file is too big to check."
        }
    }

    /// "notes/a.md" gives ("notes/", "a.md").
    static func splitDocument(_ path: String) -> (folder: String, name: String) {
        guard let slash = path.lastIndex(of: "/") else { return ("", path) }
        return (String(path[...slash]), String(path[path.index(after: slash)...]))
    }

    /// A long link keeps its start and end and loses the middle ("../notes/…/file.md"). Counts characters, so a cut
    /// never splits a Tamil letter or an emoji.
    static func shortened(_ link: String, limit: Int = linkLimit) -> String {
        let characters = Array(link)
        guard characters.count > limit, limit >= 3 else { return link }
        let keep = limit - 1
        let head = keep / 2 + keep % 2
        let tail = keep / 2
        return String(characters[..<head]) + "\u{2026}" + String(characters[(characters.count - tail)...])
    }
}
