// covers: AC-WORK-009
// The reader of `git diff` text (GIT-1): lines, numbers, renames, binary files, no newline at the end, Tamil text,
// hostile headers and the limits. One test runs the real `git` on a small temporary repository.
import Foundation
import Testing
@testable import MarkdownParser

@Suite struct UnifiedDiffTests {
    func parse(_ s: String) -> UnifiedDiff { UnifiedDiff.parse(Data(s.utf8)) }

    @Test func linesAndNumbers() {
        let d = parse("diff --git a/n.md b/n.md\nindex 111..222 100644\n--- a/n.md\n+++ b/n.md\n@@ -1,3 +1,3 @@ title\n one\n-two\n+TWO\n three\n")
        #expect(d.lines.map(\.kind) == [.hunk, .context, .removed, .added, .context])
        #expect(d.lines[1].oldNumber == 1 && d.lines[1].newNumber == 1)
        #expect(d.lines[2].oldNumber == 2 && d.lines[2].newNumber == nil)
        #expect(d.lines[3].newNumber == 2 && d.lines[3].text == "TWO")
        #expect(d.lines[4].oldNumber == 3 && d.lines[4].newNumber == 3)
        #expect(d.added == 1 && d.removed == 1 && !d.truncated && !d.isBinary)
    }

    @Test func aRemovedLineThatLooksLikeAHeaderIsStillARemovedLine() {
        let d = parse("@@ -1,2 +1,2 @@\n--- not a header\n+++ not a header\n same\n")
        #expect(d.lines.map(\.kind) == [.hunk, .removed, .added, .context])
        #expect(d.lines[1].text == "-- not a header")
    }

    @Test func renameNewFileAndNoNewline() {
        let d = parse("diff --git a/a.md b/b.md\nsimilarity index 90%\nrename from a.md\nrename to b.md\nindex 1..2 100644\n--- a/a.md\n+++ b/b.md\n@@ -1 +1 @@\n-old\n\\ No newline at end of file\n+new\n\\ No newline at end of file\n")
        #expect(d.lines.map(\.kind) == [.note, .note, .note, .hunk, .removed, .noNewline, .added, .noNewline])
        #expect(d.lines[0].text == "similarity index 90%")
        #expect(d.lines[5].text == "No newline at end of file")
    }

    @Test func binaryFileHasNoLines() {
        let d = parse("diff --git a/x.png b/x.png\nindex 1..2 100644\nBinary files a/x.png and b/x.png differ\n")
        #expect(d.isBinary)
        #expect(d.lines.count == 1 && d.lines[0].kind == .note)
    }

    @Test func tamilCRLFAndEmptyContextLine() {
        let d = parse("@@ -1,3 +1,3 @@\r\n தமிழ்\r\n-பழைய\r\n+புதிய\r\n\n")
        #expect(d.lines.map(\.text) == ["@@ -1,3 +1,3 @@", "தமிழ்", "பழைய", "புதிய"])
        // A context line that is only a space is kept; the stray empty line after the counts ran out is dropped.
        let e = parse("@@ -1,2 +1,2 @@\n a\n \n")
        #expect(e.lines.map(\.kind) == [.hunk, .context, .context])
    }

    @Test func hostileHeadersAreBounded() {
        let d = parse("@@ -1,999999999999 +1,999999999999 @@\n a\n")
        #expect(d.lines.count == 2)
        #expect(UnifiedDiff.hunkCounts("@@ nonsense @@").oldCount == 0)
        #expect(UnifiedDiff.hunkCounts("@@ -a,b +c,d @@").oldCount == 0)
        #expect(UnifiedDiff.parse(Data([0x40, 0x40, 0x20, 0xFF, 0xFE, 0x0A])).lines.count <= 1)
    }

    @Test func limitsCutLongDiffsAndLongLines() {
        var s = "@@ -1,9000 +1,9000 @@\n"
        for i in 0..<(UnifiedDiff.maxLines + 10) { s += " line \(i)\n" }
        let d = parse(s)
        #expect(d.lines.count == UnifiedDiff.maxLines && d.truncated)
        let long = parse("@@ -0,0 +1 @@\n+" + String(repeating: "x", count: 5000) + "\n")
        #expect(long.lines[1].text.count == UnifiedDiff.maxLineCharacters + 1 && long.truncated)
    }

    @Test func aRealGitRepositoryGivesWhatTheReaderExpects() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("iyal-udiff-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        func git(_ args: String...) throws -> Data {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/git")
            p.arguments = ["-C", dir.path, "-c", "user.name=T", "-c", "user.email=t@example.com", "-c", "commit.gpgsign=false"] + args
            p.environment = ["PATH": "/usr/bin:/bin", "HOME": dir.path, "GIT_CONFIG_NOSYSTEM": "1"]
            let out = Pipe(); p.standardOutput = out; p.standardError = Pipe()
            try p.run()
            let data = out.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit()
            return data
        }
        guard FileManager.default.isExecutableFile(atPath: "/usr/bin/git") else { return }
        _ = try git("init", "-q")
        try Data("one\ntwo\nதமிழ்\n".utf8).write(to: dir.appendingPathComponent("n.md"))
        _ = try git("add", "n.md"); _ = try git("commit", "-q", "-m", "first")
        try Data("one\nTWO\nதமிழ்\nlast".utf8).write(to: dir.appendingPathComponent("n.md"))
        let d = UnifiedDiff.parse(try git("diff", "--no-color", "--no-ext-diff", "--no-textconv", "HEAD", "--", "n.md"))
        #expect(d.lines.map(\.kind) == [.hunk, .context, .removed, .added, .context, .added, .noNewline])
        #expect(d.lines[3].text == "TWO" && d.lines[5].text == "last")
    }
}
