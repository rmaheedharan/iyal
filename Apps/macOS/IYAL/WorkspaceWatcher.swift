// Live folder updates (SHIP-08): FR-WS-002, AC-WORK-006 (part); UXC-SHELL-01-S24.
// Watches the open folder with FSEvents and tells the model when the sidebar should be listed again.
// Read-only: FSEvents is a kernel/OS service. Nothing is created in the workspace (no marker, cache or lock file);
// APP-ISO-001 and WorkspaceWatcherTests check this.
import CoreServices
import Foundation
import os

let watcherLog = Logger(subsystem: "io.github.rmaheedharan.iyal", category: "watcher")

/// Watches one folder tree. Calls `onChange` (on a private queue) after files or folders are added, removed or
/// renamed below the root, or when the root itself moves. Events inside hidden folders (names starting with ".",
/// such as `.git`) are ignored, because the sidebar does not show them. Stops when released.
final class WorkspaceWatcher {
    /// Default delay that groups a burst of changes (a Git checkout, a Finder copy) into one refresh.
    /// Well inside the 2 s of UXC-SHELL-01-S24.
    static let defaultLatency: TimeInterval = 0.3

    let root: URL
    private let stream: FSEventStreamRef

    /// Nil when FSEvents could not watch the folder; the sidebar then stays as listed (logged, not hidden).
    init?(root: URL, latency: TimeInterval = WorkspaceWatcher.defaultLatency,
          onChange: @escaping @Sendable () -> Void) {
        self.root = root
        let realRoot = WorkspacePath.realPath(root.path) ?? root.standardizedFileURL.path
        let box = WatcherBox(realRoot: realRoot, onChange: onChange)
        var context = FSEventStreamContext(
            version: 0,
            info: Unmanaged.passUnretained(box).toOpaque(),
            retain: { info in
                guard let info else { return nil }
                _ = Unmanaged<WatcherBox>.fromOpaque(info).retain()
                return info
            },
            release: { info in
                guard let info else { return }
                Unmanaged<WatcherBox>.fromOpaque(info).release()
            },
            copyDescription: nil)
        let flags = FSEventStreamCreateFlags(
            kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagNoDefer | kFSEventStreamCreateFlagWatchRoot)
        // The stream stays in a local until it has started. If it cannot start, it is released here and
        // `self.stream` is never set, so `deinit` does not run on it (Vignesh B1: no second release).
        guard let created = FSEventStreamCreate(
            kCFAllocatorDefault, watcherCallback, &context, [realRoot] as CFArray,
            FSEventStreamEventId(kFSEventStreamEventIdSinceNow), latency, flags)
        else {
            watcherLog.error("could not create a folder watcher")
            return nil
        }
        FSEventStreamSetDispatchQueue(created, box.queue)
        guard FSEventStreamStart(created) else {
            watcherLog.error("could not start the folder watcher")
            FSEventStreamInvalidate(created)
            FSEventStreamRelease(created)
            return nil
        }
        self.stream = created
    }

    deinit {
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
    }

    // MARK: Which events matter

    /// Flags that mean "something changed, but the path cannot be trusted": always list again.
    static let rescanFlags: FSEventStreamEventFlags = FSEventStreamEventFlags(
        kFSEventStreamEventFlagMustScanSubDirs | kFSEventStreamEventFlagUserDropped
            | kFSEventStreamEventFlagKernelDropped | kFSEventStreamEventFlagRootChanged
            | kFSEventStreamEventFlagMount | kFSEventStreamEventFlagUnmount)

    /// True when at least one event can change what the sidebar shows. An event is skipped only when its path is
    /// provably inside a hidden folder below `realRoot`; anything unclear (another spelling of the path, a dropped
    /// event, the root moving) refreshes, so the sidebar is never left stale.
    static func needsRefresh(paths: [String], flags: [FSEventStreamEventFlags], realRoot: String) -> Bool {
        for (i, path) in paths.enumerated() {
            let flag = i < flags.count ? flags[i] : 0
            if flag & rescanFlags != 0 { return true }
            if !isInsideHiddenFolder(path, realRoot: realRoot) { return true }
        }
        return false
    }

    /// `path` is below `realRoot` and one of the folders between them starts with ".".
    static func isInsideHiddenFolder(_ path: String, realRoot: String) -> Bool {
        let base = realRoot.hasSuffix("/") ? realRoot : realRoot + "/"
        guard path.hasPrefix(base) else { return false }
        let parts = path.dropFirst(base.count).split(separator: "/")
        // A directory-level event names the folder whose contents changed. A change to a hidden item in a shown
        // folder (".git" made or removed in the root) names the shown folder, so it still refreshes.
        return parts.contains { $0.hasPrefix(".") }
    }
}

/// State the FSEvents callback reads. Owned by the stream (retain/release in the context).
private final class WatcherBox: Sendable {
    let realRoot: String
    let onChange: @Sendable () -> Void
    let queue = DispatchQueue(label: "io.github.rmaheedharan.iyal.workspace-watcher", qos: .utility)

    init(realRoot: String, onChange: @escaping @Sendable () -> Void) {
        self.realRoot = realRoot
        self.onChange = onChange
    }
}

private func watcherCallback(
    _ stream: ConstFSEventStreamRef, _ info: UnsafeMutableRawPointer?, _ count: Int,
    _ eventPaths: UnsafeMutableRawPointer, _ eventFlags: UnsafePointer<FSEventStreamEventFlags>,
    _ eventIds: UnsafePointer<FSEventStreamEventId>
) {
    guard let info else { return }
    let box = Unmanaged<WatcherBox>.fromOpaque(info).takeUnretainedValue()
    let paths = (Unmanaged<CFArray>.fromOpaque(eventPaths).takeUnretainedValue() as? [String]) ?? []
    let flags = Array(UnsafeBufferPointer(start: eventFlags, count: count))
    // A path list that cannot be read still refreshes (fail towards a correct sidebar).
    if paths.count != count || WorkspaceWatcher.needsRefresh(paths: paths, flags: flags, realRoot: box.realRoot) {
        box.onChange()
    }
}
