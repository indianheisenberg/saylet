import AppKit
import SwiftUI

/// The look described in FEATURES.md.
enum Theme {
    static let window = dynamic(0xF5F4F1, 0x1D1C1A)
    static let panel = dynamic(0xFCFCFB, 0x262523)
    static let card = dynamic(0xF5F4F1, 0x2F2D2A)
    static let raised = dynamic(0xFFFFFF, 0x2F2D2A)
    static let line = dynamic(0xEEEBE4, 0x3B3935)
    static let selected = dynamic(0xEEEBE4, 0x37352F)
    static let text = dynamic(0x1A1A1A, 0xF3F1EC)
    static let faint = dynamic(0x696966, 0xADAAA3)
    static let amber = Color(rgb: 0xF3AD5A)
    static let ink = Color(rgb: 0x1A1A1A)
    static let accent = dynamic(0x6A36A0, 0xD9BDF5)
    static let accentFill = dynamic(0xF1E2FD, 0x43305A)

    private static func dynamic(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? NSColor(Color(rgb: dark)) : NSColor(Color(rgb: light)) })
    }

    static func font(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font { .custom("Figtree", size: size).weight(weight) }
    static func serif(_ size: CGFloat) -> Font { .custom("EB Garamond", size: size) }
}

private extension Color {
    init(rgb: UInt32) {
        self.init(.sRGB, red: Double(rgb >> 16 & 255) / 255, green: Double(rgb >> 8 & 255) / 255, blue: Double(rgb & 255) / 255)
    }
}

struct AmberButton: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.font(14, .medium)).foregroundStyle(Theme.ink)
            .padding(.horizontal, 16).frame(minHeight: 32)
            .background(RoundedRectangle(cornerRadius: 7).fill(Theme.amber))
            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Theme.ink))
            .opacity(!enabled ? 0.45 : configuration.isPressed ? 0.8 : 1)
            .contentShape(Rectangle())
    }
}

struct QuietButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.font(13, .medium)).foregroundStyle(Theme.text)
            .padding(.horizontal, 12).frame(minHeight: 28)
            .background(RoundedRectangle(cornerRadius: 7).fill(Theme.selected))
            .opacity(configuration.isPressed ? 0.7 : 1)
            .contentShape(Rectangle())
    }
}

extension View {
    func card(_ fill: Color = Theme.card) -> some View {
        background(RoundedRectangle(cornerRadius: 14).fill(fill))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.line))
    }
}

/// White bars and an amber cursor.
struct Mark: View {
    var height: CGFloat = 20
    var bars = Theme.text
    var body: some View {
        HStack(spacing: height * 0.13) {
            ForEach([0.3, 0.7, 1, 0.52], id: \.self) { Capsule().fill(bars).frame(width: height * 0.13, height: height * $0) }
            Capsule().fill(Theme.amber).frame(width: height * 0.09, height: height)
        }
        .accessibilityHidden(true)
    }
}
