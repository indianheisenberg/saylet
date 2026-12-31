import UIKit

final class KeyboardViewController: UIInputViewController {
    private static let height: CGFloat = 270
    private var variant = 0
    private let board = UIView()
    private let bar = TalkBar()
    private let keys = KeysView()
    private var dictation: KeyboardDictation!
    private var pressed: Date?
    private var height: NSLayoutConstraint?
    /// The last dictated text as typed, to take it back.
    private var last: String?
    private let tick = UIImpactFeedbackGenerator(style: .light)

    override func viewDidLoad() {
        super.viewDidLoad()
        board.backgroundColor = Style.paper
        view.addSubview(board)
        variant = Bridge().map { Preferences(group: $0.group).store.integer(forKey: "testLayout") } ?? 0
        NSLog("SAYLET variant \(variant)")
        if variant == 1 || variant == 2 || variant == 4 || variant == 6 {
            let c = view.heightAnchor.constraint(equalToConstant: Self.height)
            c.priority = variant == 2 ? .defaultHigh : UILayoutPriority(999)
            c.isActive = true
            height = c
        }
        if variant == 1 || variant == 3 || variant == 5 {
            board.translatesAutoresizingMaskIntoConstraints = false
            let h = board.heightAnchor.constraint(equalToConstant: Self.height)
            h.priority = UILayoutPriority(999)
            NSLayoutConstraint.activate([board.leadingAnchor.constraint(equalTo: view.leadingAnchor), board.trailingAnchor.constraint(equalTo: view.trailingAnchor),
                board.topAnchor.constraint(equalTo: view.topAnchor), board.bottomAnchor.constraint(equalTo: view.bottomAnchor)] + (variant == 1 ? [] : [h]))
            height = h
        }
        if variant == 4 || variant == 5 { inputView?.allowsSelfSizing = true }
        for t in [0.5, 2.0, 5.0] { DispatchQueue.main.asyncAfter(deadline: .now() + t) { [weak self] in
            guard let self else { return }
            NSLog("SAYLET variant \(self.variant) after \(t): \(self.view.bounds.size) in \(self.view.superview?.bounds.size ?? .zero) window \(self.view.window?.bounds.size ?? .zero) type \(Swift.type(of: self.view!)) tr \(self.view.translatesAutoresizingMaskIntoConstraints) :: \(self.view.constraintsAffectingLayout(for: .vertical))")
        } }
        board.addSubview(bar)
        board.addSubview(keys)
        dictation = KeyboardDictation(host: view)
        dictation.changed = { [weak self] in self?.refresh() }
        dictation.level = { [weak self] in self?.bar.talk.push($0) }
        dictation.insert = { [weak self] in self?.type($0) }
        dictation.undo = { [weak self] in self?.undo() }
        dictation.openApp = { [weak self] in self?.openApp() }

        keys.press = { [weak self] in self?.press($0) }
        keys.globe = { [weak self] in self?.handleInputModeList(from: $0, with: $1) }
        bar.talk.addTarget(self, action: #selector(talkDown), for: .touchDown)
        bar.talk.addTarget(self, action: #selector(talkUp), for: [.touchUpInside, .touchUpOutside, .touchCancel])
        bar.side.addTarget(self, action: #selector(sideTapped), for: .touchUpInside)
        bar.language.showsMenuAsPrimaryAction = true
        refresh()
    }

    /// iOS ignores a height that is set before the keyboard is about to appear, and lets any other height win over one
    /// that isn't required: the keyboard would grow each time it is shown.
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        guard height == nil else { return }
        height = view.heightAnchor.constraint(equalToConstant: Self.height)
        height?.isActive = true
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        // should iOS give more room than asked for, the keys stay at the bottom, where thumbs are
        let w = view.bounds.width, h = min(view.bounds.height, Self.height)
        if variant != 1, variant != 3, variant != 5 { board.frame = CGRect(x: 0, y: view.bounds.height - h, width: w, height: h) }
        bar.frame = CGRect(x: 0, y: 2, width: w, height: 50)
        keys.frame = CGRect(x: 3, y: 52, width: w - 6, height: h - 52)
        keys.showsGlobe = needsInputModeSwitchKey
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        NSLog("SAYLET keyboard size \(view.bounds.size), in \(view.superview?.bounds.size ?? .zero)")
        dictation.appeared()
        refresh()
        textDidChange(nil)
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        dictation.disappeared()
    }

    // MARK: Talking

    @objc private func talkDown() {
        guard hasFullAccess else { return refresh() }
        switch dictation.state {
        case .idle, .message:
            pressed = Date()
            tick.impactOccurred()
            dictation.start(latched: false)
        case .starting, .listening, .listeningInApp:
            // the second tap of a double tap only confirms the first
            if let p = pressed, Date().timeIntervalSince(p) < 0.6 { return }
            pressed = nil
            if dictation.latched { dictation.finish() }
        case .writing: break
        }
    }

    @objc private func talkUp() {
        guard let p = pressed, !dictation.latched else { return }
        // a short tap keeps listening, letting go after a hold ends it
        if Date().timeIntervalSince(p) < 0.35 { dictation.latch() } else { pressed = nil; dictation.finish() }
    }

    @objc private func sideTapped() {
        switch dictation.state {
        case .starting, .listening, .listeningInApp: dictation.cancel()
        default:
            if dictation.hasWaitingText { dictation.insertWaitingText() } else { undo() }
        }
        refresh()
    }

    private func refresh() {
        guard hasFullAccess else {
            bar.talk.show("To dictate, turn on Full Access in Settings", symbol: nil, plain: true)
            bar.language.isHidden = true
            bar.side.isHidden = true
            return
        }
        var busy = false
        switch dictation.state {
        case .idle: bar.talk.show("Hold or tap to talk", symbol: "mic.fill")
        case .starting: bar.talk.show("One moment…", symbol: "mic"); busy = true
        case .listening, .listeningInApp:
            bar.talk.show(dictation.latched ? "Tap when done" : "Let go when done", symbol: nil, voice: true)
            busy = true
        case .writing: bar.talk.show("Writing…", symbol: "ellipsis", plain: true)
        case .message(let m): bar.talk.show(m, symbol: nil, plain: true)
        }
        let waiting = dictation.hasWaitingText
        let symbol = busy ? "xmark" : waiting ? "text.insert" : "arrow.uturn.backward"
        bar.side.setImage(UIImage(systemName: symbol), for: .normal)
        bar.side.accessibilityLabel = busy ? "Cancel" : waiting ? "Insert the last dictation" : "Take back the last dictation"
        bar.side.isHidden = !busy && !waiting && last == nil
        languageMenu(hidden: busy)
    }

    private func languageMenu(hidden: Bool) {
        let p = dictation.preferences, all = p.languages
        bar.language.isHidden = hidden || all.count < 2
        guard !bar.language.isHidden else { return }
        bar.language.setTitle(p.spoken?.uppercased() ?? "Auto", for: .normal)
        bar.language.accessibilityLabel = "Spoken language"
        let choose: (String, String?) -> UIAction = { title, code in
            UIAction(title: title, state: p.spoken == code ? .on : .off) { [weak self] _ in
                p.spoken = code
                self?.dictation.languageChanged()
                self?.refresh()
            }
        }
        bar.language.menu = UIMenu(children: [choose("Detect automatically", nil)] + all.map { code in
            choose(Locale.current.localizedString(forLanguageCode: code) ?? code, code)
        })
    }

    // MARK: Text

    private func type(_ text: String) {
        let whole = Typing.joined(text, after: textDocumentProxy.documentContextBeforeInput)
        textDocumentProxy.insertText(whole)
        last = whole
        tick.impactOccurred()
        refresh()
    }

    /// Only while the text is still right in front of the cursor.
    private func undo() {
        guard let text = last else { return }
        last = nil
        let before = textDocumentProxy.documentContextBeforeInput ?? ""
        // apps show a keyboard only the last part of a long text
        guard !before.isEmpty, before.hasSuffix(text) || text.hasSuffix(before) else { return }
        for _ in text { textDocumentProxy.deleteBackward() }
    }

    private func press(_ key: Key) {
        let proxy = textDocumentProxy
        if last != nil { last = nil; refresh() }
        switch key {
        case .text(let t):
            proxy.insertText(t)
            if keys.shift == .once { keys.shift = .off }
        case .space:
            if Typing.endsWord(proxy.documentContextBeforeInput) {
                proxy.deleteBackward()
                proxy.insertText(". ")
            } else {
                proxy.insertText(" ")
            }
            keys.page = .letters
        case .enter: proxy.insertText("\n")
        case .delete: proxy.deleteBackward()
        default: break
        }
        capitalize()
    }

    override func textDidChange(_ input: UITextInput?) {
        super.textDidChange(input)
        let titles: [UIReturnKeyType: String] = [.go: "go", .search: "search", .send: "send", .next: "next", .done: "done", .join: "join"]
        keys.returnTitle = titles[textDocumentProxy.returnKeyType ?? .default] ?? "return"
        capitalize()
    }

    private func capitalize() {
        guard keys.shift != .locked else { return }
        let before = textDocumentProxy.documentContextBeforeInput
        switch textDocumentProxy.autocapitalizationType ?? .sentences {
        case .none: break
        case .allCharacters: keys.shift = .once
        case .words: keys.shift = before?.last.map(\.isWhitespace) ?? true ? .once : .off
        default: keys.shift = Typing.startsSentence(after: before) ? .once : .off
        }
    }

    // MARK: The app

    /// A keyboard has no official way to open its own app. This is the way that dictation keyboards use; if it stops
    /// working, the message says what to do instead.
    private func openApp() {
        let url = URL(string: "saylet://dictate")!
        let failed = { [weak self] in
            NSLog("SAYLET couldn't open the app")
            self?.dictation.explain("Open the Saylet app, then come back")
        }
        var next: UIResponder? = self
        while let r = next {
            if let app = r as? UIApplication {
                NSLog("SAYLET opens the app through the application")
                return app.open(url, options: [:]) { ok in if !ok { failed() } }
            }
            next = r.next
        }
        NSLog("SAYLET opens the app through the extension context")
        guard let context = extensionContext else { return failed() }
        context.open(url) { ok in if !ok { DispatchQueue.main.async(execute: failed) } }
    }
}
