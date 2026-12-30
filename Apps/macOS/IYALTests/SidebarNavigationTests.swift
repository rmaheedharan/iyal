// covers: AC-WORK-010
// covers: AC-WORK-011
// SIDEBAR-NAV-1: ancestors of a path, Reveal, and the saved list of open folders.
import XCTest
@testable import IYAL

final class SidebarNavigationTests: XCTestCase {
    func testAncestorsOfANestedFileAreListedOutermostFirst() {
        XCTAssertEqual(SidebarNavigation.ancestors(of: "a/b/c.md"), ["a", "a/b"])
    }

    func testAFileInTheRootHasNoAncestors() {
        XCTAssertEqual(SidebarNavigation.ancestors(of: "c.md"), [])
        XCTAssertEqual(SidebarNavigation.ancestors(of: ""), [])
    }

    func testTamilAndSpacedNamesStayWhole() {
        XCTAssertEqual(SidebarNavigation.ancestors(of: "குறிப்புகள்/my notes/நாள் 1.md"), ["குறிப்புகள்", "குறிப்புகள்/my notes"])
    }

    func testRevealOpensEveryFolderAboveAndKeepsTheOthersOpen() {
        let all: Set<String> = ["a", "a/b", "a/b/c.md", "z"]
        let result = SidebarNavigation.revealed("a/b/c.md", opening: ["z"], exists: { all.contains($0) })
        XCTAssertEqual(result, ["z", "a", "a/b"])
    }

    func testRevealOfAPathThatNoLongerExistsChangesNothing() {
        XCTAssertNil(SidebarNavigation.revealed("gone/x.md", opening: ["a"], exists: { _ in false }))
        XCTAssertNil(SidebarNavigation.revealed("", opening: [], exists: { _ in true }))
    }

    func testRestoredKeepsOnlyFoldersThatStillExist() {
        let existing: Set<String> = ["a", "a/b"]
        XCTAssertEqual(SidebarNavigation.restored(["a", "a/b", "old", "a/b"], exists: { existing.contains($0) }), ["a", "a/b"])
    }

    func testTheLibraryRoundTripsAndKeepsSortedPaths() throws {
        var lib = OpenFoldersLibrary()
        lib.set(["b", "a"], for: "/w")
        let back = OpenFoldersLibrary.decoded(from: try lib.encoded())
        XCTAssertEqual(back.folders(for: "/w"), ["a", "b"])
        XCTAssertEqual(back, lib)
    }

    func testAnEmptySetRemovesTheWorkspace() {
        var lib = OpenFoldersLibrary()
        lib.set(["a"], for: "/w")
        lib.set([], for: "/w")
        XCTAssertEqual(lib.folders(for: "/w"), [])
        XCTAssertTrue(lib.order.isEmpty)
    }

    func testDamagedDataGivesAnEmptyLibraryAndIsNotNewer() {
        let junk = Data("not json".utf8)
        XCTAssertEqual(OpenFoldersLibrary.decoded(from: junk), OpenFoldersLibrary())
        XCTAssertFalse(OpenFoldersLibrary.isNewer(junk))
    }

    func testANewerFileIsReportedAndNotUsed() {
        let newer = Data(#"{"version": 99, "workspaces": {"/w": ["a"]}, "order": ["/w"]}"#.utf8)
        XCTAssertTrue(OpenFoldersLibrary.isNewer(newer))
        XCTAssertEqual(OpenFoldersLibrary.decoded(from: newer), OpenFoldersLibrary())
    }

    func testLimitsOnWorkspacesAndPaths() {
        var lib = OpenFoldersLibrary()
        for i in 0..<(OpenFoldersLibrary.maxWorkspaces + 5) { lib.set(["a"], for: "/w\(i)") }
        XCTAssertEqual(lib.workspaces.count, OpenFoldersLibrary.maxWorkspaces)
        XCTAssertNil(lib.workspaces["/w0"])
        lib.set(Set((0..<(OpenFoldersLibrary.maxPaths + 50)).map { "f\($0)" }), for: "/big")
        XCTAssertEqual(lib.folders(for: "/big").count, OpenFoldersLibrary.maxPaths)
    }
}
