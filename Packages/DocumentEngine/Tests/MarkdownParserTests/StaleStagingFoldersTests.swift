// covers: AC-DOC-006
// Which temporary save folders are leftovers of this app (REL-1226-F1-F1). Pure: entries are given as values.
import Testing
@testable import MarkdownParser

@Suite struct StaleStagingFoldersTests {
    func entry(_ name: String, folder: Bool = true, link: Bool = false, age: Double = 3600) -> StagingEntry {
        StagingEntry(name: name, isFolder: folder, isLink: link, ageSeconds: age)
    }

    @Test func onlyOldFoldersWithTheAppsPrefixAreChosen() {
        let chosen = StaleStagingFolders.select(from: [
            entry("NSIRD_IYAL_b"), entry("NSIRD_IYAL_a"), entry("NSIRD_Other_a"), entry("NSIRD_IYALX_a"), entry("random"),
        ], prefix: "NSIRD_IYAL_")
        #expect(chosen == ["NSIRD_IYAL_a", "NSIRD_IYAL_b"])
    }

    @Test func aRecentFolderIsLeftAloneSoAnotherRunningCopyKeepsItsSave() {
        let chosen = StaleStagingFolders.select(from: [entry("NSIRD_IYAL_new", age: 10), entry("NSIRD_IYAL_old", age: 301)], prefix: "NSIRD_IYAL_")
        #expect(chosen == ["NSIRD_IYAL_old"])
        #expect(StaleStagingFolders.select(from: [entry("NSIRD_IYAL_x", age: 5)], prefix: "NSIRD_IYAL_", minimumAge: 1) == ["NSIRD_IYAL_x"])
    }

    @Test func linksFilesAndOddNamesAreNeverChosen() {
        let chosen = StaleStagingFolders.select(from: [
            entry("NSIRD_IYAL_link", link: true), entry("NSIRD_IYAL_file", folder: false), entry("NSIRD_IYAL_"),
            entry("NSIRD_IYAL_a/../b"), entry("NSIRD_IYAL_\0x"),
        ], prefix: "NSIRD_IYAL_")
        #expect(chosen.isEmpty)
    }

    @Test func anEmptyPrefixChoosesNothing() {
        #expect(StaleStagingFolders.select(from: [entry("anything")], prefix: "").isEmpty)
    }

    @Test func thePrefixIsEverythingUpToTheLastUnderscore() {
        #expect(StaleStagingFolders.prefix(ofStagingName: "NSIRD_IYAL_a1B2c3") == "NSIRD_IYAL_")
        #expect(StaleStagingFolders.prefix(ofStagingName: "NSIRD_My_App_zz") == "NSIRD_My_App_")
        #expect(StaleStagingFolders.prefix(ofStagingName: "plain") == nil)
        #expect(StaleStagingFolders.prefix(ofStagingName: "ends_") == nil)
        // Only the system's own shape: NSIRD_, an app name, "_", the random part.
        #expect(StaleStagingFolders.prefix(ofStagingName: "Other_App_zz") == nil)
        #expect(StaleStagingFolders.prefix(ofStagingName: "NSIRD__zz") == nil)
        #expect(StaleStagingFolders.prefix(ofStagingName: "NSIRD_zz") == nil)
        #expect(StaleStagingFolders.prefix(ofStagingName: "xNSIRD_App_zz") == nil)
    }
}
