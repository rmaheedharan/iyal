// MMD-DRAW-1 follow-up (Vignesh, PR 192): one shared drawing web view draws every diagram, so the 2.6 MB Mermaid file is
// read once, not once per diagram. It answers with the picture (SVG text) and its size. Each diagram then shows that
// picture in its own plain web view that has NO script at all. Pure rules here (tested on Linux).
import Foundation

/// What the shared drawing view answers for one diagram.
struct MermaidPicture: Equatable, Sendable {
    let svg: String
    let width: Double
    let height: Double
}

/// A small memory of finished pictures, newest used last. A repeat draw (scrolling back, dark and light, a second
/// preview of the same file) costs nothing. Failures are not kept.
struct MermaidPictureCache: Sendable {
    struct Key: Hashable, Sendable {
        let source: String
        let dark: Bool
    }

    let limit: Int
    /// Pictures above this many characters are not kept.
    static let maxSvgLength = 2_000_000
    private var order: [Key] = []
    private var pictures: [Key: MermaidPicture] = [:]

    init(limit: Int = 40) { self.limit = max(1, limit) }

    var count: Int { pictures.count }

    mutating func picture(for key: Key) -> MermaidPicture? {
        guard let found = pictures[key] else { return nil }
        order.removeAll { $0 == key }
        order.append(key)
        return found
    }

    mutating func store(_ picture: MermaidPicture, for key: Key) {
        guard picture.svg.utf16.count <= Self.maxSvgLength else { return }
        order.removeAll { $0 == key }
        order.append(key)
        pictures[key] = picture
        while order.count > limit { pictures[order.removeFirst()] = nil }
    }
}

enum MermaidDisplay {
    /// The page of one diagram: the picture and nothing else. No script runs in it (the page policy forbids scripts and
    /// the view has JavaScript off), and nothing is loaded from anywhere.
    static func page(for picture: MermaidPicture) -> String {
        let size = MermaidSandbox.size(fromWidth: picture.width, height: picture.height) ?? (picture.width, picture.height)
        return "<!DOCTYPE html><html><head><meta charset=\"utf-8\">"
            + "<meta http-equiv=\"Content-Security-Policy\" content=\"\(MermaidSandbox.contentSecurityPolicy)\">"
            + "<style>html,body{margin:0;padding:0;background:transparent}"
            + "svg{width:\(Int(size.width))px;height:\(Int(size.height))px;max-width:none}</style>"
            + "</head><body>\(picture.svg)</body></html>"
    }

    /// How long the shared drawing view may take for one diagram before the diagram stays as text.
    static let drawSeconds: UInt64 = 15
}
