// Tabs that were open (TABS-1, UXC-TABS-01-R01, AC-WORK-006): the pure file format. For each workspace folder: the files
// in tab order and the selected file, as workspace-relative paths. No text, no edits. The store that keeps the file in the
// app's own storage is `OpenTabsStore`; nothing is ever written into a workspace.
import Foundation

struct OpenTabsRecord: Codable, Equatable, Sendable {
    var tabs: [String]
    var selected: String?
}

struct OpenTabsLibrary: Codable, Equatable, Sendable {
    static let currentVersion = 1
    /// Most folders remembered; the oldest change is dropped first.
    static let maxFolders = 200
    var version = OpenTabsLibrary.currentVersion
    var folders: [String: OpenTabsRecord] = [:]
    /// Keys of `folders`, oldest change first.
    var order: [String] = []

    static func isReadable(_ data: Data) -> Bool {
        guard let lib = try? JSONDecoder().decode(OpenTabsLibrary.self, from: data) else { return false }
        return lib.version <= currentVersion
    }

    static func decoded(from data: Data) -> OpenTabsLibrary {
        guard isReadable(data), let lib = try? JSONDecoder().decode(OpenTabsLibrary.self, from: data) else { return OpenTabsLibrary() }
        return lib
    }

    func record(for key: String) -> OpenTabsRecord? { folders[key] }

    mutating func set(_ record: OpenTabsRecord?, for key: String) {
        order.removeAll { $0 == key }
        guard let record, !record.tabs.isEmpty else { folders[key] = nil; return }
        folders[key] = record
        order.append(key)
        while order.count > Self.maxFolders { folders[order.removeFirst()] = nil }
    }

    func encoded() throws -> Data {
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys, .prettyPrinted]
        return try enc.encode(self)
    }
}
