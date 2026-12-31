// R7-10 (FR-WS-004, AC-WORK-016): a saved window frame is made safe before it is used: fully visible on the screens that exist now, and not
// smaller than the minimum size. Pure. Where frames are stored stays the app's own storage, never the workspace.
//
// Rules (checked by `WindowFrameRestoreTests`):
//   - A frame that is covered by the screens (one or several side by side) and is not smaller than the minimum comes back unchanged.
//   - Otherwise the screen with the most overlap is chosen; if the frame touches none (the screen was unplugged), the first screen
//     (the main screen) is used.
//   - The size is made at least the minimum, then at most the screen size (the screen wins if it is smaller than the minimum), and the
//     frame is moved just enough to lie inside that screen.
//   - No screens: the frame is only given the minimum size. A frame with a size that is not a finite number gets the minimum size and
//     is placed in the main screen.

import Foundation

public enum WindowFrameRestore {
    public struct Frame: Sendable, Equatable {
        public var x: Double, y: Double, width: Double, height: Double
        public init(x: Double, y: Double, width: Double, height: Double) {
            self.x = x; self.y = y; self.width = width; self.height = height
        }
        var maxX: Double { x + width }
        var maxY: Double { y + height }
        var area: Double { max(0, width) * max(0, height) }
        var isFinite: Bool { [x, y, width, height].allSatisfy(\.isFinite) }
        func overlapArea(with o: Frame) -> Double {
            let w = min(maxX, o.maxX) - max(x, o.x)
            let h = min(maxY, o.maxY) - max(y, o.y)
            return w > 0 && h > 0 ? w * h : 0
        }
    }

    public struct Size: Sendable, Equatable {
        public var width: Double, height: Double
        public init(width: Double, height: Double) { self.width = width; self.height = height }
    }

    /// `screens` are the visible frames of the screens, the main screen first.
    public static func restore(saved: Frame, screens: [Frame], minimum: Size) -> Frame {
        var frame = saved
        guard let main = screens.first else {
            frame.width = max(frame.width.isFinite ? frame.width : 0, minimum.width)
            frame.height = max(frame.height.isFinite ? frame.height : 0, minimum.height)
            return frame
        }
        if saved.isFinite, saved.width >= minimum.width, saved.height >= minimum.height {
            let covered = screens.reduce(0) { $0 + saved.overlapArea(with: $1) }
            if covered >= saved.area - 0.5 { return saved }
        }
        var screen = main
        if saved.isFinite {
            var best = 0.0
            for s in screens {
                let a = saved.overlapArea(with: s)
                if a > best { best = a; screen = s }
            }
        } else {
            // Each number that is not usable is replaced; the ones that are fine are kept.
            frame = Frame(x: saved.x.isFinite ? saved.x : main.x, y: saved.y.isFinite ? saved.y : main.y,
                          width: saved.width.isFinite ? saved.width : 0, height: saved.height.isFinite ? saved.height : 0)
        }
        frame.width = min(max(frame.width.isFinite ? frame.width : 0, minimum.width), screen.width)
        frame.height = min(max(frame.height.isFinite ? frame.height : 0, minimum.height), screen.height)
        frame.x = min(max(frame.x, screen.x), screen.maxX - frame.width)
        frame.y = min(max(frame.y, screen.y), screen.maxY - frame.height)
        return frame
    }
}
