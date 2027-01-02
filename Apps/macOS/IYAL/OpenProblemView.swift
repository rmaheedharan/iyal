// M1-12f (UXC-SHELL-01 D07, D08, K21): why a file could not be opened, in the content area. Buttons in this order: Try Again (when it can
// help), Reveal in Finder, Open with Default Application (for a file that is not UTF-8 text). No modal alert. Nothing here changes the file.
import AppKit
import SwiftUI

struct OpenProblemView: View {
    let problem: OpenProblem
    let model: WorkspaceModel

    private var url: URL? { model.root?.appendingPathComponent(problem.path) }

    var body: some View {
        ContentUnavailableView {
            Label(problem.title, systemImage: "exclamationmark.triangle")
        } description: {
            Text(problem.message)
        } actions: {
            if problem.canTryAgain {
                Button("Try Again") { model.retryOpen() }
                    .keyboardShortcut(.defaultAction)
                    .accessibilityIdentifier("shell.openProblem.retry")
            }
            if problem.canReveal, let url {
                Button("Reveal in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                    .accessibilityIdentifier("shell.openProblem.reveal")
            }
            if problem.canOpenWithDefaultApplication, let url {
                Button("Open with Default Application") { NSWorkspace.shared.open(url) }
                    .accessibilityIdentifier("shell.openProblem.openDefault")
            }
        }
        .accessibilityIdentifier("shell.openProblem")
    }
}
