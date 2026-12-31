// ZOOM-1 (FR-DOC-002): View > Zoom In, Zoom Out and Actual Size for the editor text, 50% to 300%. The pure part: the steps,
// the limits and the saved value. The saved value is an app preference (UserDefaults), never a file in the workspace.
import Foundation

enum EditorZoom {
    static let minimum = 0.5
    static let maximum = 3.0
    static let actualSize = 1.0
    static let key = "IYAL.editorZoom"
    /// The stops, as TextEdit and Safari do: small steps near 100%, bigger steps far from it.
    static let steps: [Double] = [0.5, 0.67, 0.75, 0.8, 0.9, 1.0, 1.1, 1.25, 1.5, 1.75, 2.0, 2.5, 3.0]

    /// A value in range; NaN or out of range gives the nearest limit (NaN gives 100%).
    static func clamped(_ value: Double) -> Double {
        guard value.isFinite else { return actualSize }
        return min(max(value, minimum), maximum)
    }

    /// The next stop above `value` (the maximum when there is none).
    static func zoomedIn(from value: Double) -> Double {
        let v = clamped(value)
        return steps.first { $0 > v + 0.0001 } ?? maximum
    }

    /// The next stop below `value` (the minimum when there is none).
    static func zoomedOut(from value: Double) -> Double {
        let v = clamped(value)
        return steps.last { $0 < v - 0.0001 } ?? minimum
    }

    /// Whole percent for the status bar: 0.67 shows as 67.
    static func percent(_ value: Double) -> Int { Int((clamped(value) * 100).rounded()) }

    /// The saved zoom. Nothing saved, or a value out of range or not a number, means 100%.
    static func saved(in defaults: UserDefaults = .standard) -> Double {
        guard let v = defaults.object(forKey: key) as? Double, v.isFinite, v >= minimum, v <= maximum else { return actualSize }
        return v
    }

    static func save(_ value: Double, in defaults: UserDefaults = .standard) {
        defaults.set(clamped(value), forKey: key)
    }
}
