// covers: AC-IO-001
// The task list across the workspace (R6-09, FR-WS-007, FR-DOC-005). Pure and read only.
import Testing
@testable import MarkdownParser

@Suite struct TaskIndexTests {
    private func doc(_ path: String, _ text: String) -> TaskIndex.Document { .init(path: path, text: text) }

    @Test func threeOpenAndTwoDoneOverTwoFiles() {
        let a = doc("a.md", "# A\n- [ ] one\n- [x] two\n- [ ] three\n")
        let b = doc("notes/b.md", "text\n\n* [X] four\n+ [ ] five\n- not a task\n")
        let r = TaskIndex.index([a, b])
        #expect(r.totalOpen == 3 && r.totalDone == 2)
        #expect(r.files == [.init(path: "a.md", open: 2, done: 1), .init(path: "notes/b.md", open: 1, done: 1)])
        #expect(r.openTasks.map(\.text) == ["one", "three", "five"])
    }

    @Test func eachTaskHasItsFileLineAndText() {
        let r = TaskIndex.index([doc("a.md", "# A\n\n- [ ]  buy milk  \n1. [x] call\n2) [ ] write\n")])
        #expect(r.tasks == [
            .init(path: "a.md", line: 3, text: "buy milk", isDone: false),
            .init(path: "a.md", line: 4, text: "call", isDone: true),
            .init(path: "a.md", line: 5, text: "write", isDone: false),
        ])
    }

    @Test func aTaskInAFenceIsNotCounted() {
        let text = "```\n- [ ] in a fence\n```\n~~~md\n- [x] tilde fence\n~~~\n- [ ] real\n"
        #expect(TaskIndex.tasks(in: text, path: "f.md").map(\.text) == ["real"])
    }

    @Test func aLongerFenceNeedsALongerClose() {
        let text = "````\n```\n- [ ] still inside\n```\n````\n- [ ] out\n"
        #expect(TaskIndex.tasks(in: text, path: "f.md").map(\.text) == ["out"])
    }

    @Test func frontMatterIsSkipped() {
        let text = "---\ntitle: x\n- [ ] in front matter\n---\n- [ ] body\n"
        #expect(TaskIndex.tasks(in: text, path: "f.md").map(\.line) == [5])
    }

    @Test func aDashesLineThatIsNotFirstIsNotFrontMatter() {
        let text = "intro\n---\n- [ ] after a rule\n"
        #expect(TaskIndex.tasks(in: text, path: "f.md").map(\.text) == ["after a rule"])
    }

    @Test func blockQuoteLinesAreNotCounted() {
        #expect(TaskIndex.tasks(in: "> - [ ] quoted\n- [ ] plain\n", path: "f.md").map(\.text) == ["plain"])
    }

    @Test func nestedTasksCountButAnIndentedCodeBlockDoesNot() {
        let nested = "- [ ] parent\n    - [ ] child\n"
        #expect(TaskIndex.tasks(in: nested, path: "f.md").map(\.text) == ["parent", "child"])
        let code = "A paragraph.\n\n    - [ ] code, not a task\n"
        #expect(TaskIndex.tasks(in: code, path: "f.md").isEmpty)
    }

    @Test func crlfAndLoneCrGiveTheRightLineNumbers() {
        #expect(TaskIndex.tasks(in: "a\r\n- [ ] x\r\n- [x] y", path: "f.md").map(\.line) == [2, 3])
        #expect(TaskIndex.tasks(in: "a\r- [ ] x\r- [x] y", path: "f.md").map(\.line) == [2, 3])
    }

    @Test func notTasks() {
        let text = "- [] empty box\n- [y] odd mark\n-[ ] no space\n- [ ]text\n[ ] no list\n- [ ] ok\n"
        #expect(TaskIndex.tasks(in: text, path: "f.md").map(\.text) == ["ok"])
    }

    @Test func filesWithoutTasksAreNotListedAndAnEmptyIndexIsEmpty() {
        let r = TaskIndex.index([doc("a.md", "no tasks\n"), doc("b.md", "")])
        #expect(r.files.isEmpty && r.tasks.isEmpty && r.totalOpen == 0 && r.totalDone == 0)
        #expect(TaskIndex.index([]).tasks.isEmpty)
    }

    @Test func tamilTextIsKept() {
        #expect(TaskIndex.tasks(in: "- [ ] பால் வாங்க\n", path: "f.md").map(\.text) == ["பால் வாங்க"])
    }

    @Test func aFrontMatterThatNeverClosesIsNotFrontMatter() {
        let r = TaskIndex.tasks(in: "---\n- [ ] still a task\n", path: "a.md")
        #expect(r.map(\.line) == [2])
    }

    @Test func aLeadingByteOrderMarkIsIgnored() {
        #expect(TaskIndex.tasks(in: "\u{FEFF}- [ ] first\n", path: "a.md").map(\.line) == [1])
        #expect(TaskIndex.tasks(in: "\u{FEFF}---\ntitle: x\n---\n- [x] b\n", path: "a.md").map(\.line) == [4])
    }
}
