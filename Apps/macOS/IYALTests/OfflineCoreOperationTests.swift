// covers: AC-WORK-004
// M1-14 (Iniya): core work makes no network call, and works with the network unavailable (AC-WORK-004, PR #6
// item 8). Partial evidence: AC-WORK-004 also names diagrams; there is no diagram feature yet, so that part is
// not tested here and the criterion stays `planned`.
//
// How it works (three layers):
// 1. The app that hosts these tests is sandboxed and has no network entitlement (read from the running
//    process's own code signature, so it checks the build that CI really runs).
// 2. Because of that, the OS refuses every network connection from this process. The test proves it: a
//    non-blocking TCP connect to a remote address (192.0.2.1, an RFC 5737 documentation address that is never
//    routed) and to the loopback addresses fails at once with "not permitted". So inside this process the network
//    is unavailable, which is the "Given" of AC-WORK-004.
// 3. With the network unavailable, the core workflow runs: open a folder, create a Markdown file, name it, edit
//    and save it, edit and save an existing file, and open the folder again. Every step must work with no error.
//    During the workflow a URL loading sentinel records any URL request made through the shared URL system, and
//    the process's open internet sockets are compared before and after. Both must show nothing.
// Known limits: the sentinel sees only URL loads that use the globally registered protocol classes (URLSession
// .shared and sessions built after registration that copy them); the socket check sees sockets still open at the
// end, not a socket opened and closed in between. Layer 2 covers both gaps: any such attempt fails in this
// process. The OS-level guarantee depends on the entitlement check in layer 1 staying green.
// So layers 1 and 2 are the guarantee; layer 3 is only a hint. A future call that fails and is swallowed (for
// example NWConnection, or a URLSession built with its own configuration) is not seen by layer 3 (Yazhini, M1-14-F1).
// When `network.client` is added for AI providers, split this test (a no-network build variant or an injected
// offline transport); do not loosen these checks (M1-14-F2).
import Darwin
import Security
import XCTest
@testable import IYAL

/// Records every URL request that reaches the URL loading system and fails it, so nothing is sent.
final class NetworkSentinel: URLProtocol {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var seen: [String] = []

    static var requests: [String] { lock.withLock { seen } }
    static func reset() { lock.withLock { seen.removeAll() } }

    override class func canInit(with request: URLRequest) -> Bool {
        lock.withLock { seen.append(request.url?.absoluteString ?? "<no url>") }
        return true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
    }

    override func stopLoading() {}
}

@MainActor
final class OfflineCoreOperationTests: XCTestCase {
    private var dirs: [URL] = []

    override func setUp() async throws {
        NetworkSentinel.reset()
        URLProtocol.registerClass(NetworkSentinel.self)
    }

    override func tearDown() async throws {
        URLProtocol.unregisterClass(NetworkSentinel.self)
        for dir in dirs { try? FileManager.default.removeItem(at: dir) }
        dirs = []
    }

    private func makeDir(_ files: [String: String]) throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("iyal-offline-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        dirs.append(dir)
        for (rel, text) in files {
            let url = dir.appendingPathComponent(rel)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: url)
        }
        return dir
    }

    private func read(_ url: URL) throws -> String { try String(contentsOf: url, encoding: .utf8) }

    // MARK: Layer 1: no network entitlement

    private static func entitlement(_ key: String) -> Any? {
        guard let task = SecTaskCreateFromSelf(nil) else { return nil }
        return SecTaskCopyValueForEntitlement(task, key as CFString, nil)
    }

    /// The test host is the sandboxed app, and its signature grants no outgoing or incoming network access.
    func testSandboxedAppHasNoNetworkEntitlement() {
        XCTAssertNotNil(ProcessInfo.processInfo.environment["APP_SANDBOX_CONTAINER_ID"],
                        "the test host must be the sandboxed app, or this test proves nothing")
        XCTAssertNotNil(SecTaskCreateFromSelf(nil), "cannot read this process's code signature")
        XCTAssertEqual(Self.entitlement("com.apple.security.app-sandbox") as? Bool, true)
        for key in ["com.apple.security.network.client", "com.apple.security.network.server"] {
            let value = Self.entitlement(key)
            XCTAssertTrue(value == nil || (value as? Bool) == false, "\(key) must be absent or false, is \(String(describing: value))")
        }
    }

    // MARK: Layer 2: the OS refuses network for this process

    /// Starts a non-blocking TCP connect and returns errno (0 means the connect started, so the network is open).
    /// A non-blocking connect never waits, so the test cannot hang.
    private static func connectErrno(family: Int32, address: String, port: UInt16) -> Int32 {
        let fd = socket(family, SOCK_STREAM, IPPROTO_TCP)
        guard fd >= 0 else { return errno }  // a refused socket also means no network
        defer { close(fd) }
        _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK)
        var rc: Int32
        if family == AF_INET6 {
            var sa = sockaddr_in6()
            sa.sin6_len = UInt8(MemoryLayout<sockaddr_in6>.size)
            sa.sin6_family = sa_family_t(AF_INET6)
            sa.sin6_port = port.bigEndian
            guard inet_pton(AF_INET6, address, &sa.sin6_addr) == 1 else { return EINVAL }
            rc = withUnsafePointer(to: &sa) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in6>.size)) }
            }
        } else {
            var sa = sockaddr_in()
            sa.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
            sa.sin_family = sa_family_t(AF_INET)
            sa.sin_port = port.bigEndian
            guard inet_pton(AF_INET, address, &sa.sin_addr) == 1 else { return EINVAL }
            rc = withUnsafePointer(to: &sa) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
            }
        }
        return rc == 0 ? 0 : errno
    }

    /// With no network entitlement, the sandbox refuses a connection to a remote address and to loopback at once.
    /// EINPROGRESS or ECONNREFUSED would mean the connect was allowed to start.
    func testOSRefusesNetworkForThisProcess() {
        let targets: [(Int32, String)] = [(AF_INET, "192.0.2.1"), (AF_INET, "127.0.0.1"), (AF_INET6, "::1")]
        for (family, address) in targets {
            let code = Self.connectErrno(family: family, address: address, port: 9)
            XCTAssertTrue(code == EPERM || code == EACCES,
                          "connect to \(address) must be refused by the sandbox; got \(code) (\(String(cString: strerror(code))))")
        }
    }

    // MARK: Layer 3: the core workflow works offline and makes no network call

    /// Open internet sockets (IPv4 and IPv6) of this process, by descriptor and family.
    private static func internetSockets() -> Set<String> {
        var out: Set<String> = []
        for fd in 0..<getdtablesize() {
            var st = stat()
            guard fstat(fd, &st) == 0, st.st_mode & S_IFMT == S_IFSOCK else { continue }
            var ss = sockaddr_storage()
            var len = socklen_t(MemoryLayout<sockaddr_storage>.size)
            let rc = withUnsafeMutablePointer(to: &ss) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(fd, $0, &len) }
            }
            guard rc == 0, Int32(ss.ss_family) == AF_INET || Int32(ss.ss_family) == AF_INET6 else { continue }
            out.insert("fd \(fd) family \(ss.ss_family)")
        }
        return out
    }

    /// AC-WORK-004 (open, create, edit, save; diagrams not yet built): with the network refused, every core step
    /// works, no URL request is made and no internet socket is left open.
    func testCoreWorkflowWorksOfflineWithNoNetworkCall() async throws {
        let socketsBefore = Self.internetSockets()
        let dir = try makeDir(["notes/a.md": "# A\n\nfirst\n"])

        // Open the folder.
        let model = WorkspaceModel()
        model.open(folder: dir)
        await model.loadTask?.value
        await model.availabilityTask?.value
        XCTAssertNil(model.errorMessage)
        XCTAssertEqual(model.files.map(\.relativePath), ["notes/a.md"])

        // Create a Markdown file and name it.
        model.newMarkdownFile(forRow: nil)
        await model.fileTask?.value
        XCTAssertEqual(model.naming?.id, "Untitled.md")
        model.nameDraft = "Offline"
        _ = model.commitName(fieldHasFocus: true)
        await model.fileTask?.value
        await model.loadTask?.value
        XCTAssertNil(model.naming)
        XCTAssertNil(model.errorMessage)
        XCTAssertEqual(model.selection?.relativePath, "Offline.md")

        // Edit and save the new file.
        model.text = "# Offline\n\nwritten with no network\n"
        model.save()
        XCTAssertNil(model.errorMessage)
        XCTAssertFalse(model.isEdited)
        XCTAssertEqual(try read(dir.appendingPathComponent("Offline.md")), "# Offline\n\nwritten with no network\n")

        // Edit and save an existing file.
        model.selectRow("notes/a.md")
        XCTAssertEqual(model.text, "# A\n\nfirst\n")
        model.text = "# A\n\nfirst\nsecond\n"
        model.save()
        XCTAssertNil(model.errorMessage)
        XCTAssertEqual(try read(dir.appendingPathComponent("notes/a.md")), "# A\n\nfirst\nsecond\n")

        // Open the folder again: both saved documents are there.
        let again = WorkspaceModel()
        again.open(folder: dir)
        await again.loadTask?.value
        XCTAssertEqual(again.files.map(\.relativePath), ["notes/a.md", "Offline.md"])
        again.selectRow("Offline.md")
        XCTAssertEqual(again.text, "# Offline\n\nwritten with no network\n")

        XCTAssertEqual(NetworkSentinel.requests, [], "core work made URL requests")
        XCTAssertEqual(Self.internetSockets().subtracting(socketsBefore), [], "core work left internet sockets open")
    }

    /// The sentinel itself works: a URL request through the shared session is recorded and fails without sending.
    /// Without this, an empty sentinel list in the workflow test would prove nothing.
    func testSentinelRecordsAndBlocksURLRequests() async {
        let url = URL(string: "https://example.invalid/iyal-sentinel")!
        do {
            _ = try await URLSession.shared.data(from: url)
            XCTFail("the sentinel must fail the request")
        } catch {
            XCTAssertEqual((error as? URLError)?.code, .notConnectedToInternet)
        }
        XCTAssertTrue(NetworkSentinel.requests.contains(url.absoluteString), "sentinel saw \(NetworkSentinel.requests)")
    }
}
