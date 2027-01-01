import SwiftUI

extension UIFont {
    /// Figtree, growing with the person's text size.
    static func saylet(_ size: CGFloat, _ weight: UIFont.Weight = .regular) -> UIFont {
        let d = UIFontDescriptor(fontAttributes: [.family: "Figtree", .traits: [UIFontDescriptor.TraitKey.weight: weight.rawValue]])
        return UIFontMetrics.default.scaledFont(for: UIFont(descriptor: d, size: size))
    }
}

extension Font {
    static func text(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font { .custom("Figtree", size: size).weight(weight) }
    /// For large numbers and headlines.
    static func serif(_ size: CGFloat) -> Font { .custom("EB Garamond", size: size) }
    static func serifItalic(_ size: CGFloat) -> Font { .custom("EBGaramond-Italic", size: size) }
}

/// A panel with a thin border.
struct Card: ViewModifier {
    var color = Color.card
    func body(content: Content) -> some View {
        content
            .background(color, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.line))
    }
}

extension View {
    func card(_ color: Color = .card) -> some View { modifier(Card(color: color)) }

    /// A list in Saylet's colors.
    func paperList() -> some View { scrollContentBackground(.hidden).background(Color.paper) }
}

/// The one amber button.
struct MainButton: ButtonStyle {
    var wide = true
    func makeBody(configuration c: Configuration) -> some View {
        c.label.font(.text(16, .semibold)).foregroundStyle(Color.onAmber)
            .padding(.horizontal, 20).padding(.vertical, 13)
            .frame(maxWidth: wide ? .infinity : nil)
            .background(Color.amber.opacity(c.isPressed ? 0.75 : 1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.onAmber, lineWidth: 1))
    }
}

struct VoiceBars: View {
    let levels: [Float]
    var body: some View {
        HStack(spacing: 3) {
            ForEach(levels.indices, id: \.self) { i in
                Capsule().frame(width: 3, height: max(4, CGFloat(levels[i]) * 36))
            }
        }
        .frame(height: 36).accessibilityHidden(true)
    }
}
