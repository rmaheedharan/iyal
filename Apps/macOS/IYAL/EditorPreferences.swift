// R4-UI-1 (FR-DOC-002, AC-WORK-010, AC-UX-007): the saved editor font size, wrapping and preview font size.
// Values live in UserDefaults (app storage), never in the workspace. A bad value (wrong type, NaN, out of range) is ignored and the
// default is used; a value that is too big or too small is held inside the limits. The settings window that edits them is a follow-up.
import Foundation

enum EditorPreferences {
    static let fontSizeKey = "editor.fontSize"
    static let wrapKey = "editor.wrapLines"
    static let previewFontSizeKey = "preview.fontSize"

    static let fontSizeRange = 9.0...36.0
    static let previewFontSizeRange = 9.0...36.0
    static let defaultFontSize = 14.0
    static let defaultPreviewFontSize = 15.0
    static let defaultWrap = true

    static func clamp(_ value: Double, to range: ClosedRange<Double>) -> Double {
        min(max(value, range.lowerBound), range.upperBound)
    }

    private static func number(_ key: String, in defaults: UserDefaults) -> Double? {
        guard let d = defaults.object(forKey: key) as? Double else { return nil }
        return d.isFinite ? d : nil
    }

    static func fontSize(in defaults: UserDefaults = .standard) -> Double {
        number(fontSizeKey, in: defaults).map { clamp($0, to: fontSizeRange) } ?? defaultFontSize
    }

    static func previewFontSize(in defaults: UserDefaults = .standard) -> Double {
        number(previewFontSizeKey, in: defaults).map { clamp($0, to: previewFontSizeRange) } ?? defaultPreviewFontSize
    }

    static func wrapLines(in defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: wrapKey) as? Bool ?? defaultWrap
    }

    static func setFontSize(_ value: Double, in defaults: UserDefaults = .standard) {
        guard value.isFinite else { return }
        defaults.set(clamp(value, to: fontSizeRange), forKey: fontSizeKey)
    }

    static func setPreviewFontSize(_ value: Double, in defaults: UserDefaults = .standard) {
        guard value.isFinite else { return }
        defaults.set(clamp(value, to: previewFontSizeRange), forKey: previewFontSizeKey)
    }

    static func setWrapLines(_ on: Bool, in defaults: UserDefaults = .standard) {
        defaults.set(on, forKey: wrapKey)
    }

    /// Back to the defaults: removes the three keys (nothing else is touched).
    static func reset(in defaults: UserDefaults = .standard) {
        for key in [fontSizeKey, wrapKey, previewFontSizeKey] { defaults.removeObject(forKey: key) }
    }
}
