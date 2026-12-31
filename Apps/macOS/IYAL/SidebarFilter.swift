// R5-11 Filter the sidebar by name (FR-WS-002, FR-WS-007; AC-WORK-002, AC-IO-001). The match is the Open Quickly match
// (`QuickOpenMatcher`: case, accents and width are ignored; the name beats the folder path; letters in order count). Only the
// rows on screen change: the folder, the file list and the open document are not touched. Pure.
import Foundation

extension Array where Element == WorkspaceNode {
    /// The rows that match `query`, keeping the tree order. A folder stays when something below it matches (with only the
    /// matching rows below it). An empty or blank query keeps everything.
    func filtered(by query: String) -> [WorkspaceNode] {
        guard !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return self }
        return compactMap { node in
            switch node.kind {
            case .accessNeeded:
                return nil
            case .file:
                guard let file = node.file, !QuickOpenMatcher.rank([file], query: query).isEmpty else { return nil }
                return node
            case .folder:
                let kept = (node.children ?? []).filtered(by: query)
                guard !kept.isEmpty else { return nil }
                var copy = node
                copy.children = kept
                return copy
            }
        }
    }
}
