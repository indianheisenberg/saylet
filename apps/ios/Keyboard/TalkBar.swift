import UIKit

/// The row above the keys: language, the button to talk, and undo.
final class TalkBar: UIView {
    let language = UIButton(type: .system)
    let side = UIButton(type: .system)
    let talk = TalkButton()

    override init(frame: CGRect) {
        super.init(frame: frame)
        for b in [language, side] {
            b.tintColor = Style.ink
            b.titleLabel?.font = .systemFont(ofSize: 14, weight: .medium)
            addSubview(b)
        }
        addSubview(talk)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        let edge: CGFloat = 54, h = bounds.height
        language.frame = CGRect(x: 3, y: 4, width: edge, height: h - 8)
        side.frame = CGRect(x: bounds.width - edge - 3, y: 4, width: edge, height: h - 8)
        talk.frame = CGRect(x: edge + 8, y: 5, width: bounds.width - 2 * edge - 16, height: h - 10)
    }
}

/// Hold to talk, or tap to keep listening until the next tap.
final class TalkButton: UIControl {
    private let label = UILabel()
    private let icon = UIImageView()
    private let bars = Bars()

    override init(frame: CGRect) {
        super.init(frame: frame)
        layer.cornerRadius = 12
        layer.cornerCurve = .continuous
        layer.borderWidth = 1.5
        label.font = .systemFont(ofSize: 16, weight: .semibold)
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.6
        label.textAlignment = .center
        icon.contentMode = .center
        icon.preferredSymbolConfiguration = .init(pointSize: 16, weight: .semibold)
        for v in [label, icon, bars] as [UIView] { v.isUserInteractionEnabled = false; addSubview(v) }
        isAccessibilityElement = true
        accessibilityIdentifier = "talk"
        accessibilityTraits = .button
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (v: TalkButton, _: UITraitCollection) in v.layer.borderColor = Style.ink.resolvedColor(with: v.traitCollection).cgColor }
    }

    required init?(coder: NSCoder) { fatalError() }

    /// An amber button with words, or the voice as moving bars.
    func show(_ text: String, symbol: String?, voice: Bool = false, plain: Bool = false) {
        label.text = text
        icon.image = symbol.flatMap { UIImage(systemName: $0) }
        bars.isHidden = !voice
        if !voice { bars.reset() }
        backgroundColor = voice ? Style.lilac : plain ? .clear : Style.amber
        let ink = voice ? Style.violet : plain ? Style.ink : Style.onAmber
        label.textColor = ink
        icon.tintColor = ink
        bars.color = ink
        layer.borderColor = (plain || voice ? UIColor.clear : Style.ink.resolvedColor(with: traitCollection)).cgColor
        accessibilityLabel = text
        setNeedsLayout()
    }

    func push(_ level: Float) { bars.push(level) }

    override func layoutSubviews() {
        super.layoutSubviews()
        let space = bounds.width - 24
        let barsWidth: CGFloat = bars.isHidden ? 0 : 84
        let iconWidth: CGFloat = icon.image == nil ? 0 : 26
        let text = min(label.intrinsicContentSize.width, space - barsWidth - iconWidth)
        var x = (bounds.width - text - barsWidth - iconWidth) / 2
        icon.frame = CGRect(x: x, y: 0, width: iconWidth, height: bounds.height)
        x += iconWidth
        bars.frame = CGRect(x: x, y: 8, width: max(0, barsWidth - 10), height: bounds.height - 16)
        x += barsWidth
        label.frame = CGRect(x: x, y: 0, width: text, height: bounds.height)
    }
}

private final class Bars: UIView {
    var color = UIColor.black { didSet { setNeedsDisplay() } }
    private var levels = [Float](repeating: 0, count: 15)

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        contentMode = .redraw
    }

    required init?(coder: NSCoder) { fatalError() }

    func reset() { levels = levels.map { _ in 0 } }

    func push(_ l: Float) {
        levels.removeFirst()
        levels.append(l)
        setNeedsDisplay()
    }

    override func draw(_ r: CGRect) {
        color.setFill()
        let step = bounds.width / CGFloat(levels.count)
        for (i, l) in levels.enumerated() {
            let h = max(3, CGFloat(l) * bounds.height)
            UIBezierPath(roundedRect: CGRect(x: CGFloat(i) * step, y: (bounds.height - h) / 2, width: 3, height: h), cornerRadius: 1.5).fill()
        }
    }
}
