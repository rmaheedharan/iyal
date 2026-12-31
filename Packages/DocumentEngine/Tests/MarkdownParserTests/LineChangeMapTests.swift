// covers: AC-WORK-009
// The line change map of the open file against Git HEAD (GIT-GUTTER-1): marks from a diff, and how they move while the
// user types. One test runs the real `git` on a small temporary repository and checks that the moved map equals a fresh one.
import Foundation
import Testing
@testable import MarkdownParser

@Suite struct LineChangeMapTests {
    func map(_ diff: String) -> LineChangeMap { LineChangeMap.make(from: UnifiedDiff.parse(Data(diff.utf8))) }

    @Test func changedAddedAndRemovedLines() {
        let m = map("@@ -1,5 +1,6 @@\n one\n-two\n+TWO\n three\n+new\n four\n-five\n")
        #expect(m.marks == [2: .changed, 4: .added])
        #expect(m.removedBefore == [6], "five was after four, which is line 5; the next line would be 6")
    }

    @Test func moreAddedThanRemovedGivesChangedThenAdded() {
        let m = map("@@ -1,2 +1,4 @@\n one\n-two\n+TWO\n+two b\n+two c\n")
        #expect(m.marks == [2: .changed, 3: .added, 4: .added])
        #expect(m.removedBefore.isEmpty)
    }

    @Test func moreRemovedThanAddedLeavesAPlace() {
        let m = map("@@ -1,4 +1,2 @@\n one\n-two\n-three\n+TWO\n four\n")
        #expect(m.marks == [2: .changed])
        #expect(m.removedBefore == [3])
    }

    @Test func removalsAtTheStartAndAtTheEnd() {
        let start = map("@@ -1,2 +0,0 @@\n-one\n-two\n")
        #expect(start.marks.isEmpty && start.removedBefore == [1])
        let end = map("@@ -2,2 +1,0 @@\n-two\n-three\n")
        #expect(end.marks.isEmpty && end.removedBefore == [2])
    }

    @Test func aNewFileIsAllAdded() {
        let m = map("@@ -0,0 +1,3 @@\n+a\n+b\n+c\n")
        #expect(m.marks == [1: .added, 2: .added, 3: .added] && m.removedBefore.isEmpty)
    }

    @Test func binaryNoNewlineCRLFAndRenameNotes() {
        #expect(map("Binary files a/x.png and b/x.png differ\n").isEmpty)
        let crlf = map("@@ -1,2 +1,2 @@\r\n one\r\n-two\r\n+TWO\r\n\\ No newline at end of file\r\n")
        #expect(crlf.marks == [2: .changed])
        let rename = map("similarity index 90%\nrename from a.md\nrename to b.md\n@@ -1 +1 @@\n-old\n+new\n")
        #expect(rename.marks == [1: .changed])
        #expect(map("").isEmpty)
    }

    @Test func aCutDiffSaysSo() {
        var text = "@@ -1,6000 +1,6000 @@\n"
        for i in 0..<6000 { text += "-a\(i)\n+b\(i)\n" }
        let m = map(text)
        #expect(m.truncated && m.marks.count <= UnifiedDiff.maxLines)
    }

    // MARK: moving with edits

    @Test func linesInsertedAboveMoveTheMarksDown() {
        var m = LineChangeMap(marks: [3: .changed, 5: .added], removedBefore: [7])
        m.textChanged(from: "1\n2\n3\n4\n5\n6\n", to: "1\nnew a\nnew b\n2\n3\n4\n5\n6\n")
        #expect(m.marks == [2: .added, 3: .added, 5: .changed, 7: .added])
        #expect(m.removedBefore == [9])
    }

    @Test func typingInAnUnmarkedLineMarksItChanged() {
        var m = LineChangeMap()
        m.textChanged(from: "a\nb\nc\n", to: "a\nbb\nc\n")
        #expect(m.marks == [2: .changed])
        m.textChanged(from: "a\nbb\nc\n", to: "a\nb\nc\n")   // back to the same words: git would show nothing, the map stays until the next read
        #expect(m.marks == [2: .changed])
    }

    @Test func editingAnAddedLineKeepsItAdded() {
        var m = LineChangeMap(marks: [2: .added])
        m.textChanged(from: "a\nnew\nc\n", to: "a\nnew!\nc\n")
        #expect(m.marks == [2: .added])
    }

    @Test func removingAnAddedLineLeavesNothingAndRemovingAnOldLineLeavesAPlace() {
        var m = LineChangeMap(marks: [2: .added])
        m.textChanged(from: "a\nnew\nc\n", to: "a\nc\n")
        #expect(m.isEmpty)
        var n = LineChangeMap()
        n.textChanged(from: "a\nb\nc\n", to: "a\nc\n")
        #expect(n.marks.isEmpty && n.removedBefore == [2])
        n.textChanged(from: "a\nc\n", to: "x\na\nc\n")
        #expect(n.marks == [1: .added] && n.removedBefore == [3])
    }

    @Test func aLineEditIsTheSmallestBlockOfLines() {
        let e = LineChangeMap.lineEdit(from: "a\nb\nc\nd\n", to: "a\nB\nB2\nd\n")
        #expect(e?.range == 2..<4 && e?.newCount == 2)
        #expect(LineChangeMap.lineEdit(from: "same", to: "same") == nil)
        let top = LineChangeMap.lineEdit(from: "", to: "x")
        #expect(top?.range == 1..<2 && top?.newCount == 1)
    }

    // MARK: real git

    @Test func aRealGitRepositoryAndTheMovedMapAgreeWithAFreshOne() throws {
        guard FileManager.default.isExecutableFile(atPath: "/usr/bin/git") else { return }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("iyal-lcm-\(UUID().uuidString)")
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
        func fresh(_ text: String) throws -> LineChangeMap {
            try Data(text.utf8).write(to: dir.appendingPathComponent("n.md"))
            return LineChangeMap.make(from: UnifiedDiff.parse(try git("diff", "--no-color", "--no-ext-diff", "--no-textconv", "--unified=0", "HEAD", "--", "n.md")))
        }
        let head = (1...12).map { "line \($0)" }.joined(separator: "\n") + "\n"
        _ = try git("init", "-q")
        try Data(head.utf8).write(to: dir.appendingPathComponent("n.md"))
        _ = try git("add", "n.md"); _ = try git("commit", "-q", "-m", "first")
        #expect(try fresh(head).isEmpty)

        // Edit step by step; after each step the moved map must equal what git says about the text now.
        var text = head
        var moved = LineChangeMap()
        let steps: [(String) -> String] = [
            { $0.replacingOccurrences(of: "line 3\n", with: "line three\n") },          // a changed line
            { $0.replacingOccurrences(of: "line 8\n", with: "line 8\nbrand new\n") },   // an added line
            { "top\n" + $0 },                                                          // a line at the start
            { $0.replacingOccurrences(of: "line 11\n", with: "") },                     // a removed line
        ]
        for step in steps {
            let next = step(text)
            moved.textChanged(from: text, to: next)
            text = next
            let real = try fresh(text)
            #expect(moved.marks == real.marks, "marks after \(text.split(separator: "\n").count) lines")
            #expect(moved.removedBefore == real.removedBefore)
        }
    }
}
