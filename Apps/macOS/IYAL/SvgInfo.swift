// R3-VIS-4 (AC-SVG-001, AC-SVG-002): the facts about an SVG that the app shows: its size, its viewBox, whether it can be
// previewed, and whether scripts were removed. It reads the SAFE copy that `SvgSanitizer` makes, never the raw file,
// and it never changes anything. Foundation only.
import Foundation

struct SvgInfo: Equatable, Sendable {
    struct ViewBox: Equatable, Sendable {
        let minX: Double
        let minY: Double
        let width: Double
        let height: Double
    }

    /// Width and height as written on the root element, in pixels (96 per inch); nil when absent or not a length.
    let width: Double?
    let height: Double?
    let viewBox: ViewBox?
    /// True when the sanitizer made a safe copy that can be shown.
    let isPreviewable: Bool
    /// True when a `<script>` element (or an event handler attribute) was left out.
    let scriptsRemoved: Bool
    /// Why it cannot be previewed, in plain words (nil when it can).
    let reason: String?

    /// The size to show it at: both lengths; one length and the viewBox shape; or the viewBox size. nil when unknown.
    var size: (width: Double, height: Double)? {
        guard isPreviewable else { return nil }
        switch (width, height, viewBox) {
        case let (w?, h?, _): return (w, h)
        case let (w?, nil, vb?) where vb.width > 0: return (w, w * vb.height / vb.width)
        case let (nil, h?, vb?) where vb.height > 0: return (h * vb.width / vb.height, h)
        case let (nil, nil, vb?): return (vb.width, vb.height)
        default: return nil
        }
    }

    static func == (lhs: SvgInfo, rhs: SvgInfo) -> Bool {
        lhs.width == rhs.width && lhs.height == rhs.height && lhs.viewBox == rhs.viewBox
            && lhs.isPreviewable == rhs.isPreviewable && lhs.scriptsRemoved == rhs.scriptsRemoved && lhs.reason == rhs.reason
    }

    static func read(_ source: String) -> SvgInfo {
        let result = SvgSanitizer.sanitize(source)
        guard let safe = result.svg else {
            let why = result.refusal.map { SvgSanitizer.refusalText($0) } ?? "This SVG can\u{2019}t be previewed."
            return SvgInfo(width: nil, height: nil, viewBox: nil, isPreviewable: false, scriptsRemoved: false, reason: why)
        }
        let attributes = rootAttributes(of: safe)
        let removedScript = result.removed.contains { $0 == "<script>" || $0.hasPrefix("on") }
        return SvgInfo(width: attributes["width"].flatMap(length), height: attributes["height"].flatMap(length),
                       viewBox: attributes["viewBox"].flatMap(viewBox), isPreviewable: true,
                       scriptsRemoved: removedScript, reason: nil)
    }

    // MARK: Reading

    /// A length as pixels: a number, `px`, `pt`, `pc`, `in`, `cm`, `mm`. Percent, `em` and the rest are not a size.
    static func length(_ text: String) -> Double? {
        let value = text.trimmingCharacters(in: .whitespaces).lowercased()
        let units: [(String, Double)] = [("px", 1), ("pt", 96.0 / 72.0), ("pc", 16), ("in", 96), ("cm", 96.0 / 2.54), ("mm", 96.0 / 25.4)]
        var number = value
        var factor = 1.0
        for (suffix, f) in units where value.hasSuffix(suffix) {
            number = String(value.dropLast(suffix.count))
            factor = f
            break
        }
        guard let parsed = Double(number.trimmingCharacters(in: .whitespaces)), parsed.isFinite, parsed > 0 else { return nil }
        let pixels = parsed * factor
        return pixels <= 100_000 ? pixels : nil
    }

    static func viewBox(_ text: String) -> ViewBox? {
        let parts = text.split(whereSeparator: { $0 == " " || $0 == "," || $0 == "\t" || $0 == "\n" }).compactMap { Double($0) }
        guard parts.count == 4, parts.allSatisfy(\.isFinite), parts[2] > 0, parts[3] > 0 else { return nil }
        return ViewBox(minX: parts[0], minY: parts[1], width: parts[2], height: parts[3])
    }

    /// The attributes of the first `<svg ...>` tag of the (safe, well formed) text.
    static func rootAttributes(of svg: String) -> [String: String] {
        guard let start = svg.range(of: "<svg") else { return [:] }
        var out: [String: String] = [:]
        var index = start.upperBound
        let end = svg.endIndex
        func skipSpaces() { while index < end, svg[index].isWhitespace { index = svg.index(after: index) } }
        while index < end {
            skipSpaces()
            guard index < end, svg[index] != ">", svg[index] != "/" else { break }
            var name = ""
            while index < end, svg[index] != "=", !svg[index].isWhitespace, svg[index] != ">", svg[index] != "/" {
                name.append(svg[index])
                index = svg.index(after: index)
            }
            skipSpaces()
            guard index < end, svg[index] == "=" else { continue }
            index = svg.index(after: index)
            skipSpaces()
            guard index < end, svg[index] == "\"" || svg[index] == "'" else { break }
            let quote = svg[index]
            index = svg.index(after: index)
            var value = ""
            while index < end, svg[index] != quote {
                value.append(svg[index])
                index = svg.index(after: index)
            }
            if index < end { index = svg.index(after: index) }
            if !name.isEmpty { out[name] = value }
        }
        return out
    }
}
