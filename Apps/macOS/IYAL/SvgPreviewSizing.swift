// R4-VIS-2 (AC-SVG-001; FR-DIAG-005): how big an SVG is shown in the preview. Pure rules, Foundation only.
// The picture is made smaller to fit the preview width and keeps its shape; it is never made bigger than its own size
// (no upscaling past 100%). A missing or zero size uses a safe default. A tall picture also obeys a maximum height.
import Foundation

enum SvgPreviewSizing {
    /// Shown when the file gives no usable size.
    static let defaultSize: (width: Double, height: Double) = (300, 150)
    /// The tallest a picture may be in the preview.
    static let defaultMaxHeight = 480.0
    /// Nothing is shown wider or taller than this, whatever the file says.
    static let hardLimit = 20_000.0

    /// The size to show. `natural` is the size the file gives (or nil); `availableWidth` is the width of the preview column.
    static func fit(natural: (width: Double, height: Double)?, availableWidth: Double,
                    maxHeight: Double = defaultMaxHeight) -> (width: Double, height: Double) {
        var width = natural?.width ?? 0
        var height = natural?.height ?? 0
        if !(width.isFinite && height.isFinite && width > 0 && height > 0) {
            (width, height) = defaultSize
        }
        width = min(width, hardLimit)
        height = min(height, hardLimit)
        let column = availableWidth.isFinite && availableWidth > 0 ? availableWidth : width
        let limitHeight = maxHeight.isFinite && maxHeight > 0 ? maxHeight : defaultMaxHeight
        // The scale only goes down: the smallest of "fit the width", "fit the height" and 100%.
        let scale = min(1.0, column / width, limitHeight / height)
        return (width * scale, height * scale)
    }
}
