import UIKit

enum Key: Equatable {
    case text(String)
    case shift, delete, space, enter, globe
    case page(Page)

    enum Page: Equatable { case letters, numbers, symbols }
}

/// One key. The whole cell takes the touch, gaps included, so a finger between two keys still types.
final class KeyView: UIControl {
    let key: Key
    let face = UIView()
    let label = UILabel()
    let image = UIImageView()

    init(_ key: Key) {
        self.key = key
        super.init(frame: .zero)
        face.isUserInteractionEnabled = false
        face.layer.cornerRadius = 7
        face.layer.cornerCurve = .continuous
        face.layer.shadowColor = UIColor.black.cgColor
        face.layer.shadowOpacity = 0.12
        face.layer.shadowRadius = 0
        face.layer.shadowOffset = CGSize(width: 0, height: 1)
        addSubview(face)
        label.textAlignment = .center
        label.textColor = Style.ink
        label.adjustsFontSizeToFitWidth = true
        image.contentMode = .center
        image.tintColor = Style.ink
        image.preferredSymbolConfiguration = .init(pointSize: 17, weight: .regular)
        face.addSubview(label)
        face.addSubview(image)
        isAccessibilityElement = true
        accessibilityTraits = .keyboardKey
        paint()
    }

    required init?(coder: NSCoder) { fatalError() }

    private var isLetter: Bool {
        switch key {
        case .text, .space: return true
        default: return false
        }
    }

    override var isHighlighted: Bool { didSet { paint() } }

    private func paint() {
        let (up, down) = isLetter ? (Style.card, Style.line) : (Style.line, Style.card)
        face.backgroundColor = isHighlighted ? down : up
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        face.frame = bounds.insetBy(dx: 3, dy: 5)
        label.frame = face.bounds.insetBy(dx: 2, dy: 0)
        image.frame = face.bounds
    }
}
