// REL-1226-F1 (UXC-QUIT-01): what the quit alert needs to know about a window's document.
import Foundation

extension WorkspaceModel {
    /// The name of the disk the open file is on, as the Finder shows it.
    var volumeName: String {
        guard let url = selection?.url,
              let name = try? url.resourceValues(forKeys: [.volumeLocalizedNameKey]).volumeLocalizedName else { return "this disk" }
        return name
    }

    /// A network volume waits 15 s before the first alert, a local one 5 s (UXC-QUIT-01 T01).
    var isOnNetworkVolume: Bool {
        guard let url = selection?.url, let values = try? url.resourceValues(forKeys: [.volumeIsLocalKey]),
              let local = values.volumeIsLocal else { return false }
        return !local
    }

    /// UXC-QUIT-01 D02: after Cancel Quit the window says the save still goes on.
    func showSlowSaveBanner(_ text: String) {
        autosaveProblem = .savingSlow(text: text)
    }
}
