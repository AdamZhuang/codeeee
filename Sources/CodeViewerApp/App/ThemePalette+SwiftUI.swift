import AppKit
import CodeViewerCore
import SwiftUI

public extension NSColor {
    convenience init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let r, g, b, a: UInt64
        switch cleaned.count {
        case 6:
            (r, g, b, a) = (int >> 16 & 0xFF, int >> 8 & 0xFF, int & 0xFF, 255)
        case 8:
            (r, g, b, a) = (int >> 24 & 0xFF, int >> 16 & 0xFF, int >> 8 & 0xFF, int & 0xFF)
        default:
            (r, g, b, a) = (128, 128, 128, 255)
        }
        self.init(
            srgbRed: CGFloat(r) / 255.0,
            green: CGFloat(g) / 255.0,
            blue: CGFloat(b) / 255.0,
            alpha: CGFloat(a) / 255.0
        )
    }
}

public extension Color {
    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let r, g, b, a: UInt64
        switch cleaned.count {
        case 6:
            (r, g, b, a) = (int >> 16 & 0xFF, int >> 8 & 0xFF, int & 0xFF, 255)
        case 8:
            (r, g, b, a) = (int >> 24 & 0xFF, int >> 16 & 0xFF, int >> 8 & 0xFF, int & 0xFF)
        default:
            (r, g, b, a) = (128, 128, 128, 255)
        }
        self.init(
            .sRGB,
            red: Double(r) / 255.0,
            green: Double(g) / 255.0,
            blue: Double(b) / 255.0,
            opacity: Double(a) / 255.0
        )
    }
}

public extension ThemePalette {
    var windowBackground: Color { Color(hex: windowBackgroundHex) }
    var sidebarBackground: Color { Color(hex: sidebarBackgroundHex) }
    var chromeBackground: Color { Color(hex: chromeBackgroundHex) }
    var editorBackground: Color { Color(hex: editorBackgroundHex) }
    var elevatedBackground: Color { Color(hex: elevatedBackgroundHex) }
    var border: Color { Color(hex: borderHex) }
    var primaryText: Color { Color(hex: primaryTextHex) }
    var secondaryText: Color { Color(hex: secondaryTextHex) }
    var accent: Color { Color(hex: accentHex) }
    var selectionFill: Color { Color(hex: selectionFillHex) }
    var hoverFill: Color { Color(hex: hoverFillHex) }
    var keywordColor: Color { Color(hex: keywordHex) }
    var functionColor: Color { Color(hex: functionHex) }
    var stringColor: Color { Color(hex: stringHex) }
    var chromeNSColor: NSColor { NSColor(hex: chromeBackgroundHex) }
    var windowNSColor: NSColor { NSColor(hex: windowBackgroundHex) }
}
