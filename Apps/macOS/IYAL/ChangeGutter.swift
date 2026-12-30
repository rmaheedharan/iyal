// Change bars for the editor (GIT-GUTTER-2, FR-WS-008, AC-WORK-009). The pure part: from a list of changed line
// regions and the place of each line on screen, the thin bars to draw beside the text (green added, blue changed, a
// small red mark where lines were removed). It reads nothing and writes nothing (GIT-READONLY-001); the ruler view
// only draws what this returns. The regions come from the line change map (GIT-GUTTER-1).
import Foundation

enum ChangeGutter {
    enum Kind: Sendable, Equatable { case added, changed, removed }

    /// A changed region. Lines count from 0. `.removed` has no lines of its own: the mark sits at the top of `line`
    /// (the line after the removed ones); `line` equal to the line count means the end of the text.
    struct Region: Sendable, Equatable {
        let kind: Kind
        let line: Int
        let lineCount: Int
        init(_ kind: Kind, line: Int, lineCount: Int = 1) {
            self.kind = kind
            self.line = max(0, line)
            self.lineCount = kind == .removed ? 0 : max(1, lineCount)
        }
    }

    /// One bar to draw, in the ruler's own coordinates.
    struct Bar: Sendable, Equatable {
        let kind: Kind
        let y: Double
        let height: Double
    }

    /// Height of the mark for removed lines.
    static let removedMarkHeight = 3.0
    /// The app setting behind View > Show Change Bars (an app preference, never kept in the workspace).
    static let showKey = "IYAL.showChangeBars"

    static func isShown(in defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: showKey) as? Bool ?? true
    }

    /// The bars for the regions that are visible. `frame(line)` gives the top and height of a line, or nil when the
    /// line is not laid out; lines from `lineCount` on are not asked for except the end of the text for a removed
    /// mark. Adjacent regions of one kind join into one bar. A bar is cut to the visible band `visible`. When
    /// `visibleLines` is given, regions clearly outside those lines are skipped before `frame` is asked, so far-away
    /// text is never laid out just to draw (a big file with changes far from the view).
    static func bars(for regions: [Region], lineCount: Int, visible: ClosedRange<Double>,
                     visibleLines: ClosedRange<Int>? = nil,
                     frame: (Int) -> (y: Double, height: Double)?) -> [Bar] {
        guard lineCount > 0 else { return [] }
        var result: [Bar] = []
        func add(_ kind: Kind, _ top: Double, _ height: Double) {
            let lo = max(top, visible.lowerBound), hi = min(top + height, visible.upperBound)
            guard hi > lo else { return }
            if let last = result.last, last.kind == kind, kind != .removed, abs(last.y + last.height - lo) < 0.5 {
                result[result.count - 1] = Bar(kind: kind, y: last.y, height: hi - last.y)
            } else {
                result.append(Bar(kind: kind, y: lo, height: hi - lo))
            }
        }
        let near = regions.filter { region in
            guard let lines = visibleLines else { return true }
            let last = region.line + max(region.lineCount, 1) - 1
            return last >= lines.lowerBound - 1 && region.line <= lines.upperBound + 1
        }
        for region in near.sorted(by: { ($0.line, $0.kind == .removed ? 1 : 0) < ($1.line, $1.kind == .removed ? 1 : 0) }) {
            switch region.kind {
            case .removed:
                if region.line < lineCount, let f = frame(region.line) {
                    add(.removed, f.y - removedMarkHeight / 2, removedMarkHeight)
                } else if region.line >= lineCount, let f = frame(lineCount - 1) {
                    add(.removed, f.y + f.height - removedMarkHeight / 2, removedMarkHeight)
                }
            case .added, .changed:
                let first = min(region.line, lineCount - 1)
                let last = min(region.line + region.lineCount - 1, lineCount - 1)
                guard region.line < lineCount, let top = frame(first), let bottom = frame(last) else { continue }
                add(region.kind, top.y, bottom.y + bottom.height - top.y)
            }
        }
        return result
    }
}
