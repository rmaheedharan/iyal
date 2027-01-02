// R4-UI-5 (UXC-SHELL-01 W03..W05, AC-UX-006, UX_SPECIFICATION section 13): which panels fit in a window of a given width and how wide each is.
// Pure: a width goes in, a layout comes out. It places nothing by itself; the window code may use it to decide what to hide.
//
// Rules:
//   - The editor is never narrower than 520 pt (when the window itself is at least that wide).
//   - Each wanted panel starts at its ideal width and may shrink to its minimum before anything is hidden.
//   - When shrinking is not enough, the inspector (Assistant) is hidden first, then the preview, then the sidebar. A panel the user did not
//     ask for takes no room. Hiding is only for this window width: asking for the panel again when the window is wider shows it again.
//   - Width that is left over goes to the editor.
import Foundation

struct WindowLayout: Equatable, Sendable {
    /// nil: the panel is not shown (not wanted, or no room).
    var sidebar: Double?
    var preview: Double?
    var inspector: Double?
    var editor: Double

    var hiddenForRoom: Set<Panel> = []

    enum Panel: Hashable, Sendable { case sidebar, preview, inspector }
}

enum WindowLayoutRules {
    static let editorMinimum = 520.0

    struct Sizes: Equatable, Sendable {
        var ideal: Double
        var minimum: Double
    }

    static let sidebar = Sizes(ideal: 240, minimum: 200)
    static let preview = Sizes(ideal: 420, minimum: 280)
    static let inspector = Sizes(ideal: 320, minimum: 260)

    /// What the user wants open (a panel the user closed takes no room).
    struct Wants: Equatable, Sendable {
        var sidebar = true
        var preview = false
        var inspector = false
    }

    static func layout(windowWidth: Double, wants: Wants) -> WindowLayout {
        let width = windowWidth.isFinite ? max(windowWidth, 0) : 0
        var shown: [WindowLayout.Panel: Sizes] = [:]
        if wants.sidebar { shown[.sidebar] = sidebar }
        if wants.preview { shown[.preview] = preview }
        if wants.inspector { shown[.inspector] = inspector }
        var hidden = Set<WindowLayout.Panel>()
        let hideOrder: [WindowLayout.Panel] = [.inspector, .preview, .sidebar]

        while true {
            let minimumTotal = shown.values.reduce(editorMinimum) { $0 + $1.minimum }
            if minimumTotal <= width { break }
            guard let next = hideOrder.first(where: { shown[$0] != nil }) else { break }
            shown[next] = nil
            hidden.insert(next)
        }

        // Shrink from the ideal toward the minimum, the inspector first, only as far as needed.
        var widths: [WindowLayout.Panel: Double] = shown.mapValues { $0.ideal }
        var excess = widths.values.reduce(editorMinimum, +) - width
        for panel in hideOrder where excess > 0 {
            guard let sizes = shown[panel], let current = widths[panel] else { continue }
            let take = min(excess, current - sizes.minimum)
            widths[panel] = current - take
            excess -= take
        }
        let used = widths.values.reduce(0, +)
        return WindowLayout(sidebar: widths[.sidebar], preview: widths[.preview], inspector: widths[.inspector],
                            editor: max(width - used, 0), hiddenForRoom: hidden)
    }
}
