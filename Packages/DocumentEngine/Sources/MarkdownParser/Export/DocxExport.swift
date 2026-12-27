import Foundation

/// DOCX export at fidelity level F1, "structure" (TD018-DOCX-001; implementation/proposals/TD-018-DOCX-FIDELITY-PROPOSAL.md).
/// Pure logic: Markdown bytes in, a DOCX file (a zip, see `ZipWriter`) and a report out. It writes no file and reads
/// no file: the caller gives images through `imageLoader` (it must stay inside the workspace) and chooses where the
/// result goes. The source is never changed.
public enum DocxExport {
    public struct Result: Sendable {
        public let bytes: [UInt8]
        public let report: ExportReport
    }

    public enum ExportError: Error, Equatable, Sendable { case tooBig }

    public static let maxImages = 50
    public static let maxImageBytes = 10 * 1024 * 1024
    public static let maxTotalImageBytes = 100 * 1024 * 1024

    /// `imageLoader` gets the destination of a local image as written in the document (not decoded) and returns its
    /// bytes, or nil when it cannot or must not be read. Only PNG, JPEG and GIF are used.
    public static func export(markdown: [UInt8], imageLoader: @escaping (String) -> [UInt8]? = { _ in nil }) throws -> Result {
        var report = ExportReport()
        let blocks = MarkdownStructure.read(markdown, report: &report)
        var w = Writer(imageLoader: imageLoader, report: report)
        w.writeBlocks(blocks, quote: 0, listLevel: -1)
        report = w.report
        var zip = ZipWriter()
        do {
            try zip.add("[Content_Types].xml", text: contentTypes(w.imageExtensions))
            try zip.add("_rels/.rels", text: rootRels)
            try zip.add("word/document.xml", text: w.documentXML())
            try zip.add("word/styles.xml", text: stylesXML)
            try zip.add("word/numbering.xml", text: w.numberingXML())
            try zip.add("word/_rels/document.xml.rels", text: w.relationshipsXML())
            for (name, data) in w.media { try zip.add("word/media/" + name, data) }
            return Result(bytes: try zip.finished(), report: report)
        } catch { throw ExportError.tooBig }
    }

    // MARK: static parts

    private static let ns = #"xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" xmlns:wp="http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing" xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:pic="http://schemas.openxmlformats.org/drawingml/2006/picture""#
    static let xmlHeader = #"<?xml version="1.0" encoding="UTF-8" standalone="yes"?>"# + "\n"

    private static func contentTypes(_ imageExtensions: Set<String>) -> String {
        var s = xmlHeader + #"<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/>"#
        let types = ["png": "image/png", "jpeg": "image/jpeg", "gif": "image/gif"]
        for e in imageExtensions.sorted() { if let t = types[e] { s += #"<Default Extension="\#(e)" ContentType="\#(t)"/>"# } }
        s += #"<Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/><Override PartName="/word/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"/><Override PartName="/word/numbering.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.numbering+xml"/></Types>"#
        return s
    }

    private static let rootRels = xmlHeader + #"<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/></Relationships>"#

    private static let stylesXML: String = {
        func heading(_ n: Int, _ size: Int) -> String {
            #"<w:style w:type="paragraph" w:styleId="Heading\#(n)"><w:name w:val="heading \#(n)"/><w:basedOn w:val="Normal"/><w:next w:val="Normal"/><w:qFormat/><w:pPr><w:keepNext/><w:spacing w:before="240" w:after="80"/><w:outlineLvl w:val="\#(n - 1)"/></w:pPr><w:rPr><w:b/><w:sz w:val="\#(size)"/><w:szCs w:val="\#(size)"/></w:rPr></w:style>"#
        }
        var s = xmlHeader + #"<w:styles xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:docDefaults><w:rPrDefault><w:rPr><w:rFonts w:ascii="Calibri" w:hAnsi="Calibri" w:eastAsia="Calibri" w:cs="Latha"/><w:sz w:val="22"/><w:szCs w:val="22"/><w:lang w:val="en-US" w:eastAsia="en-US" w:bidi="ta-IN"/></w:rPr></w:rPrDefault><w:pPrDefault><w:pPr><w:spacing w:after="120" w:line="264" w:lineRule="auto"/></w:pPr></w:pPrDefault></w:docDefaults><w:style w:type="paragraph" w:default="1" w:styleId="Normal"><w:name w:val="Normal"/><w:qFormat/></w:style>"#
        for (n, size) in [(1, 40), (2, 32), (3, 28), (4, 26), (5, 24), (6, 22)] { s += heading(n, size) }
        s += #"<w:style w:type="paragraph" w:styleId="Quote"><w:name w:val="Quote"/><w:basedOn w:val="Normal"/><w:qFormat/><w:pPr><w:pBdr><w:left w:val="single" w:sz="12" w:space="8" w:color="A0A0A0"/></w:pBdr></w:pPr><w:rPr><w:i/></w:rPr></w:style>"#
        s += #"<w:style w:type="paragraph" w:styleId="CodeBlock"><w:name w:val="Code Block"/><w:basedOn w:val="Normal"/><w:qFormat/><w:pPr><w:shd w:val="clear" w:color="auto" w:fill="F2F2F2"/><w:spacing w:after="0" w:line="240" w:lineRule="auto"/></w:pPr><w:rPr><w:rFonts w:ascii="Courier New" w:hAnsi="Courier New" w:cs="Latha"/><w:sz w:val="20"/></w:rPr></w:style>"#
        s += #"<w:style w:type="paragraph" w:styleId="ListParagraph"><w:name w:val="List Paragraph"/><w:basedOn w:val="Normal"/><w:qFormat/><w:pPr><w:spacing w:after="40"/></w:pPr></w:style>"#
        s += #"<w:style w:type="character" w:styleId="InlineCode"><w:name w:val="Inline Code"/><w:rPr><w:rFonts w:ascii="Courier New" w:hAnsi="Courier New" w:cs="Latha"/><w:sz w:val="20"/><w:shd w:val="clear" w:color="auto" w:fill="F2F2F2"/></w:rPr></w:style>"#
        s += #"<w:style w:type="character" w:styleId="Hyperlink"><w:name w:val="Hyperlink"/><w:rPr><w:color w:val="0563C1"/><w:u w:val="single"/></w:rPr></w:style>"#
        s += #"<w:style w:type="table" w:default="1" w:styleId="TableNormal"><w:name w:val="Normal Table"/><w:tblPr><w:tblInd w:w="0" w:type="dxa"/><w:tblCellMar><w:top w:w="0" w:type="dxa"/><w:left w:w="108" w:type="dxa"/><w:bottom w:w="0" w:type="dxa"/><w:right w:w="108" w:type="dxa"/></w:tblCellMar></w:tblPr></w:style>"#
        s += #"<w:style w:type="table" w:styleId="TableGrid"><w:name w:val="Table Grid"/><w:basedOn w:val="TableNormal"/><w:tblPr><w:tblBorders><w:top w:val="single" w:sz="4" w:space="0" w:color="808080"/><w:left w:val="single" w:sz="4" w:space="0" w:color="808080"/><w:bottom w:val="single" w:sz="4" w:space="0" w:color="808080"/><w:right w:val="single" w:sz="4" w:space="0" w:color="808080"/><w:insideH w:val="single" w:sz="4" w:space="0" w:color="808080"/><w:insideV w:val="single" w:sz="4" w:space="0" w:color="808080"/></w:tblBorders></w:tblPr></w:style></w:styles>"#
        return s
    }()

    // MARK: writer

    struct Writer {
        let imageLoader: (String) -> [UInt8]?
        var report: ExportReport
        var body = ""
        var relationships: [(id: String, type: String, target: String, external: Bool)] = []
        var media: [(String, [UInt8])] = []
        var imageExtensions = Set<String>()
        var orderedLists: [Int] = []           // start numbers; numId = 2 + index
        var imageBytes = 0
        var nextDocPr = 1
        var bodyBytes = 0

        init(imageLoader: @escaping (String) -> [UInt8]?, report: ExportReport) {
            self.imageLoader = imageLoader
            self.report = report
        }

        static func escape(_ s: String) -> String {
            var out = ""
            out.reserveCapacity(s.utf8.count)
            for u in s.unicodeScalars {
                switch u {
                case "&": out += "&amp;"
                case "<": out += "&lt;"
                case ">": out += "&gt;"
                case "\"": out += "&quot;"
                default:
                    let v = u.value
                    if v == 0x9 || v == 0xA || v == 0xD || (v >= 0x20 && v != 0x7F && v != 0xFFFE && v != 0xFFFF && !(v >= 0xFDD0 && v <= 0xFDEF)) { out.unicodeScalars.append(u) }
                }
            }
            return out
        }

        mutating func add(_ xml: String) {
            bodyBytes += xml.utf8.count
            if bodyBytes > 64 * 1024 * 1024 { report.cutOff = true; return }
            body += xml
        }

        func documentXML() -> String {
            xmlHeaderAndRoot + "<w:body>" + body + #"<w:sectPr><w:pgSz w:w="11906" w:h="16838"/><w:pgMar w:top="1440" w:right="1440" w:bottom="1440" w:left="1440" w:header="708" w:footer="708" w:gutter="0"/></w:sectPr></w:body></w:document>"#
        }
        private var xmlHeaderAndRoot: String { DocxExport.xmlHeader + "<w:document " + DocxExport.ns + ">" }

        func relationshipsXML() -> String {
            var s = DocxExport.xmlHeader + #"<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rIdStyles" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/><Relationship Id="rIdNumbering" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/numbering" Target="numbering.xml"/>"#
            for r in relationships {
                s += #"<Relationship Id="\#(r.id)" Type="\#(r.type)" Target="\#(Writer.escape(r.target))"\#(r.external ? #" TargetMode="External""# : "")/>"#
            }
            return s + "</Relationships>"
        }

        func numberingXML() -> String {
            func levels(_ bullet: Bool) -> String {
                var s = ""
                for l in 0..<9 {
                    let left = 720 * (l + 1)
                    let fmt = bullet ? "bullet" : (l % 3 == 0 ? "decimal" : l % 3 == 1 ? "lowerLetter" : "lowerRoman")
                    let text = bullet ? ["\u{2022}", "\u{25E6}", "\u{25AA}"][l % 3] : "%\(l + 1)."
                    s += #"<w:lvl w:ilvl="\#(l)"><w:start w:val="1"/><w:numFmt w:val="\#(fmt)"/><w:lvlText w:val="\#(text)"/><w:lvlJc w:val="left"/><w:pPr><w:ind w:left="\#(left)" w:hanging="360"/></w:pPr></w:lvl>"#
                }
                return s
            }
            var s = DocxExport.xmlHeader + #"<w:numbering xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:abstractNum w:abstractNumId="0"><w:multiLevelType w:val="hybridMultilevel"/>"# + levels(true) + #"</w:abstractNum><w:abstractNum w:abstractNumId="1"><w:multiLevelType w:val="hybridMultilevel"/>"# + levels(false) + "</w:abstractNum>"
            s += #"<w:num w:numId="1"><w:abstractNumId w:val="0"/></w:num>"#
            for (i, start) in orderedLists.enumerated() {
                s += #"<w:num w:numId="\#(i + 2)"><w:abstractNumId w:val="1"/><w:lvlOverride w:ilvl="0"><w:startOverride w:val="\#(start)"/></w:lvlOverride></w:num>"#
            }
            return s + "</w:numbering>"
        }

        // MARK: blocks

        mutating func writeBlocks(_ blocks: [Block], quote: Int, listLevel: Int) {
            for b in blocks { writeBlock(b, quote: quote, listLevel: listLevel) }
        }

        private func indent(_ quote: Int, extra: Int = 0) -> String {
            let left = quote * 567 + extra
            return left > 0 ? #"<w:ind w:left="\#(left)"/>"# : ""
        }

        mutating func writeBlock(_ block: Block, quote: Int, listLevel: Int) {
            switch block {
            case .paragraph(let inl):
                paragraph(inl, style: quote > 0 ? "Quote" : nil, extra: indent(quote))
            case .heading(let level, let inl):
                paragraph(inl, style: "Heading\(min(max(level, 1), 6))", extra: indent(quote))
            case .code(_, let text):
                var lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
                if lines.count > 20_000 { lines = Array(lines[0..<20_000]); report.cutOff = true }
                for l in lines {
                    add(#"<w:p><w:pPr><w:pStyle w:val="CodeBlock"/>"# + indent(quote) + "</w:pPr>" + run(text: l, props: RunProps()) + "</w:p>")
                }
                add(#"<w:p><w:pPr><w:spacing w:after="0"/></w:pPr></w:p>"#)
            case .quote(let inner):
                writeBlocks(inner, quote: quote + 1, listLevel: listLevel)
            case .rule:
                add(#"<w:p><w:pPr><w:pBdr><w:bottom w:val="single" w:sz="6" w:space="1" w:color="808080"/></w:pBdr>"# + indent(quote) + "</w:pPr></w:p>")
            case .list(let ordered, let start, let items):
                let level = min(listLevel + 1, 8)
                var numId = 1
                if ordered { orderedLists.append(max(start, 0)); numId = orderedLists.count + 1 }
                for item in items {
                    var first = true
                    for b in item.blocks {
                        if first, case .paragraph(let inl) = b {
                            var content = inl
                            if let c = item.checked { content.insert(.text(c ? "\u{2611} " : "\u{2610} "), at: 0) }
                            paragraph(content, style: "ListParagraph", extra: #"<w:numPr><w:ilvl w:val="\#(level)"/><w:numId w:val="\#(numId)"/></w:numPr>"# + indent(quote))
                        } else if first {
                            // an item that starts with something else (a code block, a nested list): an empty bullet first
                            paragraph(item.checked.map { [.text($0 ? "\u{2611}" : "\u{2610}")] } ?? [], style: "ListParagraph",
                                      extra: #"<w:numPr><w:ilvl w:val="\#(level)"/><w:numId w:val="\#(numId)"/></w:numPr>"# + indent(quote))
                            writeBlock(b, quote: quote, listLevel: level)
                        } else if case .list = b {
                            writeBlock(b, quote: quote, listLevel: level)
                        } else if case .paragraph(let inl) = b {
                            paragraph(inl, style: nil, extra: indent(quote, extra: 720 * (level + 1)))
                        } else {
                            writeBlock(b, quote: quote, listLevel: level)
                        }
                        first = false
                    }
                    if item.blocks.isEmpty {
                        paragraph([], style: "ListParagraph", extra: #"<w:numPr><w:ilvl w:val="\#(level)"/><w:numId w:val="\#(numId)"/></w:numPr>"#)
                    }
                }
            case .table(let aligns, let header, let rows):
                table(aligns, header, rows)
            }
        }

        private mutating func table(_ aligns: [TableAlignment], _ header: [[Inline]], _ rows: [[[Inline]]]) {
            let cols = max(header.count, 1)
            let width = 9000 / cols
            var s = #"<w:tbl><w:tblPr><w:tblStyle w:val="TableGrid"/><w:tblW w:w="5000" w:type="pct"/><w:tblLayout w:type="fixed"/></w:tblPr><w:tblGrid>"#
            for _ in 0..<cols { s += #"<w:gridCol w:w="\#(width)"/>"# }
            s += "</w:tblGrid>"
            add(s)
            func row(_ cells: [[Inline]], isHeader: Bool) {
                add(isHeader ? #"<w:tr><w:trPr><w:tblHeader/></w:trPr>"# : "<w:tr>")
                for (i, cell) in cells.enumerated() {
                    let jc: String
                    switch i < aligns.count ? aligns[i] : .none {
                    case .center: jc = #"<w:jc w:val="center"/>"#
                    case .right: jc = #"<w:jc w:val="right"/>"#
                    default: jc = ""
                    }
                    add(#"<w:tc><w:tcPr><w:tcW w:w="\#(width)" w:type="dxa"/></w:tcPr>"#)
                    paragraph(cell, style: nil, extra: #"<w:spacing w:after="0"/>"# + jc, bold: isHeader)
                    add("</w:tc>")
                }
                add("</w:tr>")
            }
            row(header, isHeader: true)
            for r in rows { row(r, isHeader: false) }
            add("</w:tbl>")
            add(#"<w:p><w:pPr><w:spacing w:after="0"/></w:pPr></w:p>"#)
        }

        // MARK: paragraphs and runs

        private mutating func paragraph(_ inl: [Inline], style: String?, extra: String, bold: Bool = false) {
            var s = "<w:p>"
            let ppr = (style.map { #"<w:pStyle w:val="\#($0)"/>"# } ?? "") + extra
            if !ppr.isEmpty { s += "<w:pPr>" + ppr + "</w:pPr>" }
            s += runs(inl, props: RunProps(bold: bold))
            s += "</w:p>"
            add(s)
        }

        private func run(text: String, props: RunProps) -> String {
            var s = ""
            var buf = ""
            func flush() {
                if !buf.isEmpty {
                    s += "<w:r>" + props.rPr + #"<w:t xml:space="preserve">"# + Writer.escape(buf) + "</w:t></w:r>"
                    buf = ""
                }
            }
            for ch in text {
                if ch == "\t" {
                    flush()
                    s += "<w:r>" + props.rPr + "<w:tab/></w:r>"
                } else { buf.append(ch) }
            }
            flush()
            return s
        }

        private mutating func runs(_ inl: [Inline], props: RunProps) -> String {
            var s = ""
            for i in inl {
                switch i {
                case .text(let t): s += run(text: t, props: props)
                case .code(let t): s += run(text: t, props: props.with { $0.code = true })
                case .emphasis(let x): s += runs(x, props: props.with { $0.italic = true })
                case .strong(let x): s += runs(x, props: props.with { $0.bold = true })
                case .strike(let x): s += runs(x, props: props.with { $0.strike = true })
                case .lineBreak: s += "<w:r><w:br/></w:r>"
                case .link(let label, let dest):
                    if let url = Writer.safeURL(dest) {
                        let id = "rIdL\(relationships.count + 1)"
                        relationships.append((id, "http://schemas.openxmlformats.org/officeDocument/2006/relationships/hyperlink", url, true))
                        s += #"<w:hyperlink r:id="\#(id)">"# + runs(label, props: props.with { $0.link = true }) + "</w:hyperlink>"
                    } else {
                        report.relativeLinks += Writer.isWebLike(dest) ? 0 : 1
                        s += runs(label, props: props)
                        if !dest.isEmpty, !dest.hasPrefix("#") { s += run(text: " (\(dest))", props: props) }
                    }
                case .image(let alt, let dest):
                    s += image(alt: alt, dest: dest, props: props)
                }
            }
            return s
        }

        /// http, https and mailto links only; anything else (a script, a file path) is shown as text.
        static func safeURL(_ d: String) -> String? {
            let t = d.trimmingCharacters(in: .whitespaces)
            let lower = t.lowercased()
            guard lower.hasPrefix("http://") || lower.hasPrefix("https://") || lower.hasPrefix("mailto:") else { return nil }
            guard !t.unicodeScalars.contains(where: { $0.value < 0x20 || $0.value == 0x7F }), t.utf8.count <= 4096 else { return nil }
            return t
        }

        static func isWebLike(_ d: String) -> Bool { d.contains("://") || d.lowercased().hasPrefix("mailto:") }

        private mutating func image(alt: String, dest: String, props: RunProps) -> String {
            func fallback() -> String { run(text: alt.isEmpty ? "[image]" : alt, props: props) }
            if Writer.isWebLike(dest) || dest.lowercased().hasPrefix("data:") { report.remoteImages += 1; return fallback() }
            guard media.count < DocxExport.maxImages, let data = imageLoader(dest),
                  data.count <= DocxExport.maxImageBytes, imageBytes + data.count <= DocxExport.maxTotalImageBytes,
                  let info = ImageInfo.read(data) else { report.missingImages += 1; return fallback() }
            imageBytes += data.count
            let name = "image\(media.count + 1).\(info.ext)"
            media.append((name, data))
            imageExtensions.insert(info.ext)
            let id = "rIdI\(media.count)"
            relationships.append((id, "http://schemas.openxmlformats.org/officeDocument/2006/relationships/image", "media/" + name, false))
            // size: 96 pixels per inch, at most 6 inches wide (5486400 EMU), proportions kept
            var cx = Double(info.width) * 9525, cy = Double(info.height) * 9525
            let maxW = 5_486_400.0
            if cx > maxW { cy *= maxW / cx; cx = maxW }
            let w = Int(max(cx, 9525)), h = Int(max(cy, 9525))
            let docPr = nextDocPr; nextDocPr += 1
            let descr = Writer.escape(alt)
            return "<w:r>" + props.rPr + #"<w:drawing><wp:inline distT="0" distB="0" distL="0" distR="0"><wp:extent cx="\#(w)" cy="\#(h)"/><wp:docPr id="\#(docPr)" name="Picture \#(docPr)" descr="\#(descr)"/><wp:cNvGraphicFramePr/><a:graphic><a:graphicData uri="http://schemas.openxmlformats.org/drawingml/2006/picture"><pic:pic><pic:nvPicPr><pic:cNvPr id="\#(docPr)" name="\#(name)" descr="\#(descr)"/><pic:cNvPicPr/></pic:nvPicPr><pic:blipFill><a:blip r:embed="\#(id)"/><a:stretch><a:fillRect/></a:stretch></pic:blipFill><pic:spPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="\#(w)" cy="\#(h)"/></a:xfrm><a:prstGeom prst="rect"><a:avLst/></a:prstGeom></pic:spPr></pic:pic></a:graphicData></a:graphic></wp:inline></w:drawing></w:r>"#
        }
    }
}

/// The marks of a run, written in the order the schema wants (rStyle first, then b, i, strike, then color and underline).
struct RunProps {
    var bold = false, italic = false, strike = false, code = false, link = false

    func with(_ change: (inout RunProps) -> Void) -> RunProps { var c = self; change(&c); return c }

    var rPr: String {
        var s = ""
        if code { s += #"<w:rStyle w:val="InlineCode"/>"# } else if link { s += #"<w:rStyle w:val="Hyperlink"/>"# }
        if bold { s += "<w:b/>" }
        if italic { s += "<w:i/>" }
        if strike { s += "<w:strike/>" }
        if code && link { s += #"<w:color w:val="0563C1"/><w:u w:val="single"/>"# }
        return s.isEmpty ? "" : "<w:rPr>" + s + "</w:rPr>"
    }
}

/// Type and size of a PNG, JPEG or GIF, read from its own header bytes (the file name is not trusted).
struct ImageInfo: Equatable {
    let ext: String
    let width: Int
    let height: Int

    static func read(_ d: [UInt8]) -> ImageInfo? {
        func be32(_ i: Int) -> Int { Int(d[i]) << 24 | Int(d[i + 1]) << 16 | Int(d[i + 2]) << 8 | Int(d[i + 3]) }
        func be16(_ i: Int) -> Int { Int(d[i]) << 8 | Int(d[i + 1]) }
        func le16(_ i: Int) -> Int { Int(d[i]) | Int(d[i + 1]) << 8 }
        let ok: (Int, Int) -> Bool = { w, h in w > 0 && h > 0 && w <= 100_000 && h <= 100_000 }
        if d.count >= 24, Array(d[0..<8]) == [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A], Array(d[12..<16]) == Array("IHDR".utf8) {
            let w = be32(16), h = be32(20)
            return ok(w, h) ? ImageInfo(ext: "png", width: w, height: h) : nil
        }
        if d.count >= 10, Array(d[0..<4]) == Array("GIF8".utf8) {
            let w = le16(6), h = le16(8)
            return ok(w, h) ? ImageInfo(ext: "gif", width: w, height: h) : nil
        }
        if d.count >= 4, d[0] == 0xFF, d[1] == 0xD8 {
            var i = 2
            while i + 9 < d.count {
                guard d[i] == 0xFF else { i += 1; continue }
                let m = d[i + 1]
                if m == 0xFF { i += 1; continue }
                if m == 0xD8 || m == 0x01 || (0xD0...0xD7).contains(m) { i += 2; continue }
                let len = be16(i + 2)
                if (0xC0...0xCF).contains(m), m != 0xC4, m != 0xC8, m != 0xCC {
                    let h = be16(i + 5), w = be16(i + 7)
                    return ok(w, h) ? ImageInfo(ext: "jpeg", width: w, height: h) : nil
                }
                if len < 2 { return nil }
                i += 2 + len
            }
        }
        return nil
    }
}
