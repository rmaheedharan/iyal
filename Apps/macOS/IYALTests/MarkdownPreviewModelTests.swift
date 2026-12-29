// covers: AC-DOC-003, AC-DOC-004
// PREVIEW-1: the preview pane reads text only. Tables and images show; unknown things stay as source; nothing outside
// the open folder is read; no remote image is fetched; unsafe links lose their link.
import XCTest
@testable import IYAL

final class MarkdownPreviewModelTests: XCTestCase {
    private func blocks(_ text: String) -> [PreviewBlock] { MarkdownPreviewModel.document(from: text).blocks }

    func testHeadingsParagraphsAndSetext() {
        XCTAssertEqual(blocks("# One\nbody line\nmore\n\n## Two ##\n\nTitle\n=====\nSub\n---"), [
            .heading(level: 1, text: "One"),
            .paragraph(text: "body line\nmore"),
            .heading(level: 2, text: "Two"),
            .heading(level: 1, text: "Title"),
            .heading(level: 2, text: "Sub"),
        ])
        XCTAssertEqual(blocks("#hashtag"), [.paragraph(text: "#hashtag")])
    }

    func testFrontMatterIsKeptAsSource() {
        XCTAssertEqual(blocks("---\ntitle: x\n---\n# A"), [
            .source(label: "Front matter, kept as is", text: "title: x"),
            .heading(level: 1, text: "A"),
        ])
        // No closer: it is a rule, not front matter.
        XCTAssertEqual(blocks("---\ntext"), [.rule, .paragraph(text: "text")])
    }

    func testCodeAndMermaid() {
        XCTAssertEqual(blocks("```swift\nlet a = 1\n# not heading\n```\n~~~\nplain\n~~~"), [
            .code(language: "swift", text: "let a = 1\n# not heading"),
            .code(language: nil, text: "plain"),
        ])
        XCTAssertEqual(blocks("```mermaid\nflowchart TD\n A-->B\n```"), [.diagram(source: "flowchart TD\n A-->B")])
        // An unclosed fence runs to the end and nothing is dropped.
        XCTAssertEqual(blocks("```\nopen"), [.code(language: nil, text: "open")])
    }

    func testListsNumbersTasksAndNesting() {
        let result = blocks("- a\n- [x] done\n- [ ] todo\n  - inner\n- last")
        guard case .list(let items) = result.first else { return XCTFail("no list") }
        XCTAssertEqual(items.map(\.text), ["a", "done", "todo", "inner", "last"])
        XCTAssertEqual(items.map(\.depth), [0, 0, 0, 1, 0])
        XCTAssertEqual(items.map(\.checked), [nil, true, false, nil, nil])
        guard case .list(let numbered) = blocks("3. c\n1. d\n1) e").first else { return XCTFail("no list") }
        XCTAssertEqual(numbered.map(\.marker), ["3.", "4.", "5."])
        // A continuation line joins the item.
        guard case .list(let joined) = blocks("- one\n  two").first else { return XCTFail("no list") }
        XCTAssertEqual(joined.map(\.text), ["one two"])
        XCTAssertEqual(blocks("* * *"), [.rule])
    }

    func testGitHubAlertsBecomeCallouts() {
        XCTAssertEqual(blocks("> [!WARNING]\n> Careful\n> now\n\n> [!note]\n> low case"), [
            .callout(kind: .warning, blocks: [.paragraph(text: "Careful\nnow")]),
            .callout(kind: .note, blocks: [.paragraph(text: "low case")]),
        ])
        // Not alerts: unknown word, text after the tag, or a tag that is not on the first line.
        XCTAssertEqual(blocks("> [!OTHER]\n> x"), [.quote(blocks: [.paragraph(text: "[!OTHER]\nx")])])
        XCTAssertEqual(blocks("> text\n> [!NOTE]"), [.quote(blocks: [.paragraph(text: "text\n[!NOTE]")])])
    }

    func testAListMayInterruptAParagraph() {
        guard case .paragraph(let lead) = blocks("Intro\n- a\n- b")[0], case .list(let items) = blocks("Intro\n- a\n- b")[1] else {
            return XCTFail("expected paragraph then list")
        }
        XCTAssertEqual(lead, "Intro")
        XCTAssertEqual(items.map(\.text), ["a", "b"])
        // Only an ordered list that starts at 1 may interrupt; "2." stays text.
        XCTAssertEqual(blocks("Year\n2. not a list"), [.paragraph(text: "Year\n2. not a list")])
        XCTAssertEqual(blocks("Intro\n1. first").count, 2)
    }

    func testARuleNearTheTopIsNotFrontMatter() {
        XCTAssertEqual(blocks("---\nJust a sentence here\n---\nmore"), [
            .rule, .heading(level: 2, text: "Just a sentence here"), .paragraph(text: "more"),  // setext heading, as CommonMark reads it
        ])
        XCTAssertEqual(blocks("---\nJust a sentence here\n---\nmore").first, .rule)
        XCTAssertEqual(blocks("---\n---\ntext").first, .source(label: "Front matter, kept as is", text: ""))
    }

    func testFootnotesMoveToTheEndNumberedByFirstUse() {
        let text = "Claim[^a] and more[^b] and again[^a] and none[^zz] and `[^b]` in code.\n\n[^b]: Second note\n\n[^a]: First note\n  continues\n\nLast paragraph"
        XCTAssertEqual(blocks(text), [
            .paragraph(text: "Claim\u{00B9} and more\u{00B2} and again\u{00B9} and none[^zz] and `[^b]` in code."),
            .paragraph(text: "Last paragraph"),
            .footnotes(items: [
                PreviewFootnote(number: 1, id: "a", text: "First note continues"),
                PreviewFootnote(number: 2, id: "b", text: "Second note"),
            ]),
        ])
        // No definitions: nothing changes.
        XCTAssertEqual(blocks("Text[^x]."), [.paragraph(text: "Text[^x].")])
        // A note that is never used still shows, after the used ones. Two digit numbers work.
        let many = (1...11).map { "[^n\($0)]: note \($0)" }.joined(separator: "\n\n") + "\n\nsee[^n11] and[^n2]"
        guard case .paragraph(let see) = blocks(many).first(where: { if case .paragraph = $0 { return true }; return false })! else { return XCTFail() }
        XCTAssertEqual(see, "see\u{00B9} and\u{00B2}")
        guard case .footnotes(let items) = blocks(many).last! else { return XCTFail() }
        XCTAssertEqual(items.count, 11)
        XCTAssertEqual(items.prefix(2).map(\.id), ["n11", "n2"])
    }

    func testQuoteNests() {
        XCTAssertEqual(blocks("> # T\n> text\n>\n> > deep"), [
            .quote(blocks: [.heading(level: 1, text: "T"), .paragraph(text: "text"),
                            .quote(blocks: [.paragraph(text: "deep")])]),
        ])
    }

    func testTableWithAlignmentsAndRaggedRows() {
        let text = "| Name | Qty | Note |\n|:--|--:|:-:|\n| a | 1 |\n| b \\| c | 2 | x | extra |\n\nafter"
        XCTAssertEqual(blocks(text), [
            .table(header: ["Name", "Qty", "Note"], alignments: [.leading, .trailing, .center],
                   rows: [["a", "1", ""], ["b | c", "2", "x"]]),
            .paragraph(text: "after"),
        ])
        // No pipes at the edges, and a delimiter with a different column count is not a table.
        XCTAssertEqual(blocks("a | b\n--|--\n1 | 2"), [.table(header: ["a", "b"], alignments: [.leading, .leading], rows: [["1", "2"]])])
        XCTAssertEqual(blocks("a | b\n--|--|--\n1 | 2"), [.paragraph(text: "a | b\n--|--|--\n1 | 2")])
    }

    func testTamilAndEmojiPassThrough() {
        XCTAssertEqual(blocks("# தமிழ் 😀\n\nவணக்கம்"), [.heading(level: 1, text: "தமிழ் 😀"), .paragraph(text: "வணக்கம்")])
    }

    func testHtmlIsSourceNotDrawn() {
        XCTAssertEqual(blocks("<div onclick=\"x()\">\nhi\n</div>\n\ntext"), [
            .source(label: "HTML", text: "<div onclick=\"x()\">\nhi\n</div>"), .paragraph(text: "text"),
        ])
    }

    func testCRLFAndLimits() {
        XCTAssertEqual(blocks("# A\r\n\r\ntext\r\n"), [.heading(level: 1, text: "A"), .paragraph(text: "text")])
        let big = String(repeating: "x", count: MarkdownPreviewModel.maxUnits + 1)
        let doc = MarkdownPreviewModel.document(from: big)
        XCTAssertTrue(doc.truncated)
        XCTAssertTrue(doc.blocks.isEmpty)
        let many = String(repeating: "# h\n", count: MarkdownPreviewModel.maxBlocks + 10)
        let capped = MarkdownPreviewModel.document(from: many)
        XCTAssertTrue(capped.truncated)
        XCTAssertEqual(capped.blocks.count, MarkdownPreviewModel.maxBlocks)
    }

    func testStandaloneImage() {
        XCTAssertEqual(blocks("![A cat](img/cat.png)"), [.image(alt: "A cat", source: "img/cat.png", title: nil)])
        XCTAssertEqual(blocks("![A](<my pic.png> \"Title\")"), [.image(alt: "A", source: "my pic.png", title: "Title")])
        // Text around the image keeps it a normal paragraph.
        XCTAssertEqual(blocks("see ![A](a.png) here"), [.paragraph(text: "see ![A](a.png) here")])
    }

    // MARK: Image paths

    private func tempFolder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("preview-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url.appendingPathComponent("docs"), withIntermediateDirectories: true)
        return url
    }

    func testImagePathStaysInsideTheWorkspace() throws {
        let root = try tempFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        let docs = root.appendingPathComponent("docs")
        func resolve(_ s: String) -> PreviewImageSource { PreviewImagePath.resolve(s, documentFolder: docs, workspaceRoot: root) }
        let real = root.resolvingSymlinksInPath()
        XCTAssertEqual(resolve("a.png"), .file(real.appendingPathComponent("docs/a.png")))
        XCTAssertEqual(resolve("../pics/b.JPG?x=1#y"), .file(real.appendingPathComponent("pics/b.JPG")))
        XCTAssertEqual(resolve("/pics/c.png"), .file(real.appendingPathComponent("pics/c.png")))   // root relative
        XCTAssertEqual(resolve("my%20pic.png"), .file(real.appendingPathComponent("docs/my pic.png")))
        XCTAssertEqual(resolve("../../outside.png"), .outsideWorkspace)
        XCTAssertEqual(resolve("%2E%2E/%2E%2E/outside.png"), .outsideWorkspace)
        XCTAssertEqual(resolve("https://example.com/a.png"), .remote("https://example.com/a.png"))
        XCTAssertEqual(resolve("//example.com/a.png"), .remote("//example.com/a.png"))
        XCTAssertEqual(resolve("file:///etc/passwd"), .remote("file:///etc/passwd"))
        XCTAssertEqual(resolve("data:image/png;base64,AAAA"), .remote("data:image/png;base64,AAAA"))
        XCTAssertEqual(resolve("logo.svg"), .unsupported("SVG preview comes later"))
        XCTAssertEqual(resolve("notes.txt"), .unsupported("This image type is not shown yet"))
    }

    func testLinkTargets() throws {
        let root = try tempFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        let docs = root.appendingPathComponent("docs")
        let real = root.resolvingSymlinksInPath()
        func target(_ s: String) -> PreviewLinkTarget { PreviewLinkTarget.resolve(s, documentFolder: docs, workspaceRoot: root) }
        XCTAssertEqual(target("https://example.com/a?b=1"), .web(URL(string: "https://example.com/a?b=1")!))
        XCTAssertEqual(target("mailto:me@example.com"), .web(URL(string: "mailto:me@example.com")!))
        XCTAssertEqual(target("other.md"), .workspaceFile(real.appendingPathComponent("docs/other.md")))
        XCTAssertEqual(target("../notes/a%20b.md#part"), .workspaceFile(real.appendingPathComponent("notes/a b.md")))
        XCTAssertEqual(target("/top.md"), .workspaceFile(real.appendingPathComponent("top.md")))
        XCTAssertEqual(target("#intro"), .anchor("intro"))
        XCTAssertEqual(target("#My-Section"), .anchor("my-section"))
        XCTAssertEqual(target("#My%20Section"), .anchor("my-section"))
        XCTAssertEqual(target("#%E0%AE%A4%E0%AE%AE%E0%AE%BF%E0%AE%B4%E0%AF%8D-%E0%AE%A4%E0%AE%B2%E0%AF%88%E0%AE%AA%E0%AF%8D%E0%AE%AA%E0%AF%81"), .anchor("தமிழ்-தலைப்பு"))
        XCTAssertEqual(target("#தமிழ்-தலைப்பு"), .anchor("தமிழ்-தலைப்பு"))
        XCTAssertEqual(target("../../outside.md"), .blocked)
        XCTAssertEqual(target("file:///etc/passwd"), .blocked)
        XCTAssertEqual(target("javascript:alert(1)"), .blocked)
        XCTAssertEqual(target("x-custom://thing"), .blocked)
        XCTAssertEqual(target("//example.com/a"), .blocked)
        XCTAssertEqual(target(""), .blocked)
    }

    func testHeadingAnchorsFollowGitHub() {
        XCTAssertEqual(PreviewAnchors.slug("My Title, with Punctuation!"), "my-title-with-punctuation")
        XCTAssertEqual(PreviewAnchors.slug("Snake_case and-dash 2024"), "snake_case-and-dash-2024")
        XCTAssertEqual(PreviewAnchors.slug("தமிழ் தலைப்பு"), "தமிழ்-தலைப்பு")
        let blocks = MarkdownPreviewModel.document(from: "# Intro\n\ntext\n\n## **Setup** and `run`\n\n## Intro\n\n## [Link text](a.md)\n\n## Intro").blocks
        let index = PreviewAnchors.index(of: blocks)
        XCTAssertEqual(index["intro"], 0)
        XCTAssertEqual(index["setup-and-run"], 2)
        XCTAssertEqual(index["intro-1"], 3)
        XCTAssertEqual(index["link-text"], 4)
        XCTAssertEqual(index["intro-2"], 5)
        XCTAssertNil(index["missing"])
    }

    func testALinkInsideTheFolderThatPointsToAnotherFileInsideIsFollowed() throws {
        let root = try tempFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        let docs = root.appendingPathComponent("docs")
        try "x".write(to: root.appendingPathComponent("real.md"), atomically: true, encoding: .utf8)
        try FileManager.default.createSymbolicLink(at: docs.appendingPathComponent("alias.md"),
                                                   withDestinationURL: root.appendingPathComponent("real.md"))
        // The target is the real file, so the pane opens the same file the sidebar lists.
        XCTAssertEqual(PreviewLinkTarget.resolve("alias.md", documentFolder: docs, workspaceRoot: root),
                       .workspaceFile(root.resolvingSymlinksInPath().appendingPathComponent("real.md")))
        XCTAssertEqual(PreviewImagePath.resolve("alias.md", documentFolder: docs, workspaceRoot: root),
                       .unsupported("This image type is not shown yet"))
    }

    func testALinkThatPointsOutOfTheWorkspaceIsRefused() throws {
        let root = try tempFolder()
        let outside = try tempFolder()
        defer { try? FileManager.default.removeItem(at: root); try? FileManager.default.removeItem(at: outside) }
        try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("docs/out"), withDestinationURL: outside)
        let docs = root.appendingPathComponent("docs")
        XCTAssertEqual(PreviewImagePath.resolve("out/secret.png", documentFolder: docs, workspaceRoot: root), .outsideWorkspace)
    }

    // PREVIEW-14: [TOC]

    func testATableOfContentsMarkerListsTheHeadingsWithTheirAnchors() {
        let text = "# Guide\n\n[TOC]\n\n## Setup\n\ntext\n\n### Install *now*\n\n## Setup\n\n## தமிழ் பகுதி\n"
        let doc = MarkdownPreviewModel.document(from: text)
        guard case .tableOfContents(let entries, let more) = doc.blocks[1] else { return XCTFail("expected a table of contents, got \(doc.blocks[1])") }
        XCTAssertEqual(entries, [
            PreviewTOCEntry(depth: 0, title: "Guide", anchor: "guide"),
            PreviewTOCEntry(depth: 1, title: "Setup", anchor: "setup"),
            PreviewTOCEntry(depth: 2, title: "Install now", anchor: "install-now"),
            PreviewTOCEntry(depth: 1, title: "Setup", anchor: "setup-1"),
            PreviewTOCEntry(depth: 1, title: "தமிழ் பகுதி", anchor: PreviewAnchors.slug("தமிழ் பகுதி")),
        ])
        XCTAssertEqual(more, 0)
        // Every line points at a real heading: the anchors are the ones of the blocks.
        let anchors = PreviewAnchors.index(of: doc.blocks)
        for entry in entries { XCTAssertNotNil(anchors[entry.anchor], entry.anchor) }
        XCTAssertEqual(doc.blocks.count, 7)                      // the marker took the place of one paragraph
    }

    func testTheMarkerIsRecognisedOnlyAsAWholeTopLevelParagraph() {
        for marker in ["[TOC]", "[toc]", "[[TOC]]", "  [Toc]  "] {
            let doc = MarkdownPreviewModel.document(from: "# A\n\n\(marker)\n")
            guard case .tableOfContents = doc.blocks[1] else { return XCTFail("\(marker) was not a table of contents") }
        }
        let notMarkers = ["see [TOC] below", "[TOC] and more", "[TOC](https://example.org)", "[ TOC ]"]
        for text in notMarkers {
            XCTAssertEqual(MarkdownPreviewModel.document(from: "# A\n\n\(text)\n").blocks[1], .paragraph(text: text))
        }
        // In code, a quote or a list the marker stays as typed.
        let nested = MarkdownPreviewModel.document(from: "# A\n\n```\n[TOC]\n```\n\n> [TOC]\n\n- [TOC]\n")
        XCTAssertFalse(nested.blocks.contains { if case .tableOfContents = $0 { return true } else { return false } })
        // With no heading there is nothing to list: the paragraph stays.
        XCTAssertEqual(MarkdownPreviewModel.document(from: "[TOC]\n\ntext\n").blocks.first, .paragraph(text: "[TOC]"))
    }

    func testTheListStartsAtTheShallowestLevelAndIsCut() {
        let doc = MarkdownPreviewModel.document(from: "[TOC]\n\n## One\n\n#### Deep\n\n### Mid\n")
        guard case .tableOfContents(let entries, _) = doc.blocks[0] else { return XCTFail("no table of contents") }
        XCTAssertEqual(entries.map(\.depth), [0, 2, 1])
        let many = "[TOC]\n\n" + (0..<400).map { "## Heading \($0)\n\n" }.joined()
        guard case .tableOfContents(let cut, let more) = MarkdownPreviewModel.document(from: many).blocks[0] else { return XCTFail("no table of contents") }
        XCTAssertEqual(cut.count, MarkdownPreviewModel.maxTOCEntries)
        XCTAssertEqual(more, 100)                                // 400 headings, 300 shown
        // Headings without text are skipped.
        guard case .tableOfContents(let e2, _) = MarkdownPreviewModel.document(from: "[TOC]\n\n#\n\n## Real\n").blocks[0] else { return XCTFail("no table of contents") }
        XCTAssertEqual(e2.map(\.title), ["Real"])
    }

    // PREVIEW-1-F1, PREVIEW-1-F2

    func testABulletListRightAfterAParagraphLineEndsTheParagraph() {
        XCTAssertEqual(MarkdownPreviewModel.document(from: "text line\n- a\n- b\n").blocks.map(kind), ["paragraph", "list"])
        XCTAssertEqual(MarkdownPreviewModel.document(from: "text line\n1. a\n2. b\n").blocks.map(kind), ["paragraph", "list"])
        // A list that starts at another number cannot interrupt a paragraph (CommonMark): it stays text.
        XCTAssertEqual(MarkdownPreviewModel.document(from: "text line\n2. a\n").blocks.map(kind), ["paragraph"])
        // An empty bullet cannot interrupt a paragraph either.
        XCTAssertEqual(MarkdownPreviewModel.document(from: "text line\n-\n").blocks.map(kind), ["heading"])   // a lone dash under text is a heading line
    }

    func testFrontMatterIsOnlyReadWhenItIsShort() {
        let body = (0..<50).map { "key\($0): value" }.joined(separator: "\n")
        let short = MarkdownPreviewModel.document(from: "---\n\(body)\n---\n\n# Title\n")
        XCTAssertEqual(short.blocks.map(kind), ["source", "heading"])
        let longBody = (0..<300).map { "note \($0): text" }.joined(separator: "\n")
        let long = MarkdownPreviewModel.document(from: "---\ntitle: x\n\(longBody)\n---\n\n# Title\n")
        XCTAssertNotEqual(long.blocks.first.map(kind), "source")        // 300 lines between two rules: not front matter
        XCTAssertTrue(long.blocks.contains { if case .heading(_, "Title") = $0 { return true } else { return false } })
        // The text between the two rules is still shown.
        XCTAssertTrue(long.blocks.map(kind).contains("paragraph") || long.blocks.map(kind).contains("heading"))
        // The limit itself: 200 lines are still front matter, 201 are not.
        let edge = { (n: Int) in MarkdownPreviewModel.document(from: "---\n" + (0..<n).map { "k\($0): v" }.joined(separator: "\n") + "\n---\n").blocks.first.map(self.kind) }
        XCTAssertEqual(edge(200), "source")
        XCTAssertNotEqual(edge(201), "source")
    }

    private func kind(_ block: PreviewBlock) -> String {
        switch block {
        case .heading: return "heading"
        case .paragraph: return "paragraph"
        case .list: return "list"
        case .source: return "source"
        case .rule: return "rule"
        default: return "other"
        }
    }

    // PREVIEW-7-F4

    func testFootnoteDefinitionsInsideQuotesAlertsAndListsMoveToTheEnd() {
        let text = "Text with a note[^a] and another[^b] and a third[^c].\n\n> [^a]: In a quote.\n\n> [!NOTE]\n> [^b]: In an alert.\n\n- [^c]: In a list.\n- real item\n"
        let blocks = MarkdownPreviewModel.document(from: text).blocks
        guard case .footnotes(let notes)? = blocks.last else { return XCTFail("no footnotes at the end: \(blocks)") }
        XCTAssertEqual(notes.map(\.id), ["a", "b", "c"])
        XCTAssertEqual(notes.map(\.text), ["In a quote.", "In an alert.", "In a list."])
        // The quote and the alert held only a definition, so they are gone; the list keeps its real item.
        XCTAssertEqual(blocks.count, 3)
        guard case .list(let items) = blocks[1] else { return XCTFail("expected the list") }
        XCTAssertEqual(items.map(\.text), ["real item"])
        guard case .paragraph(let p) = blocks[0] else { return XCTFail("expected the paragraph") }
        XCTAssertEqual(p, "Text with a note\u{00B9} and another\u{00B2} and a third\u{00B3}.")
    }

    func testAQuoteWithOtherTextKeepsItAndADuplicateDefinitionStaysAsTyped() {
        let text = "See[^a].\n\n> Quoted words.\n>\n> [^a]: Note in a quote.\n\n[^a]: Second definition.\n"
        let blocks = MarkdownPreviewModel.document(from: text).blocks
        guard case .quote(let inner) = blocks[1] else { return XCTFail("expected the quote") }
        XCTAssertEqual(inner, [.paragraph(text: "Quoted words.")])
        guard case .footnotes(let notes)? = blocks.last else { return XCTFail("no footnotes") }
        XCTAssertEqual(notes.map(\.text), ["Note in a quote."])             // the first definition wins
        XCTAssertTrue(blocks.contains(.paragraph(text: "\u{00B9}: Second definition.")))   // a later definition of the same id is plain text
        // A quote or alert without any definition is not touched, an empty quote stays.
        XCTAssertEqual(MarkdownPreviewModel.document(from: "> hello\n").blocks, [.quote(blocks: [.paragraph(text: "hello")])])
    }

    // PREVIEW-1-F3

    func testAnAbsoluteDiskPathGetsANoteThatSaysItIsReadFromTheOpenFolder() {
        let note = PreviewImagePath.notFoundNote(source: "/Users/me/pic.png", name: "pic.png")
        XCTAssertTrue(note.contains("starts with / is read from the open folder, not from the disk"))
        XCTAssertTrue(note.contains("pic.png"))
        for source in ["/home/me/a.png", "/Volumes/Disk/a.png", " /tmp/a.png", "/USERS/x.png", "/private/var/a.png"] {
            XCTAssertTrue(PreviewImagePath.notFoundNote(source: source, name: "a.png").contains("not from the disk"), source)
        }
        // A root relative path that is not a disk folder, a relative path and a missing file keep the short note.
        for source in ["/images/a.png", "images/a.png", "../a.png", "//host/a.png", "/"] {
            XCTAssertEqual(PreviewImagePath.notFoundNote(source: source, name: "a.png"), "Image not found or not readable: a.png", source)
        }
    }

    // PREVIEW-7-F6

    func testTakingADefinitionOutOfANumberedListKeepsTheNumbersAndTheChildren() {
        let text = "Ref[^x].\n\n1. one\n2. [^x]: the note\n   - child of the note\n3. three\n4. four\n"
        let blocks = MarkdownPreviewModel.document(from: text).blocks
        guard case .list(let items) = blocks[1] else { return XCTFail("expected the list: \(blocks)") }
        XCTAssertEqual(items.map(\.marker), ["1.", "\u{2022}", "2.", "3."])
        XCTAssertEqual(items.map(\.text), ["one", "child of the note", "three", "four"])
        XCTAssertEqual(items.map(\.depth), [0, 0, 0, 0])               // the child stands at the level of the item that went
        guard case .footnotes(let notes)? = blocks.last else { return XCTFail("no footnotes") }
        XCTAssertEqual(notes.map(\.text), ["the note"])
    }

    func testATaskItemIsNeverTakenForADefinitionAndAListWithoutDefinitionsIsNotRenumbered() {
        let text = "Ref[^x].\n\n- [ ] [^x]: not a note\n- plain\n\n[^x]: real note\n"
        let blocks = MarkdownPreviewModel.document(from: text).blocks
        guard case .list(let items) = blocks[1] else { return XCTFail("expected the list") }
        XCTAssertEqual(items.count, 2)
        XCTAssertEqual(items[0].checked, false)
        let numbers = MarkdownPreviewModel.document(from: "3. a\n5. b\n").blocks
        guard case .list(let kept) = numbers[0] else { return XCTFail("expected the list") }
        XCTAssertEqual(kept.map(\.marker), ["3.", "4."])                // as written: counting up from the first (unchanged behaviour)
    }

    func testNumbersRestartInASubListUnderALaterParentAndStartAtTheFirstItem() {
        // Vignesh: a new sub-list under a later parent starts again.
        let nested = "Ref[^x].\n\n1. A\n   1. a1\n2. B\n   1. b1\n3. [^x]: n\n4. D\n"
        guard case .list(let items) = MarkdownPreviewModel.document(from: nested).blocks[1] else { return XCTFail("expected the list") }
        XCTAssertEqual(items.map(\.text), ["A", "a1", "B", "b1", "D"])
        XCTAssertEqual(items.map(\.marker), ["1.", "1.", "2.", "1.", "3."])
        // The first item of the list was the definition: the numbers still start at its number.
        let first = "Ref[^x].\n\n1. [^x]: n\n2. two\n3. three\n"
        guard case .list(let rest) = MarkdownPreviewModel.document(from: first).blocks[1] else { return XCTFail("expected the list") }
        XCTAssertEqual(rest.map(\.marker), ["1.", "2."])
        // A list that starts at 5 keeps 5 as its start.
        let five = "Ref[^x].\n\n5. a\n6. [^x]: n\n7. c\n"
        guard case .list(let fives) = MarkdownPreviewModel.document(from: five).blocks[1] else { return XCTFail("expected the list") }
        XCTAssertEqual(fives.map(\.marker), ["5.", "6."])
    }

    func testAWholeSubtreeOfATakenOutItemMovesOneLevelUp() {
        let text = "Ref[^x].\n\n- keep\n- [^x]: note\n  - child\n    - grandchild\n- last\n"
        guard case .list(let items) = MarkdownPreviewModel.document(from: text).blocks[1] else { return XCTFail("expected the list") }
        XCTAssertEqual(items.map(\.text), ["keep", "child", "grandchild", "last"])
        XCTAssertEqual(items.map(\.depth), [0, 0, 1, 0])              // the child and the grandchild keep their shape
    }

    // PREVIEW-7-F7

    func testALaterSiblingOfATakenOutChildIsStillMovedUp() {
        let text = "Ref[^x] and[^y].\n\n- keep\n- [^x]: parent note\n  - [^y]: child note\n  - sibling\n    - grandchild\n- last\n"
        guard case .list(let items) = MarkdownPreviewModel.document(from: text).blocks[1] else { return XCTFail("expected the list") }
        XCTAssertEqual(items.map(\.text), ["keep", "sibling", "grandchild", "last"])
        XCTAssertEqual(items.map(\.depth), [0, 0, 1, 0])
    }

    func testASubListStartsAtItsFirstNumberWhenThatItemWasTakenOut() {
        let text = "Ref[^x].\n\n1. A\n   1. [^x]: gone\n   2. a2\n   3. a3\n2. B\n   5. b5\n   6. b6\n"
        guard case .list(let items) = MarkdownPreviewModel.document(from: text).blocks[1] else { return XCTFail("expected the list") }
        XCTAssertEqual(items.map(\.text), ["A", "a2", "a3", "B", "b5", "b6"])
        XCTAssertEqual(items.map(\.marker), ["1.", "1.", "2.", "2.", "5.", "6."])
    }

    // PREVIEW-7-F8

    func testAChildMovedUpTakesTheNumberOfTheFirstItemThatWentAway() {
        let text = "Ref[^x].\n\n5. [^x]: gone\n   1. child\n   2. child two\n6. next\n"
        guard case .list(let items) = MarkdownPreviewModel.document(from: text).blocks[1] else { return XCTFail("expected the list") }
        XCTAssertEqual(items.map(\.text), ["child", "child two", "next"])
        XCTAssertEqual(items.map(\.marker), ["5.", "6.", "7."])
    }

    // PREVIEW-7-F5

    func testIndentedParagraphsAfterAFootnoteDefinitionBelongToTheNote() {
        let text = "Ref[^1].\n\n[^1]: First part.\n\n    Second part.\n\n\tThird part.\n\nPlain after.\n"
        let blocks = MarkdownPreviewModel.document(from: text).blocks
        XCTAssertEqual(blocks.count, 3)
        guard case .footnotes(let notes) = blocks.last else { return XCTFail("expected notes") }
        XCTAssertEqual(notes.map(\.text), ["First part. Second part. Third part."])
        XCTAssertTrue(blocks.contains(.paragraph(text: "Plain after.")))
    }

    func testAParagraphThatIsNotIndentedOrNotAfterANoteStaysWhereItIs() {
        let text = "Ref[^1].\n\n[^1]: A note.\n\nNot part.\n\nPlain.\n\n    Indented after plain.\n"
        let blocks = MarkdownPreviewModel.document(from: text).blocks
        XCTAssertTrue(blocks.contains(.paragraph(text: "Not part.")))
        XCTAssertTrue(blocks.contains(.paragraph(text: "Plain.")))
        XCTAssertTrue(blocks.contains(.paragraph(text: "Indented after plain.")))
        guard case .footnotes(let notes) = blocks.last else { return XCTFail("expected notes") }
        XCTAssertEqual(notes.map(\.text), ["A note."])
    }
}
