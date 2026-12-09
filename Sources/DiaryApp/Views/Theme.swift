import AppKit
import SwiftUI

/// Warm paper palette: cream surfaces, soft ink, one clay accent. Every color adapts to dark mode.
enum Theme {
    static let background = Color(light: 0xFAF9F5, dark: 0x262624)
    static let sidebar = Color(light: 0xF3F1EA, dark: 0x1F1E1D)
    static let surface = Color(light: 0xFFFFFF, dark: 0x30302E)
    static let selection = Color(light: 0xE9E6DC, dark: 0x3A3936)
    static let border = Color(light: 0xE5E2D8, dark: 0x403F3B)
    static let ink = Color(light: 0x1F1E1D, dark: 0xEEEBE3)
    static let muted = Color(light: 0x76746C, dark: 0xA6A39A)
    static let accent = Color(light: 0xC96442, dark: 0xD97757)

    static let cornerRadius: CGFloat = 12
    static let readingWidth: CGFloat = 720

    /// Serif for titles and writing, like a printed page.
    static func serif(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .serif)
    }
}

extension Color {
    init(light: UInt32, dark: UInt32) {
        self.init(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            return NSColor(hex: isDark ? dark : light)
        })
    }
}

extension NSColor {
    convenience init(hex: UInt32) {
        self.init(
            srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }
}

/// Rounded card with a hairline border, used for panels that sit on the page.
struct CardBackground: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                    .strokeBorder(Theme.border, lineWidth: 1)
            )
    }
}

extension View {
    func card() -> some View { modifier(CardBackground()) }

    /// Fills the area with the page color.
    func pageBackground() -> some View {
        frame(maxWidth: .infinity, maxHeight: .infinity).background(Theme.background)
    }
}
