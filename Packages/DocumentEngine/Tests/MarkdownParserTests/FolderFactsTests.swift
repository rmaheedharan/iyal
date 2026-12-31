// covers: AC-IO-001
// Folder facts (R7-12, FR-WS-002). Pure and read only.
import Foundation
import Testing
@testable import MarkdownParser

@Suite struct FolderFactsTests {
    typealias E = FolderFacts.Entry
    private let d1 = Date(timeIntervalSince1970: 1_000)
    private let d2 = Date(timeIntervalSince1970: 5_000)

    @Test func countsForThreeFilesAndOneSubfolder() {
        let entries = [
            E(path: "a.md", kind: .file, size: 100, modified: d1, words: 20),
            E(path: "b.markdown", kind: .file, size: 50, modified: d2, words: 10),
            E(path: "sub", kind: .folder, modified: d1),
            E(path: "sub/pic.png", kind: .file, size: 900, modified: d1),
        ]
        let f = FolderFacts.facts(for: "", entries: entries)
        #expect(f.markdownFiles == 2 && f.otherFiles == 1 && f.subfolders == 1 && f.symlinks == 0)
        #expect(f.totalBytes == 1050 && f.totalWords == 30 && f.newestChange == d2)
    }

    @Test func aSymbolicLinkIsCountedOnceAndAddsNothing() {
        let entries = [
            E(path: "a.md", kind: .file, size: 10, words: 3),
            E(path: "link", kind: .symlink, size: 4096, modified: d2, words: 99),
        ]
        let f = FolderFacts.facts(for: "", entries: entries)
        #expect(f.symlinks == 1 && f.markdownFiles == 1 && f.otherFiles == 0 && f.subfolders == 0)
        #expect(f.totalBytes == 10 && f.totalWords == 3)
    }

    @Test func aFolderLooksOnlyAtItsOwnContents() {
        let entries = [
            E(path: "notes/a.md", kind: .file, size: 5, words: 1),
            E(path: "notes/deep", kind: .folder),
            E(path: "notes/deep/b.md", kind: .file, size: 7, words: 2),
            E(path: "notes", kind: .folder),
            E(path: "notes2/c.md", kind: .file, size: 100, words: 50),
            E(path: "top.md", kind: .file, size: 1000, words: 100),
        ]
        let f = FolderFacts.facts(for: "notes", entries: entries)
        #expect(f.markdownFiles == 2 && f.subfolders == 1 && f.totalBytes == 12 && f.totalWords == 3)
        #expect(FolderFacts.facts(for: "notes/", entries: entries) == f)
    }

    @Test func anEmptyFolderHasNoNewestChange() {
        let f = FolderFacts.facts(for: "x", entries: [E(path: "y.md", kind: .file, size: 1)])
        #expect(f == FolderFacts.Facts())
        #expect(f.newestChange == nil)
    }

    @Test func aFileWithoutAWordCountAddsNoWords() {
        let f = FolderFacts.facts(for: "", entries: [E(path: "a.md", kind: .file, size: 10)])
        #expect(f.totalWords == 0 && f.totalBytes == 10)
    }

    @Test func extensionsAreNotCaseSensitiveAndNoExtensionIsOther() {
        let f = FolderFacts.facts(for: "", entries: [E(path: "A.MD", kind: .file), E(path: "README", kind: .file), E(path: "x.txt", kind: .file)])
        #expect(f.markdownFiles == 1 && f.otherFiles == 2)
    }

    @Test func aPathListedTwiceIsCountedOnce() {
        let f = FolderFacts.facts(for: "", entries: [E(path: "a.md", kind: .file, size: 3), E(path: "a.md", kind: .file, size: 3)])
        #expect(f.markdownFiles == 1 && f.totalBytes == 3)
    }

    @Test func negativeSizesAreIgnoredAndTamilPathsWork() {
        let f = FolderFacts.facts(for: "குறிப்புகள்", entries: [E(path: "குறிப்புகள்/நாள்.md", kind: .file, size: -5, words: -2)])
        #expect(f.markdownFiles == 1 && f.totalBytes == 0 && f.totalWords == 0)
    }
}
