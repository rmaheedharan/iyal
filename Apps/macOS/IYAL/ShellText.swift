// M1-12a, M1-12c, M1-12e (UXC-SHELL-01 P01, P10, P12, K20, W03): the words and sizes of the empty window states. Plain values, so the
// tests run on Linux. The welcome state has exactly one default action; the placeholder says what to do next.
import Foundation

enum ShellText {
    static let welcomeTitle = "Welcome to IYAL"
    static let welcomeMessage = "Open a folder of Markdown files to start writing."
    static let openFolderTitle = "Open Folder\u{2026}"
    static let noDocumentTitle = "No Document Selected"
    static let noDocumentMessage = "Select a Markdown file in the sidebar."

    /// W03: a new window opens at 1180 x 760 pt (a proposal of the contract; the system keeps it on the screen and restores a changed size).
    static let defaultWidth = 1180.0
    static let defaultHeight = 760.0
}
