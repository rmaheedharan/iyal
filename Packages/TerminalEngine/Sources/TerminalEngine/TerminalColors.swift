// CORE-T2 colours (UXC-TERM-01 V02, V03): plain light and dark terminal colours that follow system appearance.
// The normal 8 ANSI colours and "bright black" all reach a contrast of at least 4.5:1 on the background
// (checked by TerminalColorTests). Colours 7 (light) and 0 (dark) are therefore greys, not white and black.
import Foundation

extension TerminalColorScheme {
    public static let light = TerminalColorScheme(
        foreground: TerminalRGB(hex: 0x1D1D1F), background: TerminalRGB(hex: 0xFFFFFF),
        ansi: [0x1D1D1F, 0xC41A16, 0x1D7A1D, 0x7A5C00, 0x1F4FBF, 0xA0259E, 0x0C6E78, 0x5E5E63,
               0x6B6B70, 0xD12F1B, 0x248A24, 0x8A6A00, 0x3366D6, 0xB436B0, 0x16808C, 0x3A3A3C].map(TerminalRGB.init(hex:)))

    public static let dark = TerminalColorScheme(
        foreground: TerminalRGB(hex: 0xE5E5E7), background: TerminalRGB(hex: 0x1E1E1E),
        ansi: [0xA1A1A6, 0xFF6B68, 0x5FD068, 0xE5C07B, 0x6CA8FF, 0xD88CF0, 0x56D4DD, 0xE5E5E7,
               0x8E8E93, 0xFF8A87, 0x7EE28A, 0xF0D398, 0x93C0FF, 0xE6AEF5, 0x86E3EA, 0xFFFFFF].map(TerminalRGB.init(hex:)))
}

extension TerminalRGB {
    /// WCAG relative luminance.
    public var luminance: Double {
        func channel(_ v: UInt8) -> Double {
            let c = Double(v) / 255
            return c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * channel(r) + 0.7152 * channel(g) + 0.0722 * channel(b)
    }

    /// WCAG contrast ratio with another colour (1 to 21).
    public func contrast(with other: TerminalRGB) -> Double {
        let a = luminance, b = other.luminance
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }
}
