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

    /// The real path of an item that exists: symbolic links and `.` and `..` parts resolved by the system. This is the
    /// only way for code outside this module to make a path; nil when nothing is there.
    public static func real(_ path: String) -> ResolvedPath? {
        guard !path.contains("\0"), let resolved = realpath(path, nil) else { return nil }
        defer { free(resolved) }
        return ResolvedPath(resolved: String(cString: resolved))
    }

    /// nil when the path is not absolute, has a `.` or `..` part, or a NUL. Not public: a path that was only checked
    /// for its spelling must not look resolved.
    init?(resolved path: String) {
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

/// The grant holds the whole definition, so a tool that is registered again as destructive is not covered by an old grant.
public struct ToolGrant: Sendable, Equatable {
    public let tool: ToolDefinition
    public let folder: ResolvedPath
    fileprivate init(tool: ToolDefinition, folder: ResolvedPath) { self.tool = tool; self.folder = folder }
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

/// The person's approval of one step. It is good for one use: `ToolPolicy.check` spends it.
public final class StepApproval: @unchecked Sendable {
    public let step: ToolRequest
    private let lock = NSLock()
    private var used = false
    public init(for step: ToolRequest) { self.step = step }
    func spend(for request: ToolRequest) -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard !used, step == request else { return false }
        used = true
        return true
    }
}

public enum ToolPolicy {
    /// Folders in the home folder that hold keys, passwords or private messages. A grant for one of them, or a step
    /// in one of them under a wider grant, needs the person's approval of that step.
    public static let sensitiveHomeFolders: [[String]] = [
        [".ssh"], [".gnupg"], [".aws"], [".kube"], [".docker"], [".config"],
        ["Library", "Keychains"], ["Library", "Mail"], ["Library", "Messages"], ["Library", "Cookies"], ["Library", "Safari"],
    ]

    static func isSensitive(_ path: ResolvedPath, home: ResolvedPath) -> Bool {
        sensitiveHomeFolders.contains { part in
            guard let folder = ResolvedPath(resolved: "/" + (home.components + part).joined(separator: "/")) else { return false }
            return folder.contains(path)
        }
    }

    /// Makes a grant. The root folder, the home folder and any folder above home are too broad: they need the
    /// person's approval of the grant itself (`approvedBroadGrant`).
    public static func makeGrant(tool: ToolDefinition, folder: ResolvedPath, home: ResolvedPath, approvedBroadGrant: Bool = false) -> GrantResult {
        let tooBroad = folder.components.isEmpty || folder.contains(home)
        if tooBroad, !approvedBroadGrant {
            return .needsApproval(reason: "This folder holds your whole home folder or more. Give the tool a smaller folder, or approve this grant.")
        }
        if isSensitive(folder, home: home), !approvedBroadGrant {
            return .needsApproval(reason: "This folder can hold keys, passwords or private messages. Approve this grant, or give the tool another folder.")
        }
        return .granted(ToolGrant(tool: tool, folder: folder))
    }

    /// `approval` is the person's answer to an earlier `needsApproval` for this very step. It is spent when it is used.
    /// With `home`, a step inside a sensitive folder of the home folder needs approval too, also under a wide grant.
    public static func check(_ request: ToolRequest, grants: [ToolGrant], home: ResolvedPath? = nil, approval: StepApproval? = nil) -> ToolDecision {
        guard grants.contains(where: { $0.tool == request.tool && $0.folder.contains(request.path) }) else {
            return .deny(reason: "The tool \(DisplayText.safe(request.tool.name)) has no permission for this folder.")
        }
        let sensitive = home.map { isSensitive(request.path, home: $0) } ?? false
        guard request.destructive || sensitive else { return .allow }
        if let approval, approval.spend(for: request) { return .allow }
        return .needsApproval(reason: request.destructive ? "This step deletes or overwrites something." : "This step reads a folder that can hold keys, passwords or private messages.")
    }
}
