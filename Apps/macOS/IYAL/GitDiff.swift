// Git diff of one file (GIT-1, FR-WS-008 status visibility, AC-WORK-009). Read only: it runs `git diff` with the same
// safe settings, home-folder ceiling and filter switch-off as `GitStatus`, and never stages or writes. The text is read
// by `UnifiedDiff.parse`, which cuts it at fixed limits. A file git does not track yet is shown as all added lines,
// read by this app (a plain file only, up to `maxUntrackedBytes`; never a link, a folder or a device).
import Foundation
import MarkdownParser

enum GitDiffOutcome: Sendable, Equatable {
    case ok(UnifiedDiff)
    /// Nothing to show, with the reason in words (a conflict, an empty file, a folder, a link).
    case note(String)
    case notARepository
    case gitMissing
    case failed(String)
}

enum GitDiff {
    static let maxUntrackedBytes = 256 * 1024
    static let timeLimit: TimeInterval = 10

    /// The diff of `change` (a path relative to `folder`). Blocking: call it off the main actor.
    static func diff(of change: GitChange, in folder: URL, git: URL? = nil, timeLimit: TimeInterval = timeLimit, home: String = NSHomeDirectory()) -> GitDiffOutcome {
        switch change.group {
        case .conflicted:
            return .note("This file has a merge conflict. Open it to see the conflict marks.")
        case .untracked:
            return untracked(change.path, in: folder)
        case .changed:
            break
        }
        let deadline = Date().addingTimeInterval(timeLimit)
        switch GitStatus.prepare(folder: folder, git: git, deadline: deadline, home: home) {
        case .refused(let outcome):
            switch outcome {
            case .notARepository: return .notARepository
            case .gitMissing: return .gitMissing
            case .failed(let m): return .failed(m)
            case .ok: return .failed("git could not be used.")
            }
        case .ready(let p):
            // The path is literal text, never a pattern. A rename names both sides, so git can pair them.
            // A repository without a commit has no HEAD: the staged state is compared with nothing instead (GIT-1-F2).
            // The empty tree is compared with the working files, so a staged file that was edited again shows both (GIT-1-F4).
            var base = "HEAD"
            if case .failure(let f) = GitStatus.run(p.exe, p.base + ["rev-parse", "--verify", "--quiet", "HEAD"], extraEnvironment: p.environment,
                                                    timeLimit: max(0.5, deadline.timeIntervalSinceNow)) {
                guard f.exitCode == 1 else { return .failed(f.message) }
                switch GitStatus.run(p.exe, p.base + ["hash-object", "-t", "tree", "/dev/null"], extraEnvironment: p.environment,
                                     timeLimit: max(0.5, deadline.timeIntervalSinceNow)) {
                case .failure(let e): return .failed(e.message)
                case .success(let data):
                    let id = (String(data: data, encoding: .utf8) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !id.isEmpty, id.allSatisfy({ $0.isHexDigit }) else { return .failed("git could not be used.") }
                    base = id
                }
            }
            var paths = [change.path]
            if let old = change.originalPath { paths.append(old) }
            let args = ["--literal-pathspecs"] + p.base + ["diff", "--no-color", "--no-ext-diff", "--no-textconv", "--unified=3", "-M",
                                                          "--ignore-submodules=all", base, "--"] + paths
            switch GitStatus.run(p.exe, args, extraEnvironment: p.environment, timeLimit: max(0.5, deadline.timeIntervalSinceNow)) {
            case .failure(let f): return .failed(f.message)
            case .success(let data):
                let result = UnifiedDiff.parse(data)
                return result.lines.isEmpty ? .note("No changes to show for this file.") : .ok(result)
            }
        }
    }

    /// A new file as added lines. The path must stay inside `folder`, and must be a plain file (`lstat`, so a link is not followed).
    static func untracked(_ path: String, in folder: URL) -> GitDiffOutcome {
        let parts = path.split(separator: "/", omittingEmptySubsequences: false)
        guard !path.isEmpty, !path.hasPrefix("/"), !parts.contains(".."), !parts.contains(".") else { return .note("This file is outside the folder.") }
        let full = folder.appendingPathComponent(path).path
        var info = stat()
        guard lstat(full, &info) == 0 else { return .note("This file is not there any more.") }
        if (info.st_mode & S_IFMT) == S_IFLNK { return .note("This is a link. Its target is not shown.") }
        guard (info.st_mode & S_IFMT) == S_IFREG else { return .note("This is not a plain file.") }
        if info.st_size == 0 { return .note("This new file is empty.") }
        let fd = open(full, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { return .note("This file could not be read.") }
        defer { close(fd) }
        // One read() may return less than asked; read until the limit or the end of the file (GIT-1-F3).
        var buffer = [UInt8](repeating: 0, count: maxUntrackedBytes + 1)
        var n = 0
        while n < buffer.count {
            let got = buffer.withUnsafeMutableBytes { read(fd, $0.baseAddress! + n, $0.count - n) }
            if got < 0 { if errno == EINTR { continue }; return .note("This file could not be read.") }
            if got == 0 { break }
            n += got
        }
        let cut = n > maxUntrackedBytes
        let bytes = Array(buffer.prefix(min(n, maxUntrackedBytes)))
        if bytes.contains(0) { return .note("Binary file: no text to show.") }
        var lines = bytes.split(separator: 0x0A, omittingEmptySubsequences: false).map { Array($0) }
        let endsWithNewline = lines.last?.isEmpty == true
        if endsWithNewline { lines.removeLast() }
        var text = Data("@@ -0,0 +1,\(lines.count) @@\n".utf8)
        for line in lines { text.append(0x2B); text.append(contentsOf: line); text.append(0x0A) }
        if !endsWithNewline && !cut { text.append(contentsOf: Array("\\ No newline at end of file\n".utf8)) }
        let parsed = UnifiedDiff.parse(text)
        return .ok(cut ? UnifiedDiff(lines: parsed.lines, isBinary: false, truncated: true) : parsed)
    }
}

extension GitDiff {
    /// GIT-GUTTER-1: which lines of one file changed against HEAD, as a map for the editor's side bar. Read only (the same
    /// `git diff` as the Changes list). Nil when there is nothing to mark: the folder is not a repository, git is missing,
    /// the file is unchanged, binary, or a conflict. Blocking: call it off the main actor.
    static func lineChanges(ofPath path: String, untracked: Bool = false, in folder: URL, git: URL? = nil,
                            home: String = NSHomeDirectory()) -> LineChangeMap? {
        let change = GitChange(path: path, originalPath: nil, index: .none, workingTree: .modified, group: untracked ? .untracked : .changed)
        guard case .ok(let diff) = diff(of: change, in: folder, git: git, home: home) else { return nil }
        let map = LineChangeMap.make(from: diff)
        return map.isEmpty && !map.truncated ? nil : map
    }
}
