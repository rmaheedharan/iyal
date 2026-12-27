// NEXT-02 (FR-AI-006; AC-AI-012): what an agent tool may touch. Pure checks on a request that is already described
// as data (tool name, absolute target path, whether it destroys something). The caller resolves symbolic links
// before it asks: a path that is only a spelling of another place is not trusted here.
//
// Rules: a tool works only inside a folder it was granted; a path with `..` or `.` parts, or a relative path, is
// refused; a destructive step (delete, overwrite, move out) always needs the person's approval of that very step,
// also inside a granted folder. Instructions that come from document text are data and never grant anything
// (AC-AI-013): this type has no way to read one.
import Foundation

public struct ToolGrant: Sendable, Equatable {
    public let tool: String
    /// Absolute folder path. The tool may work in it and below it.
    public let folder: String
    public init(tool: String, folder: String) { self.tool = tool; self.folder = folder }
}

public struct ToolRequest: Sendable, Equatable {
    public let tool: String
    public let path: String
    public let destructive: Bool
    public init(tool: String, path: String, destructive: Bool) { self.tool = tool; self.path = path; self.destructive = destructive }
}

public enum ToolDecision: Sendable, Equatable {
    case allow
    /// The person must approve this step. `approve` in `ToolPolicy.check` is the answer to that question.
    case needsApproval(reason: String)
    case deny(reason: String)
}

public enum ToolPolicy {
    /// `approved` is true only when the person approved this exact step just now.
    public static func check(_ request: ToolRequest, grants: [ToolGrant], approved: Bool = false) -> ToolDecision {
        guard let target = components(of: request.path) else { return .deny(reason: "The path is not an absolute path without . or .. parts.") }
        let granted = grants.contains { grant in
            guard grant.tool == request.tool, let folder = components(of: grant.folder) else { return false }
            return target.count >= folder.count && Array(target.prefix(folder.count)) == folder
        }
        guard granted else { return .deny(reason: "The tool \(request.tool) has no permission for this folder.") }
        if request.destructive { return approved ? .allow : .needsApproval(reason: "This step deletes or overwrites something.") }
        return .allow
    }

    /// The parts of an absolute path, in one Unicode form, or nil when the path is not clean.
    static func components(of path: String) -> [String]? {
        guard path.hasPrefix("/"), !path.contains("\0") else { return nil }
        let parts = path.precomposedStringWithCanonicalMapping.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
        if parts.contains(".") || parts.contains("..") { return nil }
        return parts
    }
}
