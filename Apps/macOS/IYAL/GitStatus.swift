// Git status (FR-WS-008, first part: status visibility, read only). Runs `git status` for the open workspace and
// turns its machine format into a list of changed files. It never stages, commits or writes: `--no-optional-locks`
// keeps git from refreshing the index, so `.git` is not changed by looking (AC-WORK-009). The folder may hold a
// repository the user did not make, so git's own settings that can run programs are switched off on the command line.
import Foundation

/// What happened to a file, for the index side or the working-tree side of a change.
enum GitChangeKind: Character, Sendable, Equatable {
    case modified = "M", added = "A", deleted = "D", renamed = "R", copied = "C", typeChanged = "T", unmerged = "U"
    case none = "."
}

/// One entry of `git status`.
struct GitChange: Sendable, Equatable, Identifiable {
    enum Group: Int, Sendable, Equatable { case conflicted, changed, untracked }
    /// Path relative to the workspace folder (not to the repository top).
    let path: String
    /// The old path of a rename or copy, relative to the workspace folder when it is inside it.
    let originalPath: String?
    let index: GitChangeKind
    let workingTree: GitChangeKind
    let group: Group
    var id: String { path }

    /// One or two letters as `git status --short` shows them: `M`, `A`, `D`, `R`, `??`, `UU`.
    var badge: String {
        if group == .untracked { return "??" }
        let i = index == .none ? "" : String(index.rawValue)
        let w = workingTree == .none ? "" : String(workingTree.rawValue)
        return i + w
    }
}

/// The result of one look at the repository.
enum GitStatusOutcome: Sendable, Equatable {
    /// `branch` is nil for a detached head or an empty repository name. `truncated`: more entries than `GitStatus.maxEntries`.
    case ok(branch: String?, changes: [GitChange], truncated: Bool)
    case notARepository
    case gitMissing
    case failed(String)
}

enum GitStatus {
    static let maxEntries = 5_000
    static let maxOutputBytes = 16 * 1024 * 1024
    static let timeLimit: TimeInterval = 10

    // MARK: parsing

    /// Parses `git status --porcelain=v2 --branch -z` output. `prefix` is `git rev-parse --show-prefix` (the path of the
    /// workspace folder inside the repository, with a trailing "/", or empty): entries outside the folder are dropped and
    /// the others are made relative to it. Lines that are not understood are skipped, never guessed.
    static func parse(_ data: Data, prefix: String = "") -> (branch: String?, changes: [GitChange], truncated: Bool) {
        // The pieces stay as byte slices; a piece becomes text only when it is read, and reading stops once the cut is made.
        let pieces = data.split(separator: 0, omittingEmptySubsequences: false)
        func field(_ n: Int) -> String { String(decoding: pieces[n], as: UTF8.self) }
        var branch: String?
        var changes: [GitChange] = []
        var truncated = false
        func inside(_ p: String) -> String? { prefix.isEmpty ? p : (p.hasPrefix(prefix) ? String(p.dropFirst(prefix.count)) : nil) }
        func add(_ c: GitChange) {
            if changes.count >= maxEntries { truncated = true } else { changes.append(c) }
        }
        var i = 0
        while i < pieces.count, !truncated {
            let f = field(i)
            i += 1
            guard let tag = f.first else { continue }
            switch tag {
            case "#":
                if f.hasPrefix("# branch.head ") {
                    let name = String(f.dropFirst("# branch.head ".count))
                    branch = name == "(detached)" ? nil : name
                }
            case "1":  // 1 XY sub mH mI mW hH hI path
                let p = f.split(separator: " ", maxSplits: 8, omittingEmptySubsequences: false)
                guard p.count == 9, let (x, y) = xy(p[1]), let path = inside(String(p[8])) else { continue }
                add(GitChange(path: path, originalPath: nil, index: x, workingTree: y, group: .changed))
            case "2":  // 2 XY sub mH mI mW hH hI Xscore path, then the old path as the next field
                let p = f.split(separator: " ", maxSplits: 9, omittingEmptySubsequences: false)
                let old = i < pieces.count ? field(i) : ""
                i += 1
                guard p.count == 10, let (x, y) = xy(p[1]) else { continue }
                let path = inside(String(p[9]))
                let from = inside(old)
                guard path != nil || from != nil else { continue }
                // A rename from or to a place outside the folder shows under the name that is inside.
                add(GitChange(path: path ?? from ?? "", originalPath: path == nil ? nil : from, index: x, workingTree: y, group: .changed))
            case "u":  // u XY sub m1 m2 m3 mW h1 h2 h3 path
                let p = f.split(separator: " ", maxSplits: 10, omittingEmptySubsequences: false)
                guard p.count == 11, let path = inside(String(p[10])) else { continue }
                add(GitChange(path: path, originalPath: nil, index: .unmerged, workingTree: .unmerged, group: .conflicted))
            case "?":  // ? path
                guard f.count > 2, let path = inside(String(f.dropFirst(2))) else { continue }
                add(GitChange(path: path, originalPath: nil, index: .none, workingTree: .none, group: .untracked))
            default: continue  // "!" ignored files are not asked for
            }
        }
        changes.sort { ($0.group.rawValue, $0.path) < ($1.group.rawValue, $1.path) }
        return (branch, changes, truncated)
    }

    private static func xy(_ s: Substring) -> (GitChangeKind, GitChangeKind)? {
        let c = Array(s)
        guard c.count == 2, let x = GitChangeKind(rawValue: c[0]), let y = GitChangeKind(rawValue: c[1]) else { return nil }
        return (x, y)
    }

    // MARK: running git

    /// The arguments for a run, after `-C <folder>`. Settings that can start programs from the repository's own
    /// configuration are overridden (a folder from somebody else may carry them). `--no-optional-locks`: never write.
    static let safeArguments: [String] = [
        "--no-optional-locks", "-c", "core.fsmonitor=false", "-c", "core.hooksPath=/dev/null", "-c", "core.pager=cat",
    ]

    /// The environment of a run: nothing from the app's environment except the path, no prompts, no locks, plain messages.
    static func environment() -> [String: String] {
        ["PATH": "/usr/bin:/bin:/usr/local/bin:/opt/homebrew/bin", "LC_ALL": "C", "GIT_OPTIONAL_LOCKS": "0",
         "GIT_TERMINAL_PROMPT": "0", "GIT_PAGER": "cat", "HOME": NSHomeDirectory()]
    }

    /// `GIT_CEILING_DIRECTORIES` for a run: git does not climb into the home folder (or above it) to look for a
    /// repository. A workspace without a repository of its own then says "not a repository" instead of showing the
    /// home folder's dotfiles repository (GIT-F2, Yazhini N5). The folder that git starts in is never excluded, so a
    /// workspace that is the home folder, or a repository below it, works as before. Both spellings of the path are
    /// listed (`/var` and `/private/var`), because git compares paths as text.
    static func ceilingEnvironment(home: String) -> [String: String] {
        var paths = [home]
        if let real = realpath(home, nil) { paths.append(String(cString: real)); free(real) }
        var seen = Set<String>()
        let list = paths.filter { $0.hasPrefix("/") && !$0.contains(":") && seen.insert($0).inserted }
        return list.isEmpty ? [:] : ["GIT_CEILING_DIRECTORIES": list.joined(separator: ":")]
    }

    /// A repository that is safe to ask: the git program, the arguments after `-C <folder>`, the environment that
    /// switches off every filter of the repository's configuration, and the folder's place inside the repository.
    struct Prepared {
        let exe: URL
        let base: [String]
        let environment: [String: String]
        let prefix: String
    }

    enum Preparation {
        case ready(Prepared)
        case refused(GitStatusOutcome)
    }

    /// The checks that come before every git run on a folder (shared by status and diff): is git there, is the folder in a
    /// repository (not climbing into the home folder), and are the repository's filters switched off. Uses `deadline`.
    static func prepare(folder: URL, git: URL?, deadline: Date, home: String) -> Preparation {
        guard let exe = git ?? findGit() else { return .refused(.gitMissing) }
        func left() -> TimeInterval { max(0.5, deadline.timeIntervalSinceNow) }
        let base = ["-C", folder.path] + safeArguments
        let ceiling = ceilingEnvironment(home: home)
        switch run(exe, base + ["rev-parse", "--show-prefix"], extraEnvironment: ceiling, timeLimit: left()) {
        case .failure(let f): return .refused(f.notARepository ? .notARepository : .failed(f.message))
        case .success(let out):
            let prefix = String(decoding: out, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            // `filter.<name>.clean` and `.process` of the repository's configuration run a program while git compares
            // files that .gitattributes names. `-c` cannot switch off a name it does not know, so the names in the
            // configuration are listed first (a read of the config files; nothing runs) and each is emptied.
            // Exit 1 means "no such setting": nothing to switch off. Any other failure (a timeout, a broken config
            // file) means the settings are unknown, so git is not run at all (Yazhini N6).
            var filterEnvironment: [String: String] = [:]
            switch run(exe, base + ["config", "--null", "--name-only", "--get-regexp", #"^filter\..*\.(clean|smudge|process)$"#], extraEnvironment: ceiling, timeLimit: left()) {
            case .success(let names): filterEnvironment = filterOverrides(String(decoding: names, as: UTF8.self))
            case .failure(let f):
                if f.exitCode != 1 { return .refused(.failed("This repository's settings could not be checked.")) }
            }
            return .ready(Prepared(exe: exe, base: base, environment: filterEnvironment.merging(ceiling) { a, _ in a }, prefix: prefix))
        }
    }

    /// Looks at the repository that holds `folder`. Blocking: call it off the main actor. `home` is the folder that
    /// git does not climb into (see `ceilingEnvironment`).
    static func status(of folder: URL, git: URL? = nil, timeLimit: TimeInterval = timeLimit, home: String = NSHomeDirectory()) -> GitStatusOutcome {
        // One deadline for the whole look, however many git runs it takes (Yazhini: soft timeout).
        let deadline = Date().addingTimeInterval(timeLimit)
        switch prepare(folder: folder, git: git, deadline: deadline, home: home) {
        case .refused(let outcome): return outcome
        case .ready(let p):
            let result = run(p.exe, p.base + ["status", "--porcelain=v2", "--branch", "-z", "--untracked-files=normal", "--ignore-submodules=all"],
                             extraEnvironment: p.environment, timeLimit: max(0.5, deadline.timeIntervalSinceNow))
            switch result {
            case .failure(let f): return .failed(f.message)
            case .success(let data):
                let parsed = parse(data, prefix: p.prefix)
                return .ok(branch: parsed.branch, changes: parsed.changes, truncated: parsed.truncated)
            }
        }
    }

    /// The environment settings that empty every `filter.<name>.clean|smudge|process` found in the output of
    /// `git config --null --name-only`. They go through `GIT_CONFIG_COUNT` / `GIT_CONFIG_KEY_n` / `GIT_CONFIG_VALUE_n`, not
    /// `-c`: `-c` splits at the first "=", so a filter name that contains "=" would not be switched off.
    static func filterOverrides(_ nameList: String) -> [String: String] {
        var env: [String: String] = [:]
        var seen = Set<String>()
        var n = 0
        for name in nameList.split(separator: "\0") where name.lowercased().hasPrefix("filter.") && seen.insert(String(name)).inserted {
            env["GIT_CONFIG_KEY_\(n)"] = String(name)
            env["GIT_CONFIG_VALUE_\(n)"] = ""
            n += 1
        }
        if n > 0 { env["GIT_CONFIG_COUNT"] = String(n) }
        return env
    }

    /// The system git, if there is one. The `/usr/bin/git` of macOS is a stub that asks to install the command line
    /// tools when they are missing; `xcode-select -p` tells whether they are there.
    static func findGit() -> URL? {
        for path in ["/usr/bin/git", "/opt/homebrew/bin/git", "/usr/local/bin/git"] where FileManager.default.isExecutableFile(atPath: path) {
            if path == "/usr/bin/git", !developerToolsInstalled() { continue }
            return URL(fileURLWithPath: path)
        }
        return nil
    }

    private static func developerToolsInstalled() -> Bool {
        #if os(macOS)
        return FileManager.default.fileExists(atPath: "/Library/Developer/CommandLineTools/usr/bin/git")
            || FileManager.default.fileExists(atPath: "/Applications/Xcode.app/Contents/Developer/usr/bin/git")
            || ProcessInfo.processInfo.environment["DEVELOPER_DIR"] != nil
        #else
        return true
        #endif
    }

    struct RunFailure: Error { let message: String; let notARepository: Bool; var exitCode: Int32? = nil }

    static func run(_ exe: URL, _ args: [String], extraEnvironment: [String: String] = [:], timeLimit: TimeInterval) -> Result<Data, RunFailure> {
        let out = Pipe(), err = Pipe()
        // git starts in its own process group, so a stop reaches git's own child programs too (GIT-F1-N).
        guard let pid = spawn(exe.path, args, environment: environment().merging(extraEnvironment) { _, new in new },
                              stdoutFD: out.fileHandleForWriting.fileDescriptor,
                              stderrFD: err.fileHandleForWriting.fileDescriptor) else {
            return .failure(RunFailure(message: "git could not be started.", notARepository: false))
        }
        // Only git holds the write ends now, so the readers see the end of the output when git (and its children) end.
        try? out.fileHandleForWriting.close()
        try? err.fileHandleForWriting.close()
        // Read both pipes on other threads so a full pipe never blocks git, and stop at a size limit.
        let box = OutputBox()
        let group = DispatchGroup()
        for (pipe, isOut) in [(out, true), (err, false)] {
            group.enter()
            DispatchQueue.global(qos: .utility).async {
                while true {
                    let chunk = pipe.fileHandleForReading.availableData
                    if chunk.isEmpty { break }
                    // One cap over both pipes together (Yazhini N4).
                    if !box.append(chunk, isOut: isOut) { kill(-pid, SIGKILL); break }
                }
                group.leave()
            }
        }
        let deadline = DispatchTime.now() + timeLimit
        if group.wait(timeout: deadline) == .timedOut {
            stop(pid: pid)
            _ = group.wait(timeout: .now() + 2)
            return .failure(RunFailure(message: "git took too long.", notARepository: false))
        }
        let status = stop(pid: pid, grace: 0)
        let (stdout, stderr, over) = box.snapshot()
        if over { return .failure(RunFailure(message: "git gave too much output.", notARepository: false)) }
        if status == 0 { return .success(stdout) }
        let text = String(decoding: stderr, as: UTF8.self)
        let notRepo = text.contains("not a git repository")
        return .failure(RunFailure(message: notRepo ? "This folder is not in a Git repository." : "git could not read this folder.",
                                   notARepository: notRepo, exitCode: status))
    }

    /// Starts a program in its own process group, with no input and the two given files as its output.
    static func spawn(_ path: String, _ args: [String], environment: [String: String], stdoutFD: Int32, stderrFD: Int32) -> pid_t? {
        #if os(macOS)
        var actions: posix_spawn_file_actions_t? = nil
        #else
        var actions = posix_spawn_file_actions_t()
        #endif
        posix_spawn_file_actions_init(&actions)
        defer { posix_spawn_file_actions_destroy(&actions) }
        posix_spawn_file_actions_addopen(&actions, 0, "/dev/null", O_RDONLY, 0)
        posix_spawn_file_actions_adddup2(&actions, stdoutFD, 1)
        posix_spawn_file_actions_adddup2(&actions, stderrFD, 2)
        #if os(macOS)
        var attr: posix_spawnattr_t? = nil
        #else
        var attr = posix_spawnattr_t()
        #endif
        posix_spawnattr_init(&attr)
        defer { posix_spawnattr_destroy(&attr) }
        posix_spawnattr_setflags(&attr, Int16(POSIX_SPAWN_SETPGROUP))
        posix_spawnattr_setpgroup(&attr, 0)
        let argv: [UnsafeMutablePointer<CChar>?] = ([path] + args).map { strdup($0) } + [nil]
        let envp: [UnsafeMutablePointer<CChar>?] = environment.map { strdup("\($0.key)=\($0.value)") } + [nil]
        defer { for p in argv { free(p) }; for p in envp { free(p) } }
        var pid: pid_t = 0
        let rc = posix_spawn(&pid, path, &actions, &attr, argv, envp)
        return rc == 0 ? pid : nil
    }

    /// Ends git and everything it started: asks the whole group to stop (SIGTERM), after the grace time ends it (SIGKILL),
    /// and collects git's exit. Returns git's exit code (a negative number when a signal ended it).
    @discardableResult
    static func stop(pid: pid_t, grace: TimeInterval = 1) -> Int32 {
        var status: Int32 = 0
        var reaped = false
        func poll() -> Bool {
            if reaped { return true }
            let r = waitpid(pid, &status, WNOHANG)
            if r == pid || (r < 0 && errno != EINTR) { reaped = true }
            return reaped
        }
        if grace > 0 {
            kill(-pid, SIGTERM)
            let until = Date().addingTimeInterval(grace)
            while !poll(), Date() < until { Thread.sleep(forTimeInterval: 0.02) }
        }
        _ = poll()
        // Whatever is left in the group is ended, also when git itself has already gone.
        kill(-pid, SIGKILL)
        while !reaped {
            let r = waitpid(pid, &status, 0)
            if r == pid || (r < 0 && errno != EINTR) { reaped = true }
        }
        return (status & 0x7f) == 0 ? (status >> 8) & 0xff : -(status & 0x7f)
    }

    private final class OutputBox: @unchecked Sendable {
        private let lock = NSLock()
        private var out = Data(), err = Data(), over = false
        /// False when the two outputs together are past the cap (the chunk is then not kept).
        func append(_ d: Data, isOut: Bool) -> Bool {
            lock.lock(); defer { lock.unlock() }
            if out.count + err.count + d.count > GitStatus.maxOutputBytes { over = true; return false }
            if isOut { out.append(d) } else { err.append(d) }
            return true
        }
        func snapshot() -> (Data, Data, Bool) { lock.lock(); defer { lock.unlock() }; return (out, err, over) }
    }
}
