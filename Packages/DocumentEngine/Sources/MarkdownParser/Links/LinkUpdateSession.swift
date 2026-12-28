// FR-DOC-008, AC-WORK-007 (FILEOPS-LINKS-002): the three steps the owner chose for a rename or move.
//   1. `prepare`: read the Markdown documents of the workspace and plan the link changes (nothing is written).
//   2. The person looks at `preview` (document, line, old and new link, links left alone, documents not read).
//   3. `commit` writes the documents and the moves as one step; `undo` puts everything back.
// If the person says no, nothing here is called again: the caller just does the rename or move itself.
//
// Which documents are read: ordinary Markdown files (`.md`, `.markdown`) below the workspace folder, not below hidden
// folders (a name that starts with "."), not symbolic links. Files over `maxDocumentBytes` are not read and are named
// in the preview. More than `maxDocuments` files stops the plan with an error.

import Foundation

public enum LinkUpdateError: Error, Sendable, Equatable {
    /// The workspace folder cannot be read.
    case workspaceUnreadable(String)
    /// More Markdown files than `LinkUpdateSession.maxDocuments`.
    case tooManyDocuments(Int)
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
    /// Documents that were too big to read.
    public let notRead: [String]
    /// HTML links (`href`, `src`) that are not checked.
    public let unseenLinkCount: Int
    public var isEmpty: Bool { changes.isEmpty }
}

public struct LinkUpdateSession {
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
            notRead: (plan.skippedDocuments + skippedBySize).sorted(), unseenLinkCount: plan.unseenLinkCount)
    }
    let skippedBySize: [String]

    /// Reads the documents and plans. Writes nothing.
    public static func prepare(root givenRoot: String, moves: [LinkMove], isCancelled: () -> Bool = { false },
                               fileSystem fs: RewriteFileSystem = PosixRewriteFileSystem()) throws -> LinkUpdateSession {
        guard let root = fs.realPath(givenRoot), fs.info(root).kind == .directory else { throw LinkUpdateError.workspaceUnreadable(givenRoot) }
        var documents: [String: [UInt8]] = [:]
        var big: [String] = []
        var count = 0
        var stack: [(path: String, depth: Int)] = [("", 0)]
        while let (dir, depth) = stack.popLast() {
            if isCancelled() { throw LinkRewriteError.cancelled }
            for name in fs.listDirectory(dir.isEmpty ? root : root + "/" + dir).sorted() where !name.hasPrefix(".") {
                let rel = dir.isEmpty ? name : dir + "/" + name
                let info = fs.info(root + "/" + rel)
                switch info.kind {
                case .directory:
                    if depth < maxDepth { stack.append((rel, depth + 1)) }
                case .file:
                    let lower = name.lowercased()
                    guard lower.hasSuffix(".md") || lower.hasSuffix(".markdown") else { continue }
                    count += 1
                    if count > maxDocuments { throw LinkUpdateError.tooManyDocuments(count) }
                    guard let bytes = try? fs.read(root + "/" + rel) else { big.append(rel); continue }
                    if bytes.count > maxDocumentBytes { big.append(rel); continue }
                    documents[rel] = bytes
                default:
                    continue
                }
            }
        }
        let plan = try LinkRewrite.plan(moves: moves, documents: documents, isCancelled: isCancelled)
        let result = try LinkRewrite.apply(plan, to: documents)
        return LinkUpdateSession(root: root, moves: moves, plan: plan, result: result, skippedBySize: big)
    }

    /// Writes the changed documents and does the moves, as one step. `backupDirectory` is in application storage.
    public func commit(backupDirectory: String, isBeingEdited: (String) -> Bool,
                       fileSystem fs: RewriteFileSystem = PosixRewriteFileSystem()) throws -> LinkRewriteReceipt {
        try LinkRewriteWriter.commit(result, moves: moves, root: root, backupDirectory: backupDirectory, isBeingEdited: isBeingEdited, fileSystem: fs)
    }

    /// One undo for the whole step.
    public static func undo(_ receipt: LinkRewriteReceipt, isBeingEdited: (String) -> Bool,
                            fileSystem fs: RewriteFileSystem = PosixRewriteFileSystem()) throws {
        try LinkRewriteWriter.undo(receipt, isBeingEdited: isBeingEdited, fileSystem: fs)
    }
}
