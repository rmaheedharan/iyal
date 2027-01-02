// PREVIEW-1 (FR-DOC-005 tables and images, read only): the Preview pane at the trailing side of the window.
//
// It shows the open Markdown file as formatted blocks, including tables and local images. It is read only: it reads
// the window text and image files inside the open folder, and writes nothing. Remote images are never fetched.
// Mermaid, HTML and front matter are shown as source (UXC-DOC-02 DOC-G04, DOC-U01).
import AppKit
import ImageIO
import SwiftUI

/// PREVIEW-2: true while the preview is drawn into a PDF. Then nothing scrolls sideways, long lines wrap and images
/// are read at once (the renderer draws one frame).
private struct PreviewExportingKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    var previewExporting: Bool {
        get { self[PreviewExportingKey.self] }
        set { self[PreviewExportingKey.self] = newValue }
    }
}

private struct PreviewTaskToggleKey: EnvironmentKey { nonisolated(unsafe) static var defaultValue: ((Int, String) -> Void)? = nil }
extension EnvironmentValues {
    var previewTaskToggle: ((Int, String) -> Void)? {
        get { self[PreviewTaskToggleKey.self] }
        set { self[PreviewTaskToggleKey.self] = newValue }
    }
}

private struct PreviewLinksKey: EnvironmentKey { static let defaultValue: PreviewLinkContext? = nil }
extension EnvironmentValues {
    var previewLinks: PreviewLinkContext? {
        get { self[PreviewLinksKey.self] }
        set { self[PreviewLinksKey.self] = newValue }
    }
}

/// Adds the Preview toolbar button (Opt+Cmd+P) and the trailing pane to the workspace window.
struct MarkdownPreviewHost: ViewModifier {
    let model: WorkspaceModel
    let tools: EditorTools
    @AppStorage("preview.shown") private var shown = false
    /// R4-UI-5 (AC-UX-006): the width of the whole window (measured outside the inspector), so the preview can step aside when the editor would get under 520 pt.
    @State private var windowWidth = 1180.0

    /// What the user asked for, unless the window is too narrow for it. The saved choice is not changed, so the preview
    /// comes back by itself when the window is wide enough again.
    private var fits: Bool {
        !WindowLayoutRules.layout(windowWidth: windowWidth, wants: .init(sidebar: true, preview: true, inspector: false))
            .hiddenForRoom.contains(.preview)
    }

    func body(content: Content) -> some View {
        content
            .inspector(isPresented: Binding(get: { shown && fits }, set: { newValue in if fits || !newValue { shown = newValue } })) {
                MarkdownPreviewPane(text: model.selectionIsMarkdown ? model.text : nil,
                                    documentURL: model.selection?.url,
                                    workspaceRoot: model.root,
                                    openFile: { [model] url in model.openLinkedFile(url) },
                                    toggleTask: { [tools] index, text in tools.toggleTaskBox(index: index, expectedText: text) })
                    .inspectorColumnWidth(min: 280, ideal: 420, max: 900)
            }
            // Measured after .inspector, so it is the whole window (sidebar, editor and preview): opening the preview cannot change it.
            .onGeometryChange(for: Double.self) { Double($0.size.width) } action: { windowWidth = $0 }
            .toolbar {
                ToolbarItem {
                    Button { shown.toggle() } label: { Label("Preview", systemImage: "sidebar.right") }
                        .help(fits || shown ? "Show or hide the formatted preview (\u{2325}\u{2318}P)"
                                            : "The window is too narrow for the preview. Make it wider.")
                        .disabled(!fits && !shown)
                        .keyboardShortcut("p", modifiers: [.command, .option])
                        .accessibilityIdentifier("preview.toggle")
                }
            }
    }
}

struct MarkdownPreviewPane: View {
    /// nil when the open item is not a Markdown file.
    let text: String?
    let documentURL: URL?
    let workspaceRoot: URL?
    /// Called when a link to a file in the open folder is clicked.
    var openFile: (URL) -> Void = { _ in }
    /// PREVIEW-12: a task box of the document itself (not in a quote) was clicked: its number and its text.
    var toggleTask: ((Int, String) -> Void)?
    /// R5-14: the caret place (UTF-16 offset) of the editor; nil switches following off. When it changes, the preview shows
    /// the heading of the caret's section. A preview the user scrolled by hand is only moved when the caret moves again.
    var followCaret: Int?
    @State private var document = PreviewDocument(blocks: [], truncated: false)

    var body: some View {
        Group {
            if text == nil {
                Text("Select a Markdown file to preview it.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if document.truncated && document.blocks.isEmpty {
                Text("This document is too large to preview.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                ScrollView {
                    // Lazy: a long document only builds the blocks that are near the window.
                    LazyVStack(alignment: .leading, spacing: 12) {
                        PreviewBlocks(blocks: document.blocks, documentURL: documentURL, workspaceRoot: workspaceRoot,
                                      topLevel: true)
                        if document.truncated {
                            Text("The preview stops here because the document is long.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(20)
                    .frame(maxWidth: 720, alignment: .leading)
                    .frame(maxWidth: .infinity)
                }
                .onChange(of: followCaret) {
                    guard let caret = followCaret, let source = text,
                          PreviewSync.shouldFollow(settingOn: true, userIsScrolling: false),
                          let index = PreviewSync.blockIndex(caret: caret, text: source, blocks: document.blocks) else { return }
                    withAnimation { proxy.scrollTo("top-\(index)", anchor: .top) }
                }
                .environment(\.openURL, OpenURLAction { url in
                    // `#section` links scroll to the heading; a file link opens in IYAL; web links go to the system.
                    if let slug = PreviewAnchorURL.slug(of: url) {
                        if let index = PreviewAnchors.index(of: document.blocks)[slug] {
                            withAnimation { proxy.scrollTo("top-\(index)", anchor: .top) }
                        }
                        return .handled
                    }
                    if url.isFileURL { openFile(url); return .handled }
                    return .systemAction
                })
                }
            }
        }
        // Rebuilt shortly after the text stops changing, off the main thread. A newer text cancels the older build.
        .task(id: text) {
            guard let source = text else { return }
            try? await Task.sleep(for: .milliseconds(150))
            if Task.isCancelled { return }
            let built = await Task.detached(priority: .userInitiated) { MarkdownPreviewModel.document(from: source) }.value
            if Task.isCancelled { return }
            document = built
        }
        .environment(\.previewLinks, PreviewLinkContext(documentURL: documentURL, workspaceRoot: workspaceRoot))
        .environment(\.previewTaskToggle, toggleTask)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Preview")
        .accessibilityIdentifier("preview.pane")
    }
}

struct PreviewBlocks: View {
    let blocks: [PreviewBlock]
    let documentURL: URL?
    let workspaceRoot: URL?
    /// Only the blocks of the document itself get a scroll id (`top-N`), so a `#section` link can scroll to a heading.
    var topLevel = false

    var body: some View {
        let taskStarts = topLevel ? Self.taskStarts(blocks) : []
        ForEach(Array(blocks.enumerated()), id: \.offset) { offset, block in
            if topLevel {
                PreviewBlockView(block: block, documentURL: documentURL, workspaceRoot: workspaceRoot,
                                 taskStart: taskStarts[offset]).id("top-\(offset)")
            } else {
                PreviewBlockView(block: block, documentURL: documentURL, workspaceRoot: workspaceRoot)
            }
        }
    }
}

extension PreviewBlocks {
    /// PREVIEW-12: for each top level block, how many task boxes of lists of the document itself come before it.
    /// Lists inside quotes and alerts are not counted: `TaskToggle` does not change those.
    static func taskStarts(_ blocks: [PreviewBlock]) -> [Int] {
        var count = 0
        return blocks.map { block in
            defer { if case .list(let items) = block { count += items.filter { $0.checked != nil }.count } }
            return count
        }
    }
}

private struct PreviewBlockView: View {
    let block: PreviewBlock
    let documentURL: URL?
    let workspaceRoot: URL?
    /// Set for a top level block: the number of the first task box of a list in it. Nil inside quotes (not clickable).
    var taskStart: Int?
    @Environment(\.previewTaskToggle) private var toggleTask
    @Environment(\.previewLinks) private var links

    var body: some View {
        switch block {
        case .heading(let level, let text):
            Text(PreviewInline.attributed(text, links: links))
                .font(Self.headingFont(level))
                .fontWeight(.semibold)
                .padding(.top, level <= 2 ? 6 : 2)
                .accessibilityAddTraits(.isHeader)
                .accessibilityHeading(Self.headingLevel(level))
                .textSelection(.enabled)
        case .paragraph(let text):
            // A single line break inside a paragraph is shown as a space (UXC-DOC-02 DOC-B12).
            Text(PreviewInline.attributed(text.replacingOccurrences(of: "\n", with: " "), links: links))
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        case .image(let alt, let source, let title):
            PreviewImageView(alt: alt, source: source, title: title, documentURL: documentURL, workspaceRoot: workspaceRoot)
        case .list(let items):
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(items.enumerated()), id: \.offset) { position, item in
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        if let checked = item.checked {
                            let box = Image(systemName: checked ? "checkmark.square" : "square")
                            if let taskStart, let toggleTask {
                                let number = taskStart + items[..<position].filter { $0.checked != nil }.count
                                Button { toggleTask(number, item.text) } label: { box }
                                    .buttonStyle(.plain)
                                    .help(checked ? "Click to mark as not done" : "Click to mark as done")
                                    .accessibilityLabel(checked ? "Done" : "Not done")
                            } else {
                                box.accessibilityLabel(checked ? "Done" : "Not done")
                            }
                        } else {
                            Text(item.marker).foregroundStyle(.secondary).monospacedDigit()
                        }
                        Text(PreviewInline.attributed(item.text, links: links))
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.leading, CGFloat(item.depth) * 20)
                }
            }
        case .quote(let blocks):
            HStack(alignment: .top, spacing: 10) {
                Rectangle().fill(.secondary.opacity(0.5)).frame(width: 3)
                VStack(alignment: .leading, spacing: 8) {
                    PreviewBlocks(blocks: blocks, documentURL: documentURL, workspaceRoot: workspaceRoot)
                }
                .foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Block quote")
        case .callout(let kind, let blocks):
            // GitHub alert: a coloured bar, an icon and the kind's name. The colour is not the only sign (icon and word).
            let style = Self.calloutStyle(kind)
            HStack(alignment: .top, spacing: 10) {
                Rectangle().fill(style.color).frame(width: 3)
                VStack(alignment: .leading, spacing: 6) {
                    Label(style.title, systemImage: style.symbol)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(style.color)
                    PreviewBlocks(blocks: blocks, documentURL: documentURL, workspaceRoot: workspaceRoot)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(style.title)
        case .code(let language, let text):
            PreviewSourceBox(label: language, text: text, accessibility: "Code", highlight: language)
        case .diagram(let source):
            PreviewDiagramBlock(source: source)
        case .source(let label, let text):
            PreviewSourceBox(label: label, text: text, accessibility: "Markdown source")
        case .rule:
            Divider().padding(.vertical, 6)
        case .footnotes(let items):
            VStack(alignment: .leading, spacing: 4) {
                Divider().padding(.vertical, 4)
                ForEach(Array(items.enumerated()), id: \.offset) { _, note in
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("\(note.number).").foregroundStyle(.secondary).monospacedDigit()
                        Text(PreviewInline.attributed(note.text, links: links))
                            .font(.footnote)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Footnotes")
        case .table(let header, let alignments, let rows):
            PreviewTableView(header: header, alignments: alignments, rows: rows)
        case .tableOfContents(let entries, let more):
            // Each line is a link to its heading (the same `#section` links as in the text).
            VStack(alignment: .leading, spacing: 3) {
                ForEach(Array(entries.enumerated()), id: \.offset) { _, entry in
                    Text(PreviewInline.attributed("[\(Self.escapedLabel(entry.title))](#\(entry.anchor))", links: links))
                        .padding(.leading, CGFloat(entry.depth) * 16)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if more > 0 { Text("and \(more) more").foregroundStyle(.secondary) }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Table of contents")
        }
    }

    /// A heading title as the text of a Markdown link: the characters that mean something in a link label are escaped.
    private static func escapedLabel(_ title: String) -> String {
        var out = ""
        for ch in title {
            if "\\[]*_`~<>!".contains(ch) { out.append("\\") }
            out.append(ch)
        }
        return out
    }

    private static func calloutStyle(_ kind: PreviewCalloutKind) -> (title: String, symbol: String, color: Color) {
        switch kind {
        case .note: return ("Note", "info.circle", .blue)
        case .tip: return ("Tip", "lightbulb", .green)
        case .important: return ("Important", "exclamationmark.bubble", .purple)
        case .warning: return ("Warning", "exclamationmark.triangle", .orange)
        case .caution: return ("Caution", "xmark.octagon", .red)
        }
    }

    private static func headingFont(_ level: Int) -> Font {
        switch level {
        case 1: return .title
        case 2: return .title2
        case 3: return .title3
        case 4: return .headline
        default: return .subheadline
        }
    }

    private static func headingLevel(_ level: Int) -> AccessibilityHeadingLevel {
        switch level {
        case 1: return .h1
        case 2: return .h2
        case 3: return .h3
        case 4: return .h4
        case 5: return .h5
        default: return .h6
        }
    }
}

/// Code and source blocks: monospaced on a fill; long lines scroll sideways (DOC-B10).
struct PreviewSourceBox: View {
    let label: String?
    let text: String
    let accessibility: String
    /// The language name of a fenced code block; colours come from `CodeHighlighter`. nil for plain source.
    var highlight: String?
    @Environment(\.previewExporting) private var exporting

    init(label: String?, text: String, accessibility: String, highlight: String? = nil) {
        self.label = label
        self.text = text
        self.accessibility = accessibility
        self.highlight = highlight
    }

    private var shown: AttributedString {
        let value = text.isEmpty ? " " : text
        return highlight == nil ? AttributedString(value) : CodeHighlighter.attributed(value, language: highlight)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let label, !label.isEmpty {
                Text(label).font(.caption).foregroundStyle(.secondary)
            }
            if exporting {
                Text(shown)
                    .font(.system(.body, design: .monospaced))
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                ScrollView(.horizontal) {
                    Text(shown)
                        .font(.system(.body, design: .monospaced))
                        .textSelection(.enabled)
                        .fixedSize(horizontal: true, vertical: true)
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 6))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibility)
    }
}

/// AC-DOC-003: header row, aligned columns, rows.
private struct PreviewTableView: View {
    let header: [String]
    let alignments: [PreviewAlignment]
    let rows: [[String]]
    @Environment(\.previewExporting) private var exporting
    @Environment(\.previewLinks) private var links

    var body: some View {
        if exporting { grid } else { ScrollView(.horizontal) { grid }.accessibilityElement(children: .contain).accessibilityLabel(label) }
    }

    private var label: String { "Table, \(rows.count) rows, \(header.count) columns" }

    private var grid: some View {
            Grid(alignment: .leading, horizontalSpacing: 0, verticalSpacing: 0) {
                GridRow {
                    ForEach(Array(header.enumerated()), id: \.offset) { column, cell in
                        cellView(cell, column: column).fontWeight(.semibold)
                    }
                }
                Divider().gridCellColumns(max(header.count, 1))
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    GridRow {
                        ForEach(Array(row.enumerated()), id: \.offset) { column, cell in
                            cellView(cell, column: column)
                        }
                    }
                    Divider().gridCellColumns(max(header.count, 1))
                }
            }
            .padding(.vertical, 2)
    }

    private func cellView(_ text: String, column: Int) -> some View {
        let alignment: Alignment
        switch column < alignments.count ? alignments[column] : .leading {
        case .leading: alignment = .leading
        case .center: alignment = .center
        case .trailing: alignment = .trailing
        }
        return Text(PreviewInline.attributed(text, links: links))
            .textSelection(.enabled)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .frame(minWidth: 60, alignment: alignment)
    }
}

/// What reading a preview image gave.
enum PreviewImageResult: Sendable {
    case data(Data)
    case note(String)
}

enum PreviewImageLoader {
    /// PREVIEW-1-F5: the file is opened once and everything is checked on the open handle, so a link put in place of the
    /// file after the path was checked cannot lead the read somewhere else. The last part of the path is never followed
    /// (`O_NOFOLLOW`); the handle must be a regular file under the size limit, and the place it really is must lie inside
    /// the open folder. Reads at most `maxBytes`, whatever the size says. Returns nil for anything else.
    static func readRegularFile(at url: URL, insideRoot root: URL) -> Data? {
        let fd = open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG, info.st_size <= off_t(PreviewImagePath.maxBytes) else { return nil }
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        guard fcntl(fd, F_GETPATH, &buffer) == 0 else { return nil }
        let opened = String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
        // The file must lie under the open folder. This is decided by the identity of the folders (device and inode of the
        // folder and of every folder above the file), not by comparing spellings: a case-insensitive disk or a path that
        // `/var` and `/private/var` both name cannot make it fail or pass wrongly (PREVIEW-1-F6).
        var rootInfo = stat()
        guard stat(root.path, &rootInfo) == 0, (rootInfo.st_mode & S_IFMT) == S_IFDIR else { return nil }
        var folder = (opened as NSString).deletingLastPathComponent
        var inside = false
        var steps = 0
        while folder.count > 1, steps < 256 {
            var info = stat()
            if stat(folder, &info) == 0, info.st_dev == rootInfo.st_dev, info.st_ino == rootInfo.st_ino { inside = true; break }
            folder = (folder as NSString).deletingLastPathComponent
            steps += 1
        }
        guard inside else { return nil }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: false)
        guard let data = try? handle.read(upToCount: PreviewImagePath.maxBytes + 1), data.count <= PreviewImagePath.maxBytes else { return nil }
        return data
    }

    /// Resolves the path (inside the open folder only) and reads the bytes of a regular file under the size limit.
    /// Blocking: call it off the main thread, except while exporting.
    static func read(source: String, documentURL: URL?, workspaceRoot: URL?) -> PreviewImageResult {
        guard let documentURL, let workspaceRoot else { return .note("Image not shown.") }
        let folder = documentURL.deletingLastPathComponent()
        switch PreviewImagePath.resolve(source, documentFolder: folder, workspaceRoot: workspaceRoot) {
        case .remote:
            return .note("Web image not loaded. IYAL does not fetch web images.")
        case .outsideWorkspace:
            return .note("Image is outside the open folder, so it is not shown.")
        case .unsupported(let reason):
            return .note(reason + ".")
        case .file(let url):
            guard let data = readRegularFile(at: url, insideRoot: workspaceRoot)
            else { return .note(PreviewImagePath.notFoundNote(source: source, name: url.lastPathComponent)) }
            return .data(data)
        }
    }
}

/// AC-DOC-004 (first part): a local image inside the open folder. Remote and outside images show a note; nothing is fetched.
private struct PreviewImageView: View {
    let alt: String
    let source: String
    let title: String?
    let documentURL: URL?
    let workspaceRoot: URL?
    @Environment(\.previewExporting) private var exporting
    @State private var image: NSImage?
    @State private var note: String?
    /// SVG-2: set when parts of an SVG were left out.
    @State private var caption: String?

    var body: some View {
        if exporting {
            // The PDF renderer draws one frame, so the file is read here, not in a task.
            content(from: Self.make(PreviewImageLoader.read(source: source, documentURL: documentURL, workspaceRoot: workspaceRoot), source: source))
        } else {
            content(from: (image, note, caption))
                // The document and folder are part of the id: the same relative name in another document is another file.
                .task(id: [source, documentURL?.path ?? "", workspaceRoot?.path ?? ""]) { await load() }
        }
    }

    private static func make(_ result: PreviewImageResult, source: String,
                             checkedSVG: SvgSanitizer.Result? = nil) -> (NSImage?, String?, String?) {
        switch result {
        case .data(let data):
            if isSVG(source) { return svgPicture(data, checked: checkedSVG) }
            if let picture = downsampled(data) { return (picture, nil, nil) }
            return (nil, "Image not readable.", nil)
        case .note(let text):
            return (nil, text, nil)
        }
    }

    nonisolated private static func isSVG(_ source: String) -> Bool {
        let path = source.split(whereSeparator: { $0 == "#" || $0 == "?" }).first.map(String.init) ?? source
        return (path as NSString).pathExtension.lowercased() == "svg"
    }

    /// SVG-1, SVG-2 (SVG-ALLOW-001): the picture is drawn from the safe copy only; the file on disk is never changed.
    /// `checked` is the allow-list result when it was already made off the main thread.
    private static func svgPicture(_ data: Data, checked: SvgSanitizer.Result?) -> (NSImage?, String?, String?) {
        guard let text = checked == nil ? String(data: data, encoding: .utf8) : "" else { return (nil, "This SVG can\u{2019}t be read.", nil) }
        let result = checked ?? SvgSanitizer.sanitize(text)
        guard let safe = result.svg else {
            return (nil, SvgSanitizer.refusalText(result.refusal ?? .notSVG), nil)
        }
        guard let picture = NSImage(data: Data(safe.utf8)), picture.size.width > 0, picture.size.height > 0 else {
            return (nil, "This SVG can\u{2019}t be shown.", nil)
        }
        return (picture, nil, SvgSanitizer.caption(for: result))
    }

    /// Decodes at most `maxPixels` on the long side, so a huge picture cannot use all memory (the file size limit alone
    /// does not bound the decoded size). The orientation of the file is applied.
    private static let maxPixels = 3000

    private static func downsampled(_ data: Data) -> NSImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        // Pictures within the limit keep their own size and scale (a 2x picture is not shown twice as big).
        if let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
           let width = properties[kCGImagePropertyPixelWidth] as? Int,
           let height = properties[kCGImagePropertyPixelHeight] as? Int,
           max(width, height) <= maxPixels {
            return NSImage(data: data)
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
    }

    @ViewBuilder
    private func content(from state: (NSImage?, String?, String?)) -> some View {
        if let image = state.0 {
            VStack(alignment: .leading, spacing: 4) {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: image.size.width > 0 ? image.size.width : nil)
                    .accessibilityLabel(alt.isEmpty ? "Image" : alt)
                    .help(title ?? alt)
                if let caption = state.2 {
                    Text(caption).font(.caption).foregroundStyle(.secondary)
                }
            }
        } else {
            Label(state.1 ?? "Loading image\u{2026}", systemImage: "photo")
                .foregroundStyle(.secondary)
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 6))
                .accessibilityLabel(alt.isEmpty ? (state.1 ?? "Image") : "\(alt). \(state.1 ?? "")")
        }
    }

    private func load() async {
        image = nil
        note = nil
        let (documentURL, workspaceRoot, source) = (self.documentURL, self.workspaceRoot, self.source)
        // Read the bytes off the main thread; the picture is made here.
        // The SVG allow-list also runs here, off the main thread (a big SVG must not stop the window).
        let (result, checked) = await Task.detached(priority: .userInitiated) { () -> (PreviewImageResult, SvgSanitizer.Result?) in
            let read = PreviewImageLoader.read(source: source, documentURL: documentURL, workspaceRoot: workspaceRoot)
            if case .data(let data) = read, Self.isSVG(source) {
                return (read, String(data: data, encoding: .utf8).map(SvgSanitizer.sanitize)
                    ?? SvgSanitizer.Result(svg: nil, removed: [], removedCount: 0, refusal: .notSVG))
            }
            return (read, nil)
        }.value
        if Task.isCancelled { return }
        (image, note, caption) = Self.make(result, source: source, checkedSVG: checked)
    }
}

extension WorkspaceModel {
    /// FR-DOC-008: a click on a link to another Markdown file in the open folder opens it, through the normal `select`
    /// (so the question about unsaved edits still comes first). A file that is not in the list is ignored.
    func openLinkedFile(_ url: URL) {
        let wanted = PreviewImagePath.realPath(url).path
        guard let file = files.first(where: { PreviewImagePath.realPath($0.url).path == wanted }) else {
            // A folder, a file of another type or a file that is not in the list: say so, do nothing else.
            showNotice("That link does not go to a Markdown file in this folder.")
            return
        }
        select(file)
    }
}

extension CodeHighlighter {
    /// The code as styled text: comments grey, strings red, numbers blue, keywords pink. The characters are the same as
    /// in `code`; only colours are added. Pieces are cut on UTF-16 offsets and joined, so no index conversion is needed.
    static func attributed(_ code: String, language: String?) -> AttributedString {
        let tokens = CodeTokenCache.shared.tokens(in: code, language: language)
        guard !tokens.isEmpty else { return AttributedString(code) }
        let units = Array(code.utf16)
        var result = AttributedString()
        var position = 0
        func piece(_ from: Int, _ to: Int) -> String { String(decoding: units[from..<to], as: UTF16.self) }
        for token in tokens where token.location >= position && token.location + token.length <= units.count {
            if token.location > position { result += AttributedString(piece(position, token.location)) }
            var styled = AttributedString(piece(token.location, token.location + token.length))
            switch token.kind {
            case .keyword: styled.foregroundColor = .pink
            case .string: styled.foregroundColor = .red
            case .comment: styled.foregroundColor = .secondary
            case .number: styled.foregroundColor = .blue
            }
            result += styled
            position = token.location + token.length
        }
        if position < units.count { result += AttributedString(piece(position, units.count)) }
        return result
    }
}
