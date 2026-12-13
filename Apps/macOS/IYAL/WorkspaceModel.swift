// UI state for the workspace shell. Logic lives in WorkspaceFiles. AC-WORK-002, AC-WORK-003, AC-DOC-006.
import Foundation
import Observation

@MainActor
@Observable
final class WorkspaceModel {
    private(set) var root: URL?
    private(set) var files: [WorkspaceFile] = []
    private(set) var selection: WorkspaceFile?
    var text: String = ""
    private var savedText: String = ""
    var errorMessage: String?
    private var scopedRoot: URL?

    var isEdited: Bool { selection != nil && text != savedText }

    var windowTitle: String {
        let name = selection?.relativePath ?? root?.lastPathComponent ?? "IYAL"
        return isEdited ? "\(name) \u{2014} Edited" : name
    }

    func open(folder: URL) {
        scopedRoot?.stopAccessingSecurityScopedResource()
        _ = folder.startAccessingSecurityScopedResource()
        scopedRoot = folder
        root = folder
        selection = nil
        text = ""
        savedText = ""
        files = WorkspaceFiles.listMarkdownFiles(in: folder)
    }

    func select(_ file: WorkspaceFile?) {
        guard file != selection else { return }
        if isEdited {
            errorMessage = "Save (\u{2318}S) before opening another file."
            return
        }
        guard let file else { selection = nil; text = ""; savedText = ""; return }
        do {
            let loaded = try WorkspaceFiles.read(file.url)
            selection = file
            text = loaded
            savedText = loaded
        } catch {
            errorMessage = "Could not open \(file.relativePath): \(error.localizedDescription)"
        }
    }

    func save() {
        guard let file = selection, isEdited else { return }
        do {
            try WorkspaceFiles.save(text, to: file.url)
            savedText = text
        } catch {
            errorMessage = "Could not save \(file.relativePath): \(error.localizedDescription)"
        }
    }
}
