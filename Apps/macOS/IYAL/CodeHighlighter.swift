// PREVIEW-8: simple colouring of fenced code in the preview (and the PDF).
//
// Reads the code text only. It is a small one pass scanner for comments, strings, numbers and keywords of a few common
// languages; it is not a parser, and unknown languages are left plain. Offsets are UTF-16 (what `NSRange` uses).
// Mistakes only change colours: the text itself is never changed.
import Foundation

struct CodeToken: Equatable, Sendable {
    enum Kind: Sendable { case keyword, string, comment, number }
    let kind: Kind
    /// UTF-16 offset and length in the code.
    let location: Int
    let length: Int
}

enum CodeHighlighter {
    /// Above this many UTF-16 units the code stays plain.
    static let maxUnits = 100_000

    private enum Family { case cLike, hashStyle, json }

    private struct Language {
        let family: Family
        let keywords: Set<String>
        var backtickStrings = false
        var tripleQuotes = false
    }

    private static let cKeywords: Set<String> = [
        "if", "else", "for", "while", "do", "switch", "case", "default", "break", "continue", "return", "goto", "typedef",
        "struct", "union", "enum", "const", "static", "void", "int", "char", "float", "double", "long", "short", "unsigned",
        "signed", "sizeof", "extern", "volatile", "register", "inline", "true", "false", "NULL", "nullptr", "bool",
    ]
    private static let swiftKeywords: Set<String> = [
        "let", "var", "func", "class", "struct", "enum", "protocol", "extension", "import", "return", "if", "else", "guard",
        "switch", "case", "default", "for", "in", "while", "repeat", "break", "continue", "defer", "do", "try", "catch",
        "throw", "throws", "rethrows", "async", "await", "actor", "init", "deinit", "self", "Self", "super", "nil", "true",
        "false", "static", "private", "fileprivate", "internal", "public", "open", "final", "override", "mutating", "where",
        "as", "is", "some", "any", "typealias", "associatedtype", "subscript", "inout", "lazy", "weak", "unowned",
    ]
    private static let jsKeywords: Set<String> = [
        "var", "let", "const", "function", "return", "if", "else", "for", "while", "do", "switch", "case", "default", "break",
        "continue", "class", "extends", "new", "this", "super", "import", "export", "from", "as", "try", "catch", "finally",
        "throw", "async", "await", "yield", "typeof", "instanceof", "in", "of", "null", "undefined", "true", "false",
        "interface", "type", "enum", "implements", "public", "private", "protected", "static", "readonly", "void",
    ]
    private static let pythonKeywords: Set<String> = [
        "def", "class", "return", "if", "elif", "else", "for", "while", "break", "continue", "pass", "import", "from", "as",
        "try", "except", "finally", "raise", "with", "lambda", "yield", "global", "nonlocal", "assert", "del", "in", "is",
        "not", "and", "or", "None", "True", "False", "async", "await", "match", "case",
    ]
    private static let shellKeywords: Set<String> = [
        "if", "then", "else", "elif", "fi", "for", "while", "until", "do", "done", "case", "esac", "in", "function",
        "return", "exit", "export", "local", "readonly", "echo", "cd", "set", "unset", "source", "alias",
    ]
    private static let goRustJavaKeywords: Set<String> = [
        "func", "package", "import", "type", "struct", "interface", "map", "chan", "go", "defer", "range", "select", "var",
        "const", "fn", "let", "mut", "impl", "trait", "pub", "use", "mod", "match", "loop", "where", "self", "Self", "move",
        "ref", "dyn", "unsafe", "class", "extends", "implements", "public", "private", "protected", "final", "abstract",
        "new", "this", "super", "throws", "throw", "try", "catch", "finally", "null", "nil", "true", "false", "return",
        "if", "else", "for", "while", "do", "switch", "case", "default", "break", "continue", "static", "void", "int",
        "long", "boolean", "string", "String", "enum", "as", "in", "fun", "val", "when", "object", "override",
    ]

    private static func language(for name: String?) -> Language? {
        guard let name = name?.lowercased() else { return nil }
        switch name {
        case "swift": return Language(family: .cLike, keywords: swiftKeywords)
        case "c", "h", "cpp", "c++", "cc", "hpp", "objc", "objective-c", "m", "cs", "csharp":
            return Language(family: .cLike, keywords: cKeywords.union(goRustJavaKeywords))
        case "js", "javascript", "jsx", "ts", "typescript", "tsx", "mjs":
            return Language(family: .cLike, keywords: jsKeywords, backtickStrings: true)
        case "java", "kotlin", "kt", "go", "golang", "rust", "rs", "scala", "dart", "php":
            return Language(family: .cLike, keywords: goRustJavaKeywords.union(cKeywords), backtickStrings: name.hasPrefix("go"))
        case "python", "py":
            return Language(family: .hashStyle, keywords: pythonKeywords, tripleQuotes: true)
        case "sh", "bash", "zsh", "shell", "console":
            return Language(family: .hashStyle, keywords: shellKeywords)
        case "yaml", "yml", "toml", "ini", "conf", "ruby", "rb", "make", "makefile", "dockerfile":
            return Language(family: .hashStyle, keywords: ["true", "false", "null", "yes", "no"])
        case "json", "jsonc", "json5":
            return Language(family: .json, keywords: ["true", "false", "null"])
        default: return nil
        }
    }

    /// The coloured parts of `code`, in order, never overlapping. Empty for an unknown language or very long code.
    static func tokens(in code: String, language name: String?) -> [CodeToken] {
        guard let lang = language(for: name) else { return [] }
        let u = Array(code.utf16)
        guard u.count <= maxUnits else { return [] }
        var tokens: [CodeToken] = []
        var i = 0
        let n = u.count

        func isIdentStart(_ c: UInt16) -> Bool { (c >= 65 && c <= 90) || (c >= 97 && c <= 122) || c == 95 }
        func isDigit(_ c: UInt16) -> Bool { c >= 48 && c <= 57 }
        func isIdent(_ c: UInt16) -> Bool { isIdentStart(c) || isDigit(c) }
        func at(_ k: Int) -> UInt16 { k < n ? u[k] : 0 }

        while i < n {
            let c = u[i]
            // Comments.
            if lang.family == .cLike, c == 47, at(i + 1) == 47 {                       // //
                var j = i
                while j < n, u[j] != 10 { j += 1 }
                tokens.append(CodeToken(kind: .comment, location: i, length: j - i)); i = j; continue
            }
            if lang.family == .cLike, c == 47, at(i + 1) == 42 {                       // /* */
                var j = i + 2
                while j < n, !(u[j] == 42 && at(j + 1) == 47) { j += 1 }
                j = min(j + 2, n)
                tokens.append(CodeToken(kind: .comment, location: i, length: j - i)); i = j; continue
            }
            if lang.family == .hashStyle, c == 35 {                                     // #
                var j = i
                while j < n, u[j] != 10 { j += 1 }
                tokens.append(CodeToken(kind: .comment, location: i, length: j - i)); i = j; continue
            }
            // Strings.
            if c == 34 || c == 39 || (c == 96 && lang.backtickStrings) {
                let quote = c
                var j = i + 1
                if lang.tripleQuotes, at(i + 1) == quote, at(i + 2) == quote {          // """ or '''
                    j = i + 3
                    while j < n, !(u[j] == quote && at(j + 1) == quote && at(j + 2) == quote) { j += 1 }
                    j = min(j + 3, n)
                } else {
                    while j < n {
                        if u[j] == 92 { j += 2; continue }                              // backslash
                        if u[j] == quote { j += 1; break }
                        if u[j] == 10 && quote != 96 { break }                          // a quote does not span lines
                        j += 1
                    }
                    j = min(j, n)
                }
                tokens.append(CodeToken(kind: .string, location: i, length: j - i)); i = j; continue
            }
            // Numbers (not inside a word).
            if isDigit(c), i == 0 || !isIdent(u[i - 1]) {
                var j = i + 1
                while j < n, isIdent(u[j]) || u[j] == 46 { j += 1 }
                tokens.append(CodeToken(kind: .number, location: i, length: j - i)); i = j; continue
            }
            // Words.
            if isIdentStart(c) {
                var j = i + 1
                while j < n, isIdent(u[j]) { j += 1 }
                let word = String(decoding: u[i..<j], as: UTF16.self)
                if lang.keywords.contains(word) { tokens.append(CodeToken(kind: .keyword, location: i, length: j - i)) }
                i = j; continue
            }
            i += 1
        }
        return tokens
    }
}

/// PREVIEW-8-F1: the colours of a code block are found once and kept, so a redraw of the preview does not scan big code
/// blocks again. Keyed by the language and the exact code units; bounded by the number of entries and the total size, and the
/// oldest entries go first. Safe to call from any thread.
final class CodeTokenCache: @unchecked Sendable {
    static let shared = CodeTokenCache()

    /// The key holds the exact UTF-16 units: `String ==` also treats two spellings of one letter as equal, but the token
    /// offsets are UTF-16 and differ between spellings.
    private struct Key: Hashable { let language: String; let units: [UInt16] }
    private let lock = NSLock()
    private var entries: [Key: [CodeToken]] = [:]
    private var order: [Key] = []
    private var units = 0
    private let maxEntries: Int
    private let maxUnits: Int
    private(set) var hits = 0
    private(set) var misses = 0

    init(maxEntries: Int = 256, maxUnits: Int = 1_000_000) {
        self.maxEntries = max(1, maxEntries)
        self.maxUnits = max(1, maxUnits)
    }

    /// Same answer as `CodeHighlighter.tokens(in:language:)`.
    func tokens(in code: String, language: String?) -> [CodeToken] {
        let units = Array(code.utf16)
        // Code too long to be coloured has no tokens; it is not stored, so it cannot push out the others.
        guard units.count <= CodeHighlighter.maxUnits else { return CodeHighlighter.tokens(in: code, language: language) }
        let key = Key(language: (language ?? "").lowercased(), units: units)
        lock.lock()
        if let found = entries[key] { hits += 1; lock.unlock(); return found }
        misses += 1
        lock.unlock()
        let found = CodeHighlighter.tokens(in: code, language: language)      // the scan runs outside the lock
        let size = units.count
        guard size <= maxUnits else { return found }
        lock.lock()
        defer { lock.unlock() }
        if entries[key] == nil {
            entries[key] = found
            order.append(key)
            self.units += size
            while order.count > maxEntries || self.units > maxUnits, let oldest = order.first {
                order.removeFirst()
                if entries.removeValue(forKey: oldest) != nil { self.units -= oldest.units.count }
            }
        }
        return found
    }

    var count: Int { lock.lock(); defer { lock.unlock() }; return entries.count }
}
