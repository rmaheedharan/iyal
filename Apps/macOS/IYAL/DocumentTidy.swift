// R7-04 (FR-DOC-004, FR-DOC-002, AC-DOC-009): Edit > Tidy Document. Lists the clean-ups it would make and counts them. The menu shows the
// count first and changes the text only when the user chooses to. It never runs by itself and never on save. Pure text in, result out.
//
// Clean-ups:
//   1. Three or more blank lines in a row become one blank line.
//   2. A tab in front of a list item becomes four spaces (one per tab).
//   3. A line break that is a lone CR (not part of CRLF) becomes the break the rest of the file uses (CRLF if the file has any, else LF).
//      A file that uses only CR everywhere is left as it is.
// Never touched: front matter, fenced code, indented code (a blank run next to a line with 4 or more blanks or a tab is kept), raw HTML blocks
// (`<pre>`, `<script>`, `<style>`, `<textarea>` and `<!--` up to their end). A missing final line break is not added; an existing one stays.
import Foundation

struct DocumentTidy: Equatable, Sendable {
    var text: String
    var blankRuns = 0          // runs of 3+ blank lines made shorter
    var listTabs = 0           // list item lines whose leading tabs became spaces
    var loneCR = 0             // lone CR breaks fixed

    var changes: Int { blankRuns + listTabs + loneCR }

    /// One line per kind of clean-up that applies, for the confirm dialog.
    var summary: [String] {
        var lines: [String] = []
        if blankRuns > 0 { lines.append(blankRuns == 1 ? "1 run of blank lines made shorter" : "\(blankRuns) runs of blank lines made shorter") }
        if listTabs > 0 { lines.append(listTabs == 1 ? "1 list line: tab changed to spaces" : "\(listTabs) list lines: tabs changed to spaces") }
        if loneCR > 0 { lines.append(loneCR == 1 ? "1 line break fixed" : "\(loneCR) line breaks fixed") }
        return lines
    }

    private typealias F = MarkdownFormatter

    /// nil when the text is too long to tidy (`DocumentStatistics.maxUnits`) or its lines cannot be told apart safely.
    static func tidy(_ text: String) -> DocumentTidy? {
        let ns = text as NSString
        guard ns.length > 0 else { return DocumentTidy(text: text) }
        guard ns.length <= DocumentStatistics.maxUnits else { return nil }
        guard let guarded = AutomaticTextGuard.blockGuardedLineStarts(ns, in: NSRange(location: 0, length: ns.length)) else { return nil }
        let all = F.selectedLines(ns, NSRange(location: 0, length: ns.length))
        var lines = all.lines
        // Where each line starts, and which lines are off limits.
        var starts: [Int] = []
        var position = 0
        for line in lines { starts.append(position); position += line.content.count + line.ending.count }
        var frozen = [Bool](repeating: false, count: lines.count)
        var rawEnd: String?
        for (index, line) in lines.enumerated() {
            if guarded.contains(starts[index]) { frozen[index] = true; continue }
            let content = String(decoding: line.content, as: UTF16.self)
            if let end = rawEnd {
                frozen[index] = true
                if content.lowercased().contains(end) { rawEnd = nil }
                continue
            }
            if let (_, closer) = rawHTMLStart(content) {
                frozen[index] = true
                if !content.lowercased().dropFirst().contains(closer) { rawEnd = closer }
            }
        }
        var result = DocumentTidy(text: text)
        // The break the rest of the file uses.
        let hasCRLF = lines.contains { $0.ending == [F.cr, F.lf] }
        let hasLF = lines.contains { $0.ending == [F.lf] }
        let target: [UInt16]? = hasCRLF ? [F.cr, F.lf] : (hasLF ? [F.lf] : nil)

        // 1. Blank runs.
        var keep = [Bool](repeating: true, count: lines.count)
        var i = 0
        while i < lines.count {
            guard !frozen[i], F.isEmptyOrBlank(lines[i].content) else { i += 1; continue }
            var j = i
            while j < lines.count, !frozen[j], F.isEmptyOrBlank(lines[j].content) { j += 1 }
            let before = i > 0 ? lines[i - 1].content : nil
            let after = j < lines.count ? lines[j].content : nil
            let nextToCode = [before, after].contains { $0.map(looksIndented) ?? false }
            if j - i >= 3, !nextToCode {
                // Keep the first blank line (as written), drop the rest of the run.
                for k in (i + 1)..<j { keep[k] = false }
                result.blankRuns += 1
            }
            i = j
        }
        // 2. Tabs in front of list items, and 3. lone CR.
        // A list item is only fixed while a list is open: an item-like line that follows a paragraph with a blank line and starts with a tab
        // may be indented code. A list opens at an item with at most three blanks in front and closes at an unindented line of other text.
        var inList = false
        for index in lines.indices where keep[index] {
            if frozen[index] { inList = false; continue }
            let content = lines[index].content
            if F.isEmptyOrBlank(content) { continue }
            let isItem = ListEditor.parse(content)?.marker != nil
            let lead = content.prefix { $0 == F.tab || $0 == F.space }
            if isItem, lead.contains(F.tab), inList {
                // A tab moves to the next multiple of four columns, so `  \t-` is four columns, as an editor shows it.
                var column = 0
                for unit in lead { column = unit == F.tab ? (column / 4 + 1) * 4 : column + 1 }
                lines[index].content = [UInt16](repeating: F.space, count: column) + Array(content[lead.count...])
                result.listTabs += 1
            }
            if isItem {
                if !lead.contains(F.tab) ? lead.count <= 3 || inList : inList { inList = true }
            } else if lead.isEmpty { inList = false }
        }
        if let target {
            for index in lines.indices where keep[index] && !frozen[index] && lines[index].ending == [F.cr] {
                lines[index] = F.Line(content: lines[index].content, ending: target)
                result.loneCR += 1
            }
        }
        var rebuilt: [UInt16] = []
        for index in lines.indices where keep[index] { rebuilt += lines[index].content + lines[index].ending }
        result.text = String(decoding: rebuilt, as: UTF16.self)
        return result
    }

    /// True when the text is too long to tidy (the dialog says so instead of "nothing to tidy").
    static func isTooLong(_ ns: NSString) -> Bool { ns.length > DocumentStatistics.maxUnits }

    static func edit(in ns: NSString) -> (edit: FormatEdit, tidy: DocumentTidy)? {
        guard let tidy = tidy(ns as String), tidy.changes > 0, tidy.text != ns as String else { return nil }
        let whole = NSRange(location: 0, length: ns.length)
        return (FormatEdit(range: whole, replacement: tidy.text, selection: NSRange(location: 0, length: 0)).minimized(in: ns), tidy)
    }

    // MARK: Helpers

    private static func looksIndented(_ line: [UInt16]) -> Bool {
        if line.first == F.tab { return true }
        var spaces = 0
        for unit in line { if unit == F.space { spaces += 1 } else { break } }
        return spaces >= 4 && spaces < line.count
    }

    /// `<pre`, `<script`, `<style`, `<textarea` and `<!--` at the start of a line, and what closes them.
    private static func rawHTMLStart(_ line: String) -> (String, String)? {
        let t = line.lowercased()
        guard t.hasPrefix("<") else { return nil }
        for name in ["pre", "script", "style", "textarea"] where t.hasPrefix("<\(name)") {
            let after = t.dropFirst(name.count + 1).first
            if after == nil || after == ">" || after == " " || after == "\t" { return (name, "</\(name)>") }
        }
        if t.hasPrefix("<!--") { return ("comment", "-->") }
        return nil
    }
}
