import UIKit

/// The typing keys.
final class KeysView: UIView {
    enum Shift { case off, once, locked }

    var press: ((Key) -> Void)?
    var globe: ((UIView, UIEvent) -> Void)?
    var showsGlobe = true { didSet { if showsGlobe != oldValue { build() } } }
    var returnTitle = "return" { didSet { if returnTitle != oldValue { label() } } }
    var page = Key.Page.letters { didSet { if page != oldValue { build() } } }
    var shift = Shift.off { didSet { if shift != oldValue { label() } } }

    private var rows: [[KeyView]] = []
    private var repeating: Timer?
    private var shiftTapped = Date.distantPast

    override init(frame: CGRect) {
        super.init(frame: frame)
        isMultipleTouchEnabled = true
        build()
    }

    required init?(coder: NSCoder) { fatalError() }

    private static let letters = ["qwertyuiop", "asdfghjkl", "zxcvbnm"]
    private static let numbers = ["1234567890", "-/:;()₹&@\"", ".,?!'"]
    private static let symbols = ["[]{}#%^*+=", "_\\|~<>€$£•", ".,?!'"]

    private func build() {
        rows.flatMap { $0 }.forEach { $0.removeFromSuperview() }
        repeating?.invalidate()
        let text = page == .letters ? Self.letters : page == .numbers ? Self.numbers : Self.symbols
        var keys = text.map { row in row.map { Key.text(String($0)) } }
        let side: Key = page == .letters ? .shift : .page(page == .numbers ? .symbols : .numbers)
        keys[2] = [side] + keys[2] + [.delete]
        keys.append([.page(page == .letters ? .numbers : .letters)] + (showsGlobe ? [.globe] : []) + [.space, .enter])
        rows = keys.map { $0.map(make) }
        label()
        setNeedsLayout()
    }

    private func make(_ key: Key) -> KeyView {
        let v = KeyView(key)
        switch key {
        case .globe: v.addTarget(self, action: #selector(globeTouched), for: .allTouchEvents)
        case .delete:
            v.addTarget(self, action: #selector(deleteDown), for: .touchDown)
            v.addTarget(self, action: #selector(deleteUp), for: [.touchUpInside, .touchUpOutside, .touchCancel])
        default: v.addTarget(self, action: #selector(down), for: .touchDown)
        }
        addSubview(v)
        return v
    }

    private func label() {
        for v in rows.flatMap({ $0 }) {
            switch v.key {
            case .text(let t):
                v.label.text = shift == .off || page != .letters ? t : t.uppercased()
                v.label.font = .systemFont(ofSize: 23)
                v.accessibilityLabel = v.label.text
            case .shift:
                v.image.image = UIImage(systemName: shift == .locked ? "capslock.fill" : shift == .once ? "shift.fill" : "shift")
                v.accessibilityLabel = "shift"
            case .delete: v.image.image = UIImage(systemName: "delete.left"); v.accessibilityLabel = "delete"
            case .globe: v.image.image = UIImage(systemName: "globe"); v.accessibilityLabel = "next keyboard"
            case .space: small(v, "space")
            case .enter: small(v, returnTitle)
            case .page(let p): small(v, p == .letters ? "ABC" : p == .numbers ? "123" : "#+=")
            }
        }
    }

    private func small(_ v: KeyView, _ s: String) {
        v.label.text = s
        v.label.font = .systemFont(ofSize: 16)
        v.accessibilityLabel = s
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let (w, h) = (bounds.width, bounds.height / 4)
        guard w > 0 else { return }
        let one = w / 10
        for (i, row) in rows.enumerated() {
            var widths = row.map { key -> CGFloat in
                switch key.key {
                case .text: return i == 2 && page != .letters ? one * 1.4 : one
                case .globe: return one * 1.25
                case .page where i == 3: return one * 1.25
                case .enter: return one * 2.5
                default: return 0
                }
            }
            // what is left over goes to the keys that can stretch, or to both ends
            let left = w - widths.reduce(0, +), open = widths.filter { $0 == 0 }.count
            var x: CGFloat = 0
            if open > 0 { widths = widths.map { $0 == 0 ? left / CGFloat(open) : $0 } } else { x = left / 2 }
            for (n, key) in row.enumerated() {
                key.frame = CGRect(x: x, y: CGFloat(i) * h, width: widths[n], height: h)
                x += widths[n]
            }
        }
    }

    // MARK: Touches

    @objc private func down(_ v: KeyView) {
        switch v.key {
        case .shift:
            if shift == .once, Date().timeIntervalSince(shiftTapped) < 0.35 { shift = .locked } else { shift = shift == .off ? .once : .off }
            shiftTapped = Date()
        case .page(let p): page = p
        case .text(let t):
            press?(.text(shift == .off || page != .letters ? t : t.uppercased()))
        default: press?(v.key)
        }
    }

    @objc private func deleteDown() {
        press?(.delete)
        repeating = Timer.scheduledTimer(withTimeInterval: 0.45, repeats: false) { [weak self] _ in
            self?.repeating = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { [weak self] _ in self?.press?(.delete) }
        }
    }

    @objc private func deleteUp() { repeating?.invalidate() }

    @objc private func globeTouched(_ v: KeyView, _ e: UIEvent) { globe?(v, e) }

    override func willMove(toWindow w: UIWindow?) {
        super.willMove(toWindow: w)
        if w == nil { repeating?.invalidate() }
    }
}
