// The editor's change bars (GIT-GUTTER-2, FR-WS-008, AC-WORK-009): a thin ruler beside the text with a bar for each
// changed line against Git HEAD. Read only: the map comes from `GitDiff.lineChanges` (GIT-GUTTER-1) and the ruler
// only draws. Reads run off the main actor; after typing, the map moves once the user pauses, not on every key,
// and the lines are split off the main actor too (a large file never stalls typing).
import AppKit
import MarkdownParser

extension ChangeGutter {
    /// Runs of lines with the same mark, and the places where lines were removed (`LineChangeMap` counts from 1).
    static func regions(from map: LineChangeMap) -> [Region] {
        var result: [Region] = []
        var run: (kind: Kind, first: Int, count: Int)?
        func flush() {
            if let r = run { result.append(Region(r.kind, line: r.first - 1, lineCount: r.count)) }
            run = nil
        }
        for line in map.marks.keys.sorted() {
            let kind: Kind = map.marks[line] == .added ? .added : .changed
            if let r = run, r.kind == kind, r.first + r.count == line { run = (kind, r.first, r.count + 1) }
            else { flush(); run = (kind, line, 1) }
        }
        flush()
        for place in map.removedBefore { result.append(Region(.removed, line: place - 1)) }
        return result
    }

    /// UTF-16 offset of the start of every line (lines end at "\n"). One entry per line, so an empty text has one.
    static func lineStarts(of text: String) -> [Int] {
        var starts = [0]
        var offset = 0
        for unit in text.utf16 {
            offset += 1
            if unit == 10 { starts.append(offset) }
        }
        return starts
    }
}

/// The thin vertical ruler. It holds what to draw and draws it; it never changes the text.
@MainActor
final class ChangeBarRuler: NSRulerView {
    private var regions: [ChangeGutter.Region] = []
    private var lineStarts: [Int] = []
    static let width: CGFloat = 6

    init(scrollView: NSScrollView) {
        super.init(scrollView: scrollView, orientation: .verticalRuler)
        ruleThickness = Self.width
        clientView = scrollView.documentView
    }

    required init(coder: NSCoder) { fatalError("not used") }

    override var requiredThickness: CGFloat { Self.width }

    func show(regions: [ChangeGutter.Region], lineStarts: [Int]) {
        self.regions = regions
        self.lineStarts = lineStarts
        needsDisplay = true
    }

    override func drawHashMarksAndLabels(in rect: NSRect) {
        guard !regions.isEmpty, let textView = clientView as? NSTextView,
              let layout = textView.textLayoutManager, let content = layout.textContentManager else { return }
        let starts = lineStarts
        let origin = textView.textContainerOrigin
        let frame: (Int) -> (y: Double, height: Double)? = { [weak self, weak textView] line in
            guard let self, let textView, line >= 0, line < starts.count,
                  let location = content.location(layout.documentRange.location, offsetBy: starts[line]),
                  let fragment = layout.textLayoutFragment(for: location) else { return nil }
            let f = fragment.layoutFragmentFrame
            let r = self.convert(NSRect(x: 0, y: f.minY + origin.y, width: 1, height: f.height), from: textView)
            return (Double(r.minY), Double(r.height))
        }
        let band = Double(bounds.minY)...Double(bounds.maxY)
        // The lines on screen, found from the two edges of the visible text, so far-away text is not laid out.
        func line(atY y: CGFloat) -> Int? {
            guard let fragment = layout.textLayoutFragment(for: CGPoint(x: 0, y: max(0, y - origin.y))) else { return nil }
            let offset = content.offset(from: layout.documentRange.location, to: fragment.rangeInElement.location)
            var lo = 0, hi = starts.count - 1
            while lo < hi {
                let mid = (lo + hi + 1) / 2
                if starts[mid] <= offset { lo = mid } else { hi = mid - 1 }
            }
            return lo
        }
        let visibleRect = textView.visibleRect
        var lines: ClosedRange<Int>?
        if let first = line(atY: visibleRect.minY), let last = line(atY: visibleRect.maxY), first <= last { lines = first...last }
        for bar in ChangeGutter.bars(for: regions, lineCount: starts.count, visible: band, visibleLines: lines, frame: frame) {
            let color: NSColor
            switch bar.kind {
            case .added: color = .systemGreen
            case .changed: color = .systemBlue
            case .removed: color = .systemRed
            }
            color.setFill()
            NSRect(x: bounds.maxX - 4, y: CGFloat(bar.y), width: 3, height: CGFloat(bar.height)).fill()
        }
    }
}

/// One per window: keeps the map of the open file and tells the ruler. The window's view calls it when the file,
/// the text or the folder listing changes.
@MainActor
final class ChangeBars {
    private(set) var map: LineChangeMap?
    /// The text the map describes (moving the map needs the old and the new text).
    private var mapText = ""
    /// Counts reads; a newer read drops an older one. Typing never touches it.
    private var readGeneration = 0
    /// Counts moves after typing; a read that finishes drops a move that was waiting.
    private var moveGeneration = 0
    private(set) var readTask: Task<Void, Never>?
    private(set) var moveTask: Task<Void, Never>?
    private var shownKey: String?
    /// How long typing must pause before the map moves.
    var pause: Duration = .milliseconds(400)
    /// Reads the map of one file from git (tests replace it).
    var read: @Sendable (String, URL) -> LineChangeMap? = { GitDiff.lineChanges(ofPath: $0, in: $1) }

    /// Reads the map of `path` from git, off the main actor. When the file is another one than before, the old map
    /// is dropped and the ruler cleared first, so bars of one file are never drawn on another. `current` gives the
    /// editor's text and whether it is the saved text, when the read has finished: a read of the saved file says
    /// nothing about unsaved typing, so a dirty editor keeps its moved map and the next listing after the save reads again.
    func reload(path: String?, root: URL?, tools: EditorTools, current: @escaping @MainActor () -> (text: String, saved: Bool)) {
        readGeneration += 1
        let mine = readGeneration
        readTask?.cancel()
        let key = path.flatMap { p in root.map { $0.path + "\u{0}" + p } }
        if key != shownKey { clear(tools) }
        shownKey = key
        guard ChangeGutter.isShown(), let path, let root else { clear(tools); return }
        let reader = read
        readTask = Task { [weak self, weak tools] in
            let found = await Task.detached(priority: .utility) { reader(path, root) }.value
            guard let self, let tools, !Task.isCancelled, mine == self.readGeneration else { return }
            let now = current()
            guard now.saved else { return }
            let text = now.text
            let starts = found == nil ? [] : await Task.detached(priority: .utility) { ChangeGutter.lineStarts(of: text) }.value
            guard !Task.isCancelled, mine == self.readGeneration else { return }
            self.moveGeneration += 1  // a move that was waiting is older than this read
            self.moveTask?.cancel()
            self.map = found
            self.mapText = text
            self.push(starts, to: tools)
        }
    }

    /// The text changed: move the map after a pause. A pending read is not touched.
    func textChanged(to text: String, tools: EditorTools) {
        guard let start = map else { return }
        moveGeneration += 1
        let mine = moveGeneration
        let old = mapText
        moveTask?.cancel()
        moveTask = Task { [weak self, weak tools] in
            try? await Task.sleep(for: self?.pause ?? .milliseconds(400))
            guard !Task.isCancelled else { return }
            let moved = await Task.detached(priority: .utility) { () -> (LineChangeMap, [Int]) in
                var m = start
                m.textChanged(from: old, to: text)
                return (m, ChangeGutter.lineStarts(of: text))
            }.value
            guard let self, let tools, !Task.isCancelled, mine == self.moveGeneration, self.map != nil else { return }
            self.map = moved.0
            self.mapText = text
            self.push(moved.1, to: tools)
        }
    }

    func clear(_ tools: EditorTools) {
        moveGeneration += 1
        moveTask?.cancel()
        map = nil
        mapText = ""
        tools.showChangeBars(regions: [], lineStarts: [])
    }

    private func push(_ starts: [Int], to tools: EditorTools) {
        let regions = map.map { ChangeGutter.regions(from: $0) } ?? []
        tools.showChangeBars(regions: regions, lineStarts: starts)
    }
}
