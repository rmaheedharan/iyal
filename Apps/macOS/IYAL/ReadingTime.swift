// R7-05 (FR-DOC-002, AC-DOC-009): reading time and counts of the prose in a text: words, characters, sentences, paragraphs and a sentence
// such as "About 4 min read". Reads text only. It never changes a byte. The word count is `DocumentStatistics.wordCount`, the same as the
// status bar uses.
//
// Rules:
//   - Prose is the text without front matter and without fenced code. Headings, lists and quotes count as prose.
//   - A sentence ends at . ! ? … or । followed by a blank or the end of a line. A prose paragraph with words but no end mark counts as one.
//   - A paragraph is a run of prose lines that are not blank.
//   - The reading speed is `wordsPerMinute` (200). The time rounds up: 1 to 200 words is "About 1 min read"; no words is "Less than 1 min read".
//   - Above `DocumentStatistics.maxUnits` nothing is counted (nil).
import Foundation

struct ReadingTime: Equatable, Sendable {
    let words: Int
    let characters: Int
    let sentences: Int
    let paragraphs: Int

    /// The one place that sets the reading speed.
    static let wordsPerMinute = 200

    var minutes: Int { words == 0 ? 0 : max(1, (words + Self.wordsPerMinute - 1) / Self.wordsPerMinute) }

    var summary: String {
        words == 0 ? "Less than 1 min read" : "About \(minutes) min read"
    }

    static func measure(_ text: String) -> ReadingTime? {
        guard text.utf16.count <= DocumentStatistics.maxUnits else { return nil }
        let ns = text as NSString
        guard ns.length > 0 else { return ReadingTime(words: 0, characters: 0, sentences: 0, paragraphs: 0) }
        guard let guarded = AutomaticTextGuard.blockGuardedLineStarts(ns, in: NSRange(location: 0, length: ns.length)) else { return nil }
        let all = MarkdownFormatter.selectedLines(ns, NSRange(location: 0, length: ns.length))
        var prose = ""
        var paragraphs = 0
        var sentences = 0
        var inParagraph = false
        var paragraphEnds = 0
        func closeParagraph() { if inParagraph, paragraphEnds == 0 { sentences += 1 }; paragraphEnds = 0 }
        var position = 0
        for line in all.lines {
            defer { position += line.content.count + line.ending.count }
            let isProse = !guarded.contains(position) && !MarkdownFormatter.isEmptyOrBlank(line.content)
            guard isProse else { closeParagraph(); inParagraph = false; continue }
            let content = String(decoding: line.content, as: UTF16.self)
            if !inParagraph { paragraphs += 1; inParagraph = true }
            prose += content + "\n"
            let ends = sentenceEnds(in: content)
            sentences += ends
            paragraphEnds += ends
        }
        closeParagraph()
        let words = DocumentStatistics.wordCount(prose)
        return ReadingTime(words: words, characters: prose.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces).count,
                           sentences: sentences, paragraphs: paragraphs)
    }

    /// End marks in one line that are followed by a blank or the end of the line (`3.5` and `a.b` do not end a sentence).
    private static func sentenceEnds(in line: String) -> Int {
        let c = Array(line)
        var count = 0
        var i = 0
        while i < c.count {
            if ".!?\u{2026}\u{0964}".contains(c[i]) {
                var j = i + 1
                while j < c.count, ".!?\u{2026}\u{0964}".contains(c[j]) { j += 1 }
                if j == c.count || c[j].isWhitespace || ")\"'\u{201D}\u{2019}*_".contains(c[j]) { count += 1 }
                i = j
            } else { i += 1 }
        }
        return count
    }
}
