import SwiftUI
import UIKit

/// Saylet's colors (see FEATURES.md), with a dark set.
enum Style {
    static let paper = both(0xF5F4F1, 0x191816)
    static let card = both(0xFFFFFF, 0x24221F)
    static let line = both(0xEEEBE4, 0x3A3732)
    static let ink = both(0x1A1A1A, 0xF3F0EA)
    static let quiet = both(0x696966, 0xA8A298)
    static let amber = both(0xF3AD5A, 0xF3AD5A)
    static let onAmber = both(0x1A1A1A, 0x1A1A1A)
    static let violet = both(0x6A36A0, 0xD5B4F5)
    static let lilac = both(0xF1E2FD, 0x3A2A4C)
    static let red = both(0xC4372B, 0xFF7B6E)

    private static func both(_ light: UInt32, _ dark: UInt32) -> UIColor {
        UIColor { $0.userInterfaceStyle == .dark ? hex(dark) : hex(light) }
    }

    private static func hex(_ v: UInt32) -> UIColor {
        UIColor(red: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1)
    }
}

extension Color {
    static let paper = Color(uiColor: Style.paper)
    static let card = Color(uiColor: Style.card)
    static let line = Color(uiColor: Style.line)
    static let ink = Color(uiColor: Style.ink)
    static let quiet = Color(uiColor: Style.quiet)
    static let amber = Color(uiColor: Style.amber)
    static let onAmber = Color(uiColor: Style.onAmber)
    static let violet = Color(uiColor: Style.violet)
    static let lilac = Color(uiColor: Style.lilac)
    static let problem = Color(uiColor: Style.red)
}
