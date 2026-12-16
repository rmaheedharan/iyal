// covers: AC-WORK-008
// covers: AC-WORK-009
// covers: AC-WORK-013
// covers: AC-WORK-014
// M0-19 (first part): the app writes nothing in the user's folder. YZ-01 hermetic check, M0-04 section 4.3,
// owner decision D-17 (allow-list in WorkspaceIsolationAllowList.swift, with-app / without-app rule).
//
// How it works:
// - Each test builds two identical Git repositories in a temporary folder: one for the app ("with app") and one
//   for the same scenario done without app code ("without app"). Neither has a .gitignore; system and global Git
//   settings and global ignore files are switched off, so nothing can be hidden by ignore rules (AC-WORK-014).
// - A full snapshot of each folder is taken before and after: every entry including dot files and .git, its type,
//   mode, owner, size, flags, modification and change times, content hash, link target, ACL, and every extended
//   attribute name with a hash of its value. Folder times show files that were made and removed again.
// - Every difference fails, except the change the user asked for (the saved file) and allow-listed OS items that
//   also appear in the without-app run (D-17).
// - `git status --porcelain --ignored --untracked-files=all` must list nothing (or only the saved file).
// Known limit (Vignesh round 1, finding 2): the saved file's folder times are always accepted, so a temp file
// made and removed in that folder during a save is not caught (a leftover is). Follow-up. Finding 1 is fixed:
// allow-listed items must match the without-app end state by value (xattr) or content (entry).
// Not in this part (follow-ups): FSEvents ledger during the run, crash in the middle of a save (SIGKILL),
// external volumes, terminal, AI, index and preferences scenarios (those features do not exist yet).
import CryptoKit
import Darwin
import XCTest
@testable import IYAL

// MARK: - Snapshot

/// Everything the check records about one folder entry.
struct IsolationEntry: Equatable, Sendable {
    var kind: String
    var mode: UInt16
    var owner: String
    var size: Int64
    var flags: UInt32
    var mtime: String
    var ctime: String
    /// SHA-256 of the bytes for a file, the target for a link, nil otherwise.
    var content: String?
    var acl: String?
    /// Extended attribute name to SHA-256 of its value.
    var xattrs: [String: String]
}

/// Relative path (root is ".") to entry.
typealias IsolationSnapshot = [String: IsolationEntry]

struct IsolationChange: Hashable, Sendable, CustomStringConvertible {
    enum Field: String, Sendable {
        case added, removed, kind, mode, owner, size, flags, mtime, ctime, content, acl
        case xattrAdded, xattrRemoved, xattrChanged
    }

    let path: String
    let field: Field
    /// The attribute name for xattr changes; empty otherwise.
    var detail: String = ""

    var description: String { detail.isEmpty ? "\(field.rawValue) \(path)" : "\(field.rawValue) \(path) [\(detail)]" }
}

enum ProbeError: Error, CustomStringConvertible {
    case posix(String, String, Int32)
    case gitNotFound([String])
    case git([String], Int32, String)

    var description: String {
        switch self {
        case .posix(let call, let path, let code): return "\(call)(\(path)) failed: \(String(cString: strerror(code)))"
        case .gitNotFound(let tried): return "no runnable git; tried \(tried)"
        case .git(let args, let status, let err): return "git \(args) exited \(status): \(err)"
        }
    }
}

enum WorkspaceIsolationProbe {
    /// Full recursive snapshot of `root`. Links are recorded, never followed.
    static func snapshot(_ root: URL) throws -> IsolationSnapshot {
        var out: IsolationSnapshot = [:]
        let base = root.path
        func visit(_ rel: String) throws {
            let full = rel == "." ? base : base + "/" + rel
            let e = try entry(at: full)
            out[rel] = e
            guard e.kind == "dir" else { return }
            for name in try FileManager.default.contentsOfDirectory(atPath: full).sorted() {
                try visit(rel == "." ? name : rel + "/" + name)
            }
        }
        try visit(".")
        return out
    }

    static func entry(at path: String) throws -> IsolationEntry {
        var st = stat()
        guard lstat(path, &st) == 0 else { throw ProbeError.posix("lstat", path, errno) }
        let kind: String
        switch st.st_mode & S_IFMT {
        case S_IFDIR: kind = "dir"
        case S_IFREG: kind = "file"
        case S_IFLNK: kind = "link"
        default: kind = "other"
        }
        var content: String?
        if kind == "file" {
            content = hex(SHA256.hash(data: try Data(contentsOf: URL(fileURLWithPath: path))))
        } else if kind == "link" {
            content = try FileManager.default.destinationOfSymbolicLink(atPath: path)
        }
        return IsolationEntry(
            kind: kind,
            mode: st.st_mode & 0o7777,
            owner: "\(st.st_uid):\(st.st_gid)",
            size: Int64(st.st_size),
            flags: st.st_flags,
            mtime: "\(st.st_mtimespec.tv_sec).\(st.st_mtimespec.tv_nsec)",
            ctime: "\(st.st_ctimespec.tv_sec).\(st.st_ctimespec.tv_nsec)",
            content: content,
            acl: acl(path),
            xattrs: try xattrs(path)
        )
    }

    static func xattrs(_ path: String) throws -> [String: String] {
        let size = listxattr(path, nil, 0, XATTR_NOFOLLOW)
        guard size >= 0 else { throw ProbeError.posix("listxattr", path, errno) }
        guard size > 0 else { return [:] }
        var buf = [CChar](repeating: 0, count: size)
        let got = listxattr(path, &buf, size, XATTR_NOFOLLOW)
        guard got >= 0 else { throw ProbeError.posix("listxattr", path, errno) }
        var names: [String] = []
        var start = 0
        for i in 0..<got where buf[i] == 0 {
            names.append(String(decoding: buf[start..<i].map { UInt8(bitPattern: $0) }, as: UTF8.self))
            start = i + 1
        }
        var out: [String: String] = [:]
        for name in names {
            let n = getxattr(path, name, nil, 0, 0, XATTR_NOFOLLOW)
            guard n >= 0 else { throw ProbeError.posix("getxattr \(name)", path, errno) }
            var value = [UInt8](repeating: 0, count: n)
            let r = value.withUnsafeMutableBytes { getxattr(path, name, $0.baseAddress, n, 0, XATTR_NOFOLLOW) }
            guard r >= 0 else { throw ProbeError.posix("getxattr \(name)", path, errno) }
            out[name] = hex(SHA256.hash(data: Data(value.prefix(r))))
        }
        return out
    }

    static func acl(_ path: String) -> String? {
        guard let a = acl_get_link_np(path, ACL_TYPE_EXTENDED) else { return nil }
        defer { acl_free(UnsafeMutableRawPointer(a)) }
        guard let text = acl_to_text(a, nil) else { return "unreadable ACL" }
        defer { acl_free(UnsafeMutableRawPointer(text)) }
        return String(cString: text)
    }

    static func hex<D: Sequence>(_ digest: D) -> String where D.Element == UInt8 {
        digest.map { String(format: "%02x", $0) }.joined()
    }

    // MARK: Diff and policy

    static func changes(from a: IsolationSnapshot, to b: IsolationSnapshot) -> [IsolationChange] {
        var out: [IsolationChange] = []
        for path in Set(a.keys).union(b.keys).sorted() {
            switch (a[path], b[path]) {
            case (nil, _?): out.append(.init(path: path, field: .added))
            case (_?, nil): out.append(.init(path: path, field: .removed))
            case (let x?, let y?):
                if x.kind != y.kind { out.append(.init(path: path, field: .kind)) }
                if x.mode != y.mode { out.append(.init(path: path, field: .mode)) }
                if x.owner != y.owner { out.append(.init(path: path, field: .owner)) }
                if x.size != y.size { out.append(.init(path: path, field: .size)) }
                if x.flags != y.flags { out.append(.init(path: path, field: .flags)) }
                if x.mtime != y.mtime { out.append(.init(path: path, field: .mtime)) }
                if x.ctime != y.ctime { out.append(.init(path: path, field: .ctime)) }
                if x.content != y.content { out.append(.init(path: path, field: .content)) }
                if x.acl != y.acl { out.append(.init(path: path, field: .acl)) }
                for name in Set(x.xattrs.keys).union(y.xattrs.keys).sorted() {
                    switch (x.xattrs[name], y.xattrs[name]) {
                    case (nil, _?): out.append(.init(path: path, field: .xattrAdded, detail: name))
                    case (_?, nil): out.append(.init(path: path, field: .xattrRemoved, detail: name))
                    case (let v?, let w?) where v != w: out.append(.init(path: path, field: .xattrChanged, detail: name))
                    default: break
                    }
                }
            case (nil, nil): break
            }
        }
        return out
    }

    static func parent(_ path: String) -> String {
        guard let slash = path.lastIndex(of: "/") else { return "." }
        return String(path[..<slash])
    }

    static func lastComponent(_ path: String) -> String {
        guard let slash = path.lastIndex(of: "/") else { return path }
        return String(path[path.index(after: slash)...])
    }

    /// The changes of the with-app run that break the rule. Accepted are only:
    /// 1. the user's intended files: new content, size, modification and change time; their folder's times;
    /// 2. an allow-listed xattr added or given a new value, when the without-app run ends with the very same value
    ///    on the same path (D-17), and that file's change time. The end state is compared, not the change itself,
    ///    because the OS mark holds a time in seconds and the two fixtures are made a moment apart
    ///    (CI run 49677653357: before 6b21d2c2, with app and without app both 6b21d2c3);
    /// 3. an allow-listed entry created by both runs with the same type and content, and its folder's times.
    /// A removed xattr is never accepted. Anything not on the allow-list is never accepted.
    static func violations(app: [IsolationChange], withoutApp: [IsolationChange], intended: Set<String> = [],
                           appAfter: IsolationSnapshot = [:], withoutAppAfter: IsolationSnapshot = [:])
        -> [IsolationChange] {
        func sameOSXattr(_ c: IsolationChange) -> Bool {
            guard c.field == .xattrAdded || c.field == .xattrChanged,
                  WorkspaceIsolationAllowList.xattrNames.contains(c.detail),
                  let mine = appAfter[c.path]?.xattrs[c.detail] else { return false }
            return withoutAppAfter[c.path]?.xattrs[c.detail] == mine
        }
        let osXattrPaths = Set(app.filter(sameOSXattr).map(\.path))
        let osEntries = Set(app.filter { c in
            guard c.field == .added, WorkspaceIsolationAllowList.entryNames.contains(lastComponent(c.path)),
                  withoutApp.contains(c), let mine = appAfter[c.path], let other = withoutAppAfter[c.path]
            else { return false }
            return mine.kind == other.kind && mine.content == other.content
        }.map(\.path))
        let intendedDirs = Set(intended.map(parent))
        let osEntryDirs = Set(osEntries.map(parent))
        let times: Set<IsolationChange.Field> = [.mtime, .ctime]
        let edit: Set<IsolationChange.Field> = [.content, .size, .mtime, .ctime]

        return app.filter { c in
            if intended.contains(c.path) && edit.contains(c.field) { return false }
            if intendedDirs.contains(c.path) && times.contains(c.field) { return false }
            if sameOSXattr(c) { return false }
            if c.field == .ctime && osXattrPaths.contains(c.path) { return false }
            if osEntries.contains(c.path) && c.field == .added { return false }
            if osEntryDirs.contains(c.path) && times.contains(c.field) { return false }
            return true
        }
    }

    // MARK: Git, with every outside setting switched off

    /// A real git binary. `/usr/bin/git` is a developer-tools shim that does not run inside the App Sandbox,
    /// so the binary inside the active developer folder is used.
    static func gitExecutable() throws -> URL {
        var tried: [String] = []
        if let dev = ProcessInfo.processInfo.environment["DEVELOPER_DIR"] { tried.append(dev + "/usr/bin/git") }
        let xctest = Bundle(for: XCTestCase.self).bundlePath
        if let r = xctest.range(of: "/Contents/Developer/") { tried.append(String(xctest[..<r.upperBound]) + "usr/bin/git") }
        tried += [
            "/Applications/Xcode.app/Contents/Developer/usr/bin/git",
            "/Library/Developer/CommandLineTools/usr/bin/git",
            "/opt/homebrew/bin/git",
            "/usr/local/bin/git",
        ]
        for path in tried where FileManager.default.isExecutableFile(atPath: path) {
            return URL(fileURLWithPath: path)
        }
        throw ProbeError.gitNotFound(tried)
    }

    /// Runs git with no system or global config and no global ignore file (AC-WORK-014, YZ-01).
    @discardableResult
    static func git(_ args: [String], in dir: URL, home: URL) throws -> String {
        let p = Process()
        p.executableURL = try gitExecutable()
        p.arguments = [
            "-c", "core.excludesFile=/dev/null",
            "-c", "core.hooksPath=/dev/null",
            "-c", "core.fsmonitor=false",
            "-c", "core.untrackedCache=false",
            "-c", "gc.auto=0",
            "-c", "commit.gpgsign=false",
            "-c", "init.defaultBranch=main",
        ] + args
        p.currentDirectoryURL = dir
        p.environment = [
            "HOME": home.path,
            "XDG_CONFIG_HOME": home.path,
            "GIT_CONFIG_NOSYSTEM": "1",
            "GIT_CONFIG_GLOBAL": "/dev/null",
            "GIT_TERMINAL_PROMPT": "0",
            "GIT_AUTHOR_NAME": "IYAL Test",
            "GIT_AUTHOR_EMAIL": "test@example.invalid",
            "GIT_AUTHOR_DATE": "2026-01-01T00:00:00Z",
            "GIT_COMMITTER_NAME": "IYAL Test",
            "GIT_COMMITTER_EMAIL": "test@example.invalid",
            "GIT_COMMITTER_DATE": "2026-01-01T00:00:00Z",
            "LC_ALL": "C",
            "PATH": "/usr/bin:/bin",
        ]
        let out = Pipe()
        let err = Pipe()
        p.standardOutput = out
        p.standardError = err
        try p.run()
        let data = out.fileHandleForReading.readDataToEndOfFile()
        let errData = err.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        guard p.terminationStatus == 0 else {
            throw ProbeError.git(args, p.terminationStatus, String(decoding: errData, as: UTF8.self))
        }
        return String(decoding: data, as: UTF8.self)
    }

    /// `git status` lines, including ignored and every untracked file. Read-only: no optional index refresh.
    static func gitStatus(_ dir: URL, home: URL) throws -> [String] {
        try git(["--no-optional-locks", "status", "--porcelain=v1", "--ignored", "--untracked-files=all"],
                in: dir, home: home)
            .split(separator: "\n").map(String.init)
    }
}

// MARK: - Fixture

/// Two identical committed Git repositories, one for the app and one for the without-app run.
struct IsolationFixture {
    let parent: URL
    let home: URL
    let scratch: URL
    let app: URL
    let withoutApp: URL
    /// An empty folder outside both repositories, used to move the window away from the workspace.
    let elsewhere: URL

    static let files: [(String, String)] = [
        ("README.md", "# Notes\r\n\r\nFirst line.\r\n"),
        ("notes/2.md", "two\n"),
        ("notes/10.md", "ten\n"),
        ("with space/\u{0BA8}\u{0BC2}\u{0BB2}\u{0BCD}.md", "\u{0B87}\u{0BAF}\u{0BB2}\u{0BCD}\n"),
        ("Cafe\u{0301}.md", "nfd name\n"),
        ("diagram.svg", "<svg xmlns=\"http://www.w3.org/2000/svg\"/>\n"),
        (".hidden/keep.md", "hidden\n"),
    ]

    static func make() throws -> IsolationFixture {
        let fm = FileManager.default
        let parent = fm.temporaryDirectory.appendingPathComponent("iyal-iso-\(UUID().uuidString)")
        let fx = IsolationFixture(
            parent: parent,
            home: parent.appendingPathComponent("home"),
            scratch: parent.appendingPathComponent("scratch"),
            app: parent.appendingPathComponent("with-app/ws"),
            withoutApp: parent.appendingPathComponent("without-app/ws"),
            elsewhere: parent.appendingPathComponent("elsewhere")
        )
        for dir in [fx.home, fx.scratch, fx.app, fx.withoutApp, fx.elsewhere] {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        for root in [fx.app, fx.withoutApp] { try fx.buildRepo(root) }
        return fx
    }

    private func buildRepo(_ root: URL) throws {
        let fm = FileManager.default
        for (rel, text) in Self.files {
            let u = root.appendingPathComponent(rel)
            try fm.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: u)
        }
        let png = root.appendingPathComponent("assets/pic.png")
        try fm.createDirectory(at: png.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0xFF]).write(to: png)
        try fm.createSymbolicLink(atPath: root.appendingPathComponent("notes-link").path, withDestinationPath: "notes")
        try git(["init", "-q", "--template="], root)
        try git(["add", "-A"], root)
        try git(["commit", "-q", "-m", "fixture"], root)
    }

    @discardableResult
    func git(_ args: [String], _ root: URL) throws -> String {
        try WorkspaceIsolationProbe.git(args, in: root, home: home)
    }

    func status(_ root: URL) throws -> [String] { try WorkspaceIsolationProbe.gitStatus(root, home: home) }

    func remove() {
        // Give back write permission taken away by a test so everything can be removed.
        if let e = FileManager.default.enumerator(atPath: parent.path) {
            for case let rel as String in e {
                chmod(parent.appendingPathComponent(rel).path, 0o755)
            }
        }
        try? FileManager.default.removeItem(at: parent)
    }
}

// MARK: - Tests

@MainActor
final class WorkspaceIsolationTests: XCTestCase {
    private var fx: IsolationFixture!
    private var appBefore: IsolationSnapshot = [:]
    private var baseBefore: IsolationSnapshot = [:]

    /// Every test calls this first, with `defer { fx.remove() }`.
    private func start() throws {
        fx = try IsolationFixture.make()
    }

    private func takeBefore() throws {
        appBefore = try WorkspaceIsolationProbe.snapshot(fx.app)
        baseBefore = try WorkspaceIsolationProbe.snapshot(fx.withoutApp)
        XCTAssertEqual(try fx.status(fx.app), [], "fixture must start clean")
        assertNoIgnoreFile(appBefore)
    }

    /// The with-app run must change nothing except `intended` (and D-17 items also seen without the app).
    /// `ignoreFileCheck` is off only in the self-check, where an ignore file is the injected write itself.
    private func violations(intended: Set<String> = [], ignoreFileCheck: Bool = true) throws -> [String] {
        let appAfter = try WorkspaceIsolationProbe.snapshot(fx.app)
        let baseAfter = try WorkspaceIsolationProbe.snapshot(fx.withoutApp)
        if ignoreFileCheck { assertNoIgnoreFile(appAfter) }
        return WorkspaceIsolationProbe.violations(
            app: WorkspaceIsolationProbe.changes(from: appBefore, to: appAfter),
            withoutApp: WorkspaceIsolationProbe.changes(from: baseBefore, to: baseAfter),
            intended: intended,
            appAfter: appAfter,
            withoutAppAfter: baseAfter
        ).map(\.description)
    }

    /// AC-WORK-014: the check must not pass because of an ignore rule.
    private func assertNoIgnoreFile(_ snap: IsolationSnapshot, file: StaticString = #filePath, line: UInt = #line) {
        let ignoreFiles = snap.keys.filter {
            WorkspaceIsolationProbe.lastComponent($0) == ".gitignore" || $0 == ".git/info/exclude"
        }
        XCTAssertEqual(ignoreFiles, [], "no ignore file may exist", file: file, line: line)
    }

    private func openApp() async throws -> WorkspaceModel {
        let model = WorkspaceModel()
        model.open(folder: fx.app)
        await model.loadTask?.value
        XCTAssertFalse(model.tree.rootUnreadable)
        return model
    }

    /// The quarantine mark as text, for failure messages only (it holds flags, a time and an agent name).
    private func quarantine(_ url: URL) -> String {
        let n = getxattr(url.path, "com.apple.quarantine", nil, 0, 0, XATTR_NOFOLLOW)
        guard n > 0 else { return "none" }
        var value = [UInt8](repeating: 0, count: n)
        let r = value.withUnsafeMutableBytes { getxattr(url.path, "com.apple.quarantine", $0.baseAddress, n, 0, XATTR_NOFOLLOW) }
        return r > 0 ? String(decoding: value.prefix(r), as: UTF8.self) : "none"
    }

    private func file(_ model: WorkspaceModel, _ rel: String) throws -> WorkspaceFile {
        try XCTUnwrap(model.files.first { $0.relativePath == rel }, "no \(rel) in \(model.files.map(\.relativePath))")
    }

    // MARK: App-only operations (AC-WORK-008, AC-WORK-009, AC-WORK-014)

    /// Open the folder, browse every row, read every document, reload, then move the window to another folder.
    func testOpenBrowseAndReadWriteNothing() async throws {
        try start()
        defer { fx.remove() }
        try takeBefore()
        let model = try await openApp()
        XCTAssertEqual(model.files.count, 5)
        for f in model.files {
            model.select(f)
            XCTAssertNil(model.errorMessage, f.relativePath)
            XCTAssertEqual(model.selection, f)
        }
        for node in model.tree.allFiles where !node.isMarkdown {
            model.select(node.file)
        }
        for node in model.tree.nodes where node.kind == .folder {
            model.selectRow(node.id)
        }
        model.reload()
        await model.loadTask?.value
        model.open(folder: fx.elsewhere)
        await model.loadTask?.value
        XCTAssertTrue(model.requestClose())

        XCTAssertEqual(try violations(), [])
        XCTAssertEqual(try fx.status(fx.app), [], "git status must list nothing, ignored files included")
    }

    /// Edit a document, then throw the edits away twice (Don't Save on close and on Open Folder).
    func testEditThenDontSaveWritesNothing() async throws {
        try start()
        defer { fx.remove() }
        try takeBefore()
        let model = try await openApp()
        model.select(try file(model, "README.md"))
        model.text = "changed but not saved"
        XCTAssertFalse(model.requestClose())
        XCTAssertEqual(model.resolvePending(.dontSave), .closeWindow)

        model.select(try file(model, "notes/2.md"))
        model.text = "also not saved"
        model.requestOpen(folder: fx.elsewhere)
        XCTAssertNil(model.resolvePending(.dontSave))
        XCTAssertEqual(model.root, fx.elsewhere)

        XCTAssertEqual(try violations(), [])
        XCTAssertEqual(try fx.status(fx.app), [])
    }

    // MARK: Save (AC-WORK-013 part, AC-WORK-009, AC-WORK-014)

    /// Saving changes the saved file only: no temporary, backup, lock or other file stays, and Git shows one change.
    func testSaveChangesOnlyTheSavedDocument() async throws {
        try start()
        defer { fx.remove() }
        let rel = "notes/2.md"
        let newText = "two, edited\n"
        try takeBefore()
        let qBefore = quarantine(fx.app.appendingPathComponent(rel))

        let model = try await openApp()
        model.select(try file(model, rel))
        model.text = newText
        model.save()
        XCTAssertNil(model.errorMessage)
        XCTAssertFalse(model.isEdited)

        // Without app: the same new bytes through the plain system call for a safe replace (Foundation's atomic
        // write), with no IYAL code. CI run 49676807226 showed that a write elsewhere plus rename() gets a
        // different quarantine mark than an atomic replace, so the without-app run uses the same OS call.
        try Data(newText.utf8).write(to: fx.withoutApp.appendingPathComponent(rel), options: .atomic)

        XCTAssertEqual(try Data(contentsOf: fx.app.appendingPathComponent(rel)), Data(newText.utf8))
        let qApp = quarantine(fx.app.appendingPathComponent(rel))
        let qWithout = quarantine(fx.withoutApp.appendingPathComponent(rel))
        XCTAssertEqual(try violations(intended: [rel]), [],
                       "quarantine before \(qBefore), with app \(qApp), without app \(qWithout)")
        XCTAssertEqual(try fx.status(fx.app), [" M \(rel)"])
    }

    /// A save that fails leaves the document as it was and leaves nothing behind in the folder.
    func testFailedSaveLeavesNoResidue() async throws {
        try start()
        defer { fx.remove() }
        let rel = "notes/2.md"
        for root in [fx.app, fx.withoutApp] {
            XCTAssertEqual(chmod(root.appendingPathComponent("notes").path, 0o555), 0)
        }
        try takeBefore()

        let model = try await openApp()
        model.select(try file(model, rel))
        model.text = "cannot be written"
        model.save()
        XCTAssertNotNil(model.errorMessage, "save into a read-only folder must fail")
        XCTAssertTrue(model.isEdited, "the edits stay in the window")

        XCTAssertEqual(try String(contentsOf: fx.app.appendingPathComponent(rel), encoding: .utf8), "two\n")
        XCTAssertEqual(try violations(), [])
    }

    // MARK: The check itself must catch every kind of write (M0-19 exit: fails on an injected marker, E-13)

    private func assertCaught(_ name: String, file: StaticString = #filePath, line: UInt = #line,
                              _ inject: (URL) throws -> Void) throws {
        try takeBefore()
        try inject(fx.app)
        let found = try violations(ignoreFileCheck: false)
        XCTAssertFalse(found.isEmpty, "\(name) was not caught", file: file, line: line)
        fx.remove()
        fx = try IsolationFixture.make()
    }

    func testCheckCatchesInjectedWrites() throws {
        try start()
        defer { fx.remove() }
        let fm = FileManager.default
        try assertCaught("app folder") { root in
            try fm.createDirectory(at: root.appendingPathComponent(".iyal"), withIntermediateDirectories: true)
            try Data("{}".utf8).write(to: root.appendingPathComponent(".iyal/state.json"))
        }
        try assertCaught("file made and removed again") { root in
            let u = root.appendingPathComponent(".iyal.lock")
            try Data().write(to: u)
            try fm.removeItem(at: u)
        }
        try assertCaught("app extended attribute") { root in
            let path = root.appendingPathComponent("README.md").path
            let value: [UInt8] = [1]
            XCTAssertEqual(setxattr(path, "io.github.rmaheedharan.iyal.state", value, value.count, 0, XATTR_NOFOLLOW), 0)
        }
        try assertCaught("file inside .git") { root in
            try Data("x".utf8).write(to: root.appendingPathComponent(".git/iyal-index"))
        }
        try assertCaught("file hidden by an ignore rule") { root in
            try fm.createDirectory(at: root.appendingPathComponent(".git/info"), withIntermediateDirectories: true)
            try Data("cache.db\n".utf8).write(to: root.appendingPathComponent(".git/info/exclude"))
            try Data("x".utf8).write(to: root.appendingPathComponent("cache.db"))
        }
        try assertCaught("allow-listed name made only by the app") { root in
            try Data().write(to: root.appendingPathComponent("notes/.DS_Store"))
        }
        try assertCaught("permission change") { root in
            XCTAssertEqual(chmod(root.appendingPathComponent("README.md").path, 0o600), 0)
        }
        try assertCaught("content change with the same size") { root in
            try Data("TWO\n".utf8).write(to: root.appendingPathComponent("notes/2.md"))
        }
    }

    /// A hidden-but-ignored file also shows in `git status --ignored`, so the Git check is not fooled either.
    func testGitStatusListsIgnoredFiles() throws {
        try start()
        defer { fx.remove() }
        try takeBefore()
        try FileManager.default.createDirectory(at: fx.app.appendingPathComponent(".git/info"), withIntermediateDirectories: true)
        try Data("cache.db\n".utf8).write(to: fx.app.appendingPathComponent(".git/info/exclude"))
        try Data("x".utf8).write(to: fx.app.appendingPathComponent("cache.db"))
        XCTAssertEqual(try fx.status(fx.app), ["!! cache.db"])
    }

    // MARK: D-17 rule: allow-listed only when the OS does the same without the app

    func testAllowListNeedsTheSameChangeWithoutTheApp() {
        func entry(_ xattrs: [String: String] = [:], content: String? = "c") -> IsolationEntry {
            IsolationEntry(kind: "file", mode: 0o644, owner: "1:1", size: 1, flags: 0, mtime: "1", ctime: "1",
                           content: content, acl: nil, xattrs: xattrs)
        }
        let path = "notes/2.md"
        let q = "com.apple.quarantine"
        let added = IsolationChange(path: path, field: .xattrAdded, detail: q)
        let changed = IsolationChange(path: path, field: .xattrChanged, detail: q)
        let ctime = IsolationChange(path: path, field: .ctime)
        let removed = IsolationChange(path: path, field: .xattrRemoved, detail: q)
        let appOwnName = "io.github.rmaheedharan.iyal.x"
        let appOwn = IsolationChange(path: path, field: .xattrAdded, detail: appOwnName)
        let v = WorkspaceIsolationProbe.violations
        let mark = [path: entry([q: "A"])]

        XCTAssertEqual(v([added, ctime], [], [], mark, [path: entry()]), [added, ctime], "no mark without the app")
        XCTAssertEqual(v([added, ctime], [], [], mark, [path: entry([q: "B"])]), [added, ctime], "other value fails")
        XCTAssertEqual(v([added, ctime], [], [], mark, mark), [], "same OS mark without the app: accepted")
        XCTAssertEqual(v([changed, ctime], [], [], mark, mark), [], "same new value without the app: accepted")
        XCTAssertEqual(v([removed], [removed], [], [path: entry()], [path: entry()]), [removed], "removal always fails")
        let own = [path: entry([appOwnName: "A"])]
        XCTAssertEqual(v([appOwn], [appOwn], [], own, own), [appOwn], "not on the allow-list: always fails")

        let ds = "notes/.DS_Store"
        let dsStore = IsolationChange(path: ds, field: .added)
        let notesTime = IsolationChange(path: "notes", field: .mtime)
        let dsSnap = [ds: entry(content: "x")]
        XCTAssertEqual(v([dsStore, notesTime], [], [], dsSnap, [:]), [dsStore, notesTime], "only the app made it")
        XCTAssertEqual(v([dsStore, notesTime], [dsStore], [], dsSnap, [ds: entry(content: "y")]), [dsStore, notesTime],
                       "different content from the OS one fails")
        XCTAssertEqual(v([dsStore, notesTime], [dsStore], [], dsSnap, dsSnap), [])

        let content = IsolationChange(path: path, field: .content)
        let mode = IsolationChange(path: path, field: .mode)
        XCTAssertEqual(v([content, notesTime, mode], [], [path], [:], [:]), [mode], "the saved file may change bytes only")
        XCTAssertEqual(v([IsolationChange(path: "notes/10.md", field: .mtime)], [], [path], [:], [:]).count, 1)
    }
}
