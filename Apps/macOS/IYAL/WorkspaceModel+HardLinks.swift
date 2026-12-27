// Hard links (HARDLINK-001, M1-24-F1; owner decision: warn, never refuse). A save writes a new file and swaps it in, so
// every other name of a file that has more than one name keeps the old text. The warning comes when the file is
// opened, once per file in this window, before the user types (an alert in the middle of typing would steal keys).
// Saving works as usual.
import Foundation
import MarkdownParser

extension WorkspaceModel {
    func warnIfHardLinked(_ file: WorkspaceFile) {
        guard errorMessage == nil else { return }
        let path = file.url.resolvingSymlinksInPath().path
        guard HardLinks.saveWouldSplit(atPath: path), hardLinkWarned.insert(path).inserted else { return }
        errorTitle = "This file has other names"
        errorMessage = HardLinks.warning
    }
}
