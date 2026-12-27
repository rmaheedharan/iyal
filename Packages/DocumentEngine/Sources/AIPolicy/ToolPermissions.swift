// NEXT-02 (FR-AI-006; AC-AI-012): what an agent tool may touch. Pure checks on a request that is described as data
// (a tool definition, the real path of the target). Rules:
//   - A path is a `ResolvedPath`: absolute, clean (no `.` or `..` parts) and already resolved through symbolic links.
//     Only the code that talks to the file system makes one, from the real path of the item (realpath). A spelling of
//     a place that is not resolved cannot be passed in by mistake, because the type cannot be made from one.
//   - A tool works only inside a folder it was granted. A grant of the root folder, of the home folder or of a folder
//     above it is not made without the person's approval of that very grant.
//   - Whether a step is destructive comes from the tool's definition, never from the request or from the model.
//     A destructive step needs the person's approval of that exact step (`approvedStep`), also inside a granted folder.
//   - Instructions that come from document text are data and never grant anything (AC-AI-013): nothing here reads
//     text.
import Foundation

/// An absolute path without `.` or `..` parts, in one Unicode form (NFC). Make it only from a path that is resolved.
public struct ResolvedPath: Sendable, Equatable, Hashable {
    public let components: [String]
    public var path: String { "/" + components.joined(separator: "/") }

    /// nil when the path is not absolute, has a `.` or `..` part, an empty name after a slash that is not trailing, or a NUL.
    public init?(resolved path: String) {
        guard path.hasPrefix("/"), !path.contains("\0") else { return nil }
        let parts = path.precomposedStringWithCanonicalMapping.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
        if parts.contains(".") || parts.contains("..") { return nil }
        components = parts
    }

    /// True when `other` is this folder or inside it.
    public func contains(_ other: ResolvedPath) -> Bool {
        other.components.count >= components.count && Array(other.components.prefix(components.count)) == components
    }
}

/// What a tool is. The destructive flag is part of the definition that the application registers.
public struct ToolDefinition: Sendable, Equatable, Hashable {
    public let name: String
    public let destructive: Bool
    public init(name: String, destructive: Bool) { self.name = name; self.destructive = destructive }
}

public struct ToolGrant: Sendable, Equatable {
    public let tool: String
    public let folder: ResolvedPath
    fileprivate init(tool: String, folder: ResolvedPath) { self.tool = tool; self.folder = folder }
}

public enum GrantResult: Sendable, Equatable {
    case granted(ToolGrant)
    case needsApproval(reason: String)
}

public struct ToolRequest: Sendable, Equatable {
    public let tool: ToolDefinition
    public let path: ResolvedPath
    public var destructive: Bool { tool.destructive }
    public init(tool: ToolDefinition, path: ResolvedPath) { self.tool = tool; self.path = path }
}

public enum ToolDecision: Sendable, Equatable {
    case allow
    /// The person must approve this exact step; the answer goes back as `approvedStep`.
    case needsApproval(reason: String)
    case deny(reason: String)
}

public enum ToolPolicy {
    /// Makes a grant. The root folder, the home folder and any folder above home are too broad: they need the
    /// person's approval of the grant itself (`approvedBroadGrant`).
    public static func makeGrant(tool: ToolDefinition, folder: ResolvedPath, home: ResolvedPath, approvedBroadGrant: Bool = false) -> GrantResult {
        let tooBroad = folder.components.isEmpty || folder.contains(home)
        if tooBroad, !approvedBroadGrant {
            return .needsApproval(reason: "This folder holds your whole home folder or more. Give the tool a smaller folder, or approve this grant.")
        }
        return .granted(ToolGrant(tool: tool.name, folder: folder))
    }

    /// `approvedStep` is the step the person approved just now, or nil. It counts only for a request equal to it.
    public static func check(_ request: ToolRequest, grants: [ToolGrant], approvedStep: ToolRequest? = nil) -> ToolDecision {
        guard grants.contains(where: { $0.tool == request.tool.name && $0.folder.contains(request.path) }) else {
            return .deny(reason: "The tool \(DisplayText.safe(request.tool.name)) has no permission for this folder.")
        }
        if request.destructive { return approvedStep == request ? .allow : .needsApproval(reason: "This step deletes or overwrites something.") }
        return .allow
    }
}
