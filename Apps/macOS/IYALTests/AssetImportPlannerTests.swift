// covers: AC-DOC-004
// NEXT-06: the asset import plan gives safe unique names inside the assets folder, a portable relative path and the
// Markdown to insert. It reads names only and never touches the disk.
import XCTest
@testable import IYAL

final class AssetImportPlannerTests: XCTestCase {
    private func plan(_ names: [String], doc: String = "", existing: Set<String> = []) -> AssetImportPlan {
        AssetImportPlanner.plan(sources: names.map { AssetImportSource(name: $0) }, documentFolder: doc, existingNames: existing)
    }

    func testPictureAndOtherFileGetPathsAndMarkdown() {
        let p = plan(["My Photo.PNG", "Report (final).pdf"], doc: "notes/2026")
        XCTAssertEqual(p.items.map(\.fileName), ["My-Photo.png", "Report-(final).pdf"])
        XCTAssertEqual(p.items[0].workspacePath, "assets/My-Photo.png")
        XCTAssertEqual(p.items[0].relativePath, "../../assets/My-Photo.png")
        XCTAssertEqual(p.items[0].markdown, "![My Photo](../../assets/My-Photo.png)")
        XCTAssertTrue(p.items[0].isImage)
        XCTAssertEqual(p.items[1].markdown, "[Report-\\(final\\).pdf](../../assets/Report-%28final%29.pdf)")
        XCTAssertFalse(p.items[1].isImage)
        XCTAssertEqual(plan(["a.png"]).items[0].relativePath, "assets/a.png")
    }

    func testClashesIgnoreCaseAndUnicodeFormAndTheBatch() {
        let p = plan(["Photo.png", "photo.PNG", "PHOTO.png", "other.png"], existing: ["PHOTO.png".lowercased(), "Other.png"])
        XCTAssertEqual(p.items.map(\.fileName), ["Photo-2.png", "photo-3.png", "PHOTO-4.png", "other-2.png"])
        // "é" as one character and as "e" plus an accent are the same name.
        let q = plan(["caf\u{E9}.png", "cafe\u{301}.png"])
        XCTAssertEqual(q.items.count, 2)
        XCTAssertEqual(Set(q.items.map { AssetImportPlanner.fold($0.fileName) }).count, 2)
    }

    func testUnsafeNamesBecomeSafe() {
        XCTAssertEqual(plan(["a/b\\c:d*e?.png"]).items[0].fileName, "c-d-e.png")
        XCTAssertEqual(plan(["../../etc/passwd"]).items[0].fileName, "passwd")
        XCTAssertEqual(plan(["con.png"]).items[0].fileName, "con-file.png")
        XCTAssertEqual(plan(["...png"]).refused.first?.reason, .hiddenFile)
        XCTAssertEqual(plan([".DS_Store"]).refused.first?.reason, .hiddenFile)
        XCTAssertEqual(plan(["   "]).refused.first?.reason, .emptyName)
        XCTAssertEqual(plan(["\u{202E}\u{0007}.png"]).items[0].fileName, "file.png")
        XCTAssertEqual(plan(["a  b\t\nc.txt"]).items[0].fileName, "a-b-c.txt")
        XCTAssertEqual(plan(["noext"]).items[0].fileName, "noext")
        XCTAssertEqual(plan(["x.tar.GZ"]).items[0].fileName, "x.tar.gz")
    }

    func testTamilNamesStayReadable() {
        let p = plan(["இயல் படம்.jpg"], doc: "குறிப்புகள்")
        XCTAssertEqual(p.items[0].fileName, "இயல்-படம்.jpg")
        XCTAssertEqual(p.items[0].relativePath, "../assets/இயல்-படம்.jpg")
        XCTAssertEqual(p.items[0].markdown, "![இயல் படம்](../assets/இயல்-படம்.jpg)")
    }

    func testPathsStayInsideTheWorkspaceAndMarkdownIsSafe() {
        let sources = [AssetImportSource(name: "a.png")]
        for bad in ["../outside", "a/../../b", "/etc", "a\\b"] {
            let p = AssetImportPlanner.plan(sources: sources, assetsFolder: bad)
            XCTAssertTrue(p.items.isEmpty, bad)
            XCTAssertEqual(p.refused.first?.reason, .badFolder, bad)
        }
        XCTAssertEqual(AssetImportPlanner.plan(sources: sources, documentFolder: "../x").refused.first?.reason, .badFolder)
        let ok = AssetImportPlanner.plan(sources: sources, assetsFolder: "media/./pics", documentFolder: "x/y")
        XCTAssertEqual(ok.items[0].workspacePath, "media/pics/a.png")
        XCTAssertEqual(ok.items[0].relativePath, "../../media/pics/a.png")
        XCTAssertEqual(plan(["a&b.png"]).items[0].relativePath, "assets/a%26b.png")
        XCTAssertEqual(plan(["com9.txt", "LPT7.txt", "com10.txt"]).items.map(\.fileName), ["com9-file.txt", "LPT7-file.txt", "com10.txt"])
        let q = plan(["a](javascript:alert(1)) [x.png", "[b]*c*_d_.png"])
        XCTAssertFalse(q.items[0].markdown.contains("](javascript"))
        XCTAssertEqual(q.items[1].markdown, "![\\[b\\] c d](assets/%5Bb%5D-c-_d_.png)")
    }

    func testFoldersLimitsAndLongNames() {
        let mixed = AssetImportPlanner.plan(sources: [AssetImportSource(name: "dir", isDirectory: true), AssetImportSource(name: "a.png")])
        XCTAssertEqual(mixed.refused.first?.reason, .folder)
        XCTAssertEqual(mixed.items.map(\.sourceIndex), [1])
        let many = AssetImportPlanner.plan(sources: (0..<130).map { AssetImportSource(name: "f\($0).png") })
        XCTAssertEqual(many.items.count, AssetImportPlanner.maxFiles)
        XCTAssertEqual(many.refused.count, 30)
        let long = plan([String(repeating: "இ", count: 500) + ".png"])
        XCTAssertLessThanOrEqual(long.items[0].fileName.utf8.count, AssetImportPlanner.maxStemBytes + 4)
        XCTAssertEqual(AssetImportPlanner.plan(sources: []).items.count, 0)
    }
}
