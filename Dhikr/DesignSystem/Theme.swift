import AppKit
import SwiftUI

/// Design system tokens for ذِكْر (Dhikr for Mac).
/// Calm forest-green, soft gold, and ivory visual language with native macOS light/dark adaptation.
enum DS {
    // MARK: - Brand Palette

    /// Primary deep forest green (`#193E35`).
    static let forest = Color(nsColor: NSColor(dhikrHex: 0x193E35))

    /// Decorative soft gold (`#D5CA9F`). Never use as tiny body text on ivory.
    static let gold = Color(nsColor: NSColor(dhikrHex: 0xD5CA9F))

    /// Warm ivory light surface (`#F5F3EB`).
    static let ivory = Color(nsColor: NSColor(dhikrHex: 0xF5F3EB))

    /// Deep charcoal dark surface (`#1B1C1E`).
    static let dark = Color(nsColor: NSColor(dhikrHex: 0x1B1C1E))

    /// Elevated dark card surface (`#191F1D`).
    static let darkCard = Color(nsColor: NSColor(dhikrHex: 0x191F1D))

    /// Subtle dark border (`#3C4541`).
    static let darkBorder = Color(nsColor: NSColor(dhikrHex: 0x3C4541))

    /// Soft sage accent for dark mode (`#A8CBB2`).
    static let sage = Color(nsColor: NSColor(dhikrHex: 0xA8CBB2))

    /// Balanced forest-sage accent for light mode (`#50866C`).
    static let lightAccent = Color(nsColor: NSColor(dhikrHex: 0x50866C))

    // MARK: - Semantic Adaptive Tokens

    /// Primary window / popover background.
    static let background = adaptive(
        light: NSColor(dhikrHex: 0xF5F3EB),
        dark: NSColor(dhikrHex: 0x1B1C1E)
    )

    /// Card container background.
    static let card = adaptive(
        light: NSColor(dhikrHex: 0xFFFFFF),
        dark: NSColor(dhikrHex: 0x191F1D)
    )

    /// Subtle recessed surface for stat tiles, segmented tracks, and steppers.
    static let subtleSurface = adaptive(
        light: NSColor(dhikrHex: 0xEEF1EB),
        dark: NSColor(dhikrHex: 0x222A27)
    )

    /// Highlighted card surface (e.g., next reminder highlight inside popover).
    static let tintedCard = adaptive(
        light: NSColor(dhikrHex: 0xEAF0EC),
        dark: NSColor(dhikrHex: 0x202D28)
    )

    /// Standard subtle card border.
    static let cardBorder = adaptive(
        light: NSColor(dhikrHex: 0xD4DCD6),
        dark: NSColor(dhikrHex: 0x3C4541)
    )

    /// Stronger border for Increase Contrast accessibility mode.
    static let cardBorderHighContrast = adaptive(
        light: NSColor(dhikrHex: 0x6F8278),
        dark: NSColor(dhikrHex: 0x7A8E85)
    )

    /// Primary semantic accent (strokes, active indicators, progress bars).
    static let accent = adaptive(
        light: NSColor(dhikrHex: 0x50866C),
        dark: NSColor(dhikrHex: 0xA8CBB2)
    )

    /// High-contrast semantic accent for text & inline action labels (meets WCAG AA 4.5:1 on ivory/white and dark surfaces).
    static let accentText = adaptive(
        light: NSColor(dhikrHex: 0x193E35),
        dark: NSColor(dhikrHex: 0xA8CBB2)
    )

    /// Primary action button fill (forest in light, sage-ivory in dark).
    static let accentFill = adaptive(
        light: NSColor(dhikrHex: 0x193E35),
        dark: NSColor(dhikrHex: 0xDFEAE2)
    )

    /// Foreground color placed on top of `accentFill`.
    static let onAccent = adaptive(
        light: NSColor(dhikrHex: 0xF5F3EB),
        dark: NSColor(dhikrHex: 0x193E35)
    )

    /// Selected segment fill for pill pickers.
    static let pillSelectedFill = adaptive(
        light: NSColor(dhikrHex: 0xD6E6DC),
        dark: NSColor(dhikrHex: 0x4E6D5F)
    )

    /// Selected segment text color for pill pickers.
    static let pillSelectedText = adaptive(
        light: NSColor(dhikrHex: 0x193E35),
        dark: NSColor(dhikrHex: 0xF5F3EB)
    )

    /// Primary text using native semantic system color.
    static let primaryText: Color = .primary

    /// Secondary text using native semantic system color.
    static let secondaryText: Color = .secondary

    /// Track color behind progress rings and linear progress bars.
    static let ringTrack = adaptive(
        light: NSColor(dhikrHex: 0x193E35, alpha: 0.12),
        dark: NSColor(dhikrHex: 0xA8CBB2, alpha: 0.16)
    )

    /// Standard bar color in history charts.
    static let chartBar = adaptive(
        light: NSColor(dhikrHex: 0x50866C),
        dark: NSColor(dhikrHex: 0x659E82)
    )

    /// Today highlight bar color in history charts (soft gold).
    static let chartToday = gold

    /// Thin subtle hairline divider.
    static let divider = adaptive(
        light: NSColor(dhikrHex: 0x193E35, alpha: 0.10),
        dark: NSColor(dhikrHex: 0xA8CBB2, alpha: 0.14)
    )

    /// Semantic system warning tint (icons, indicators, borders).
    static let warning = Color(nsColor: .systemOrange)

    /// High-contrast semantic warning color for text (meets WCAG AA 4.5:1 on ivory/white and dark surfaces).
    static let warningText = adaptive(
        light: NSColor(dhikrHex: 0x9A4A00),
        dark: NSColor(dhikrHex: 0xFFB340)
    )

    /// Semantic system destructive tint.
    static let destructive = Color(nsColor: .systemRed)

    // MARK: - Contrast-Aware Helpers

    static func border(for contrast: ColorSchemeContrast) -> Color {
        contrast == .increased ? cardBorderHighContrast : cardBorder
    }

    static func borderWidth(for contrast: ColorSchemeContrast) -> CGFloat {
        contrast == .increased ? 1.5 : 1.0
    }

    static func dividerColor(for contrast: ColorSchemeContrast) -> Color {
        contrast == .increased ? cardBorder : divider
    }

    // MARK: - Spacing Grid (4 / 8 / 12 / 16 / 24)

    enum Spacing {
        static let xs: CGFloat = 4
        static let sm: CGFloat = 8
        static let md: CGFloat = 12
        static let lg: CGFloat = 16
        static let xl: CGFloat = 24
    }

    // MARK: - Corner Radii (12 / 16 / 20)

    enum Radius {
        static let sm: CGFloat = 12
        static let md: CGFloat = 16
        static let lg: CGFloat = 20
    }

    // MARK: - Typography

    /// Standard tracking for uppercase section/tile captions.
    static let captionTracking: CGFloat = 0.8

    enum Font {
        static let title: SwiftUI.Font = .system(size: 24, weight: .bold)
        static let body: SwiftUI.Font = .system(size: 14, weight: .regular)
        static let bodyMedium: SwiftUI.Font = .system(size: 14, weight: .medium)
        static let meta: SwiftUI.Font = .system(size: 11.5, weight: .regular)
        static let caption: SwiftUI.Font = .system(size: 10.5, weight: .semibold)
        static let reminder: SwiftUI.Font = .system(size: 26, weight: .medium)

        static func counter(_ size: CGFloat = 28, weight: SwiftUI.Font.Weight = .bold) -> SwiftUI.Font {
            SwiftUI.Font.system(size: size, weight: weight).monospacedDigit()
        }
    }

    // Direct font helper convenience aliases on `DS`
    static func titleFont() -> SwiftUI.Font { Font.title }
    static func bodyFont() -> SwiftUI.Font { Font.body }
    static func metaFont() -> SwiftUI.Font { Font.meta }
    static func captionFont() -> SwiftUI.Font { Font.caption }
    static func reminderFont() -> SwiftUI.Font { Font.reminder }
    static func counterFont(_ size: CGFloat = 28, weight: SwiftUI.Font.Weight = .bold) -> SwiftUI.Font {
        Font.counter(size, weight: weight)
    }

    // MARK: - Dynamic Color Factory

    static func adaptive(light: NSColor, dark: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let match = appearance.bestMatch(from: [.aqua, .darkAqua])
            return match == .darkAqua ? dark : light
        })
    }
}

private extension NSColor {
    convenience init(dhikrHex hex: UInt32, alpha: CGFloat = 1.0) {
        let r = CGFloat((hex >> 16) & 0xFF) / 255.0
        let g = CGFloat((hex >> 8) & 0xFF) / 255.0
        let b = CGFloat(hex & 0xFF) / 255.0
        self.init(srgbRed: r, green: g, blue: b, alpha: alpha)
    }
}
