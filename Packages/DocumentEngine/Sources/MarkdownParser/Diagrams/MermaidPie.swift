// R6-16 (FR-DIAG-001, FR-DIAG-003; AC-DIAG-003, AC-DIAG-005): a read only reader for Mermaid `pie` blocks.
// Supported: the header `pie`, `pie showData`, `pie title Text`, a `title Text` line, and slices `"Label" : 42.5`.
// A value that is not a number, a negative or huge value, an unquoted label, or any other line makes the WHOLE block
// unsupported (source kept as it is). The reader never writes or rewrites source text.
import Foundation

public struct PieChart: Sendable, Equatable {
    public struct Slice: Sendable, Equatable {
        public let label: String
        public let value: Double
    }
    public let title: String?
    public let showsData: Bool
    public let slices: [Slice]

    public var sliceCount: Int { slices.count }
    public var total: Double { slices.reduce(0) { $0 + $1.value } }
}

public enum MermaidPieResult: Sendable, Equatable {
    case supported(PieChart)
    case unsupported(reason: String, line: Int)
}

public enum MermaidPie {
    public static let maxSlices = 500
    public static let maxValue = 1e12

    public static func read(_ text: String) -> MermaidPieResult {
        let lines = text.split(omittingEmptySubsequences: false, whereSeparator: { $0 == "\n" || $0 == "\r\n" || $0 == "\r" })
        var title: String?
        var showsData = false
        var slices: [PieChart.Slice] = []
        var sawHeader = false

        for (offset, raw) in lines.enumerated() {
            let number = offset + 1
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("%%") { continue }
            if !sawHeader {
                var words = line.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
                guard words.first == "pie" else { return .unsupported(reason: "This is not a pie chart.", line: number) }
                words.removeFirst()
                if words.first == "showData" { showsData = true; words.removeFirst() }
                if words.first == "title" {
                    words.removeFirst()
                    title = words.isEmpty ? nil : words.joined(separator: " ")
                    words = []
                }
                guard words.isEmpty else { return .unsupported(reason: "This pie chart header is not supported.", line: number) }
                sawHeader = true
                continue
            }
            if line.hasPrefix("title ") || line == "title" {
                let value = String(line.dropFirst(5)).trimmingCharacters(in: .whitespaces)
                title = value.isEmpty ? nil : value
                continue
            }
            guard line.hasPrefix("\""), let close = line.dropFirst().firstIndex(of: "\"") else {
                return .unsupported(reason: "A slice needs a label in quotes.", line: number)
            }
            let label = String(line[line.index(after: line.startIndex)..<close])
            let after = line[line.index(after: close)...].trimmingCharacters(in: .whitespaces)
            guard after.hasPrefix(":") else { return .unsupported(reason: "A slice needs a colon and a number.", line: number) }
            let numberText = after.dropFirst().trimmingCharacters(in: .whitespaces)
            guard let value = Double(numberText), value.isFinite, value >= 0, value <= maxValue else {
                return .unsupported(reason: "A slice value is not a number.", line: number)
            }
            guard slices.count < maxSlices else { return .unsupported(reason: "The pie chart has too many slices.", line: number) }
            slices.append(.init(label: label, value: value))
        }
        guard sawHeader else { return .unsupported(reason: "This is not a pie chart.", line: 0) }
        return .supported(PieChart(title: title, showsData: showsData, slices: slices))
    }
}
