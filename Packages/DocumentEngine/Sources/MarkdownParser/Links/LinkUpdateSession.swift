// FR-DOC-008, AC-WORK-007 (FILEOPS-LINKS-002): the three steps the owner chose for a rename or move.
//   1. `prepare`: read the Markdown documents of the workspace and plan the link changes (nothing is written).
//   2. The person looks at `preview` (document, line, old and new link, links left alone, documents not read).
//   3. `commit` writes the documents and the moves as one step; `undo` puts everything back.
// If the person says no, nothing here is called again: the caller just does the rename or move itself.
//
// Which documents are read: ordinary Markdown files (`.md`, `.markdown`) below the workspace folder, not below hidden
// folders (a name that starts with "."), not symbolic links. A folder that cannot be listed, a folder deeper than
// `maxDepth`, a file over `maxDocumentBytes` and a file that cannot be read are NOT checked, and each is named in the
// preview (`notChecked`) with its reason; the sheet must show them. The size of a file is checked before it is read,
// and the bytes of all files together are capped (`LinkRewrite.maxTotalBytes`). More than `maxDocuments` files stops
// the plan with an error.

import Foundation

public enum LinkUpdateError: Error, Sendable, Equatable {
    /// The workspace folder cannot be read.
    case workspaceUnreadable(String)
    /// More Markdown files than `LinkUpdateSession.maxDocuments`.
    case tooManyDocuments(Int)
}

/// A folder or file that was not checked, with the reason. The preview must show these, so that the person knows
/// that some links were not looked at.
public struct LinkUpdateNotChecked: Sendable, Equatable {
    public enum Reason: String, Sendable, Equatable { case folderUnreadable, folderTooDeep, fileUnreadable, fileTooBig }
    public let path: String
    public let reason: Reason
}

/// What the preview sheet shows. Plain values, no file paths other than workspace paths.
public struct LinkUpdatePreview: Sendable, Equatable {
    public struct Line: Sendable, Equatable {
        public let document: String
        public let line: Int
        public let oldDestination: String
        public let newDestination: String
    }
    /// In document order, then line order.
    public let changes: [Line]
    public let changedDocuments: [String]
    /// Links left alone and why, and how many there are in all.
    public let notChanged: [UnchangedLink]
    public let notChangedCount: Int
    /// Folders and files that were not checked (unreadable, too deep, too big). Never empty by accident: when this
    /// is not empty the preview is not complete.
    public let notChecked: [LinkUpdateNotChecked]
    /// Documents too big for the link scanner itself (from the plan).
    public let notRead: [String]
    /// HTML links (`href`, `src`) that are not checked.
    public let unseenLinkCount: Int
    public var isEmpty: Bool { changes.isEmpty }
}

public struct LinkUpdateSession: Sendable {
    public static let maxDocuments = 50_000
    public static let maxDocumentBytes = 16 * 1024 * 1024
    public static let maxDepth = 64

    public let root: String
    public let moves: [LinkMove]
    public let plan: LinkRewritePlan
    let result: LinkRewriteResult

    public var preview: LinkUpdatePreview {
        LinkUpdatePreview(
            changes: plan.edits.map { .init(document: $0.document, line: $0.line, oldDestination: $0.oldDestination, newDestination: $0.newDestination) },
            changedDocuments: plan.changedDocuments,
            notChanged: plan.notChanged, notChangedCount: plan.notChangedCount,
            notChecked: notChecked, notRead: plan.skippedDocuments.sorted(), unseenLinkCount: plan.unseenLinkCount)
    }
    let notChecked: [LinkUpdateNotChecked]
    /// Every document that was read, to answer "is anything inside this folder open?" for a folder move.
    let documentPaths: [String]

    /// Reads the documents and plans. Writes nothing.
    public static func prepare(root givenRoot: String, moves: [LinkMove], isCancelled: () -> Bool = { false },
                               fileSystem fs: RewriteFileSystem = PosixRewriteFileSystem()) throws -> LinkUpdateSession {
        guard let root = fs.realPath(givenRoot), fs.info(root).kind == .directory else { throw LinkUpdateError.workspaceUnreadable(givenRoot) }
        var documents: [String: [UInt8]] = [:]
        var problems: [LinkUpdateNotChecked] = []
        var count = 0
        var totalBytes: Int64 = 0
        var stack: [(path: String, depth: Int)] = [("", 0)]
        while let (dir, depth) = stack.popLast() {
            if isCancelled() { throw LinkRewriteError.cancelled }
            let names: [String]
            do { names = try fs.listDirectoryChecked(dir.isEmpty ? root : root + "/" + dir) }
            catch { problems.append(.init(path: dir.isEmpty ? "." : dir, reason: .folderUnreadable)); continue }
            for name in names.sorted() where !name.hasPrefix(".") {
                if isCancelled() { throw LinkRewriteError.cancelled }
                let rel = dir.isEmpty ? name : dir + "/" + name
                let info = fs.info(root + "/" + rel)
                switch info.kind {
                case .directory:
                    if depth < maxDepth { stack.append((rel, depth + 1)) } else { problems.append(.init(path: rel, reason: .folderTooDeep)) }
                case .file:
                    let lower = name.lowercased()
                    guard lower.hasSuffix(".md") || lower.hasSuffix(".markdown") else { continue }
                    count += 1
                    if count > maxDocuments { throw LinkUpdateError.tooManyDocuments(count) }
                    // The size is checked before the file is read, and the total before it is added.
                    if info.size > Int64(maxDocumentBytes) { problems.append(.init(path: rel, reason: .fileTooBig)); continue }
                    if totalBytes + info.size > Int64(LinkRewrite.maxTotalBytes) { throw LinkRewriteError.tooMuchData }
                    guard let bytes = try? fs.read(root + "/" + rel) else { problems.append(.init(path: rel, reason: .fileUnreadable)); continue }
                    if bytes.count > maxDocumentBytes { problems.append(.init(path: rel, reason: .fileTooBig)); continue }
                    totalBytes += Int64(bytes.count)
                    if totalBytes > Int64(LinkRewrite.maxTotalBytes) { throw LinkRewriteError.tooMuchData }
                    documents[rel] = bytes
                default:
                    continue
                }
            }
        }
        let plan = try LinkRewrite.plan(moves: moves, documents: documents, isCancelled: isCancelled)
        let result = try LinkRewrite.apply(plan, to: documents)
        return LinkUpdateSession(root: root, moves: moves, plan: plan, result: result, notChecked: problems.sorted { $0.path < $1.path }, documentPaths: documents.keys.sorted())
    }

    /// Writes the changed documents and does the moves, as one step. `backupDirectory` is in application storage.
    /// `openFiles` are the workspace paths of every file open in a window (LINKS-UI-F2): an open file inside a moved folder
    /// makes the folder busy, also when the file was not read for the preview (too big, not readable, not Markdown).
    public func commit(backupDirectory: String, isBeingEdited: (String) -> Bool, openFiles: [String] = [],
                       fileSystem fs: RewriteFileSystem = PosixRewriteFileSystem()) throws -> LinkRewriteReceipt {
        // A document inside a moved folder counts as "being edited" for the folder itself.
        let folders = moves.map(\.from)
        let paths = documentPaths
        func busy(_ p: String) -> Bool {
            if isBeingEdited(p) { return true }
            guard folders.contains(p) else { return false }
            if openFiles.contains(where: { $0.hasPrefix(p + "/") }) { return true }
            return paths.contains { $0.hasPrefix(p + "/") && isBeingEdited($0) }
        }
        return try LinkRewriteWriter.commit(result, moves: moves, root: root, backupDirectory: backupDirectory, isBeingEdited: busy, fileSystem: fs)
    }

    /// One undo for the whole step. `openFiles` as in `commit`: an open file inside a moved item (at its place after the
    /// move) stops the undo before anything changes.
    public static func undo(_ receipt: LinkRewriteReceipt, isBeingEdited: (String) -> Bool, openFiles: [String] = [],
                            fileSystem fs: RewriteFileSystem = PosixRewriteFileSystem()) throws {
        try LinkRewriteWriter.undo(receipt, isBeingEdited: isBeingEdited, openFiles: openFiles, fileSystem: fs)
    }
}
