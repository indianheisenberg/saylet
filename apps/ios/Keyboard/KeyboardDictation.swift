import UIKit

/// One dictation after another, recorded and transcribed inside the keyboard. When the keyboard can't have the
/// microphone, the app records instead (see Bridge).
final class KeyboardDictation {
    enum State: Equatable {
        case idle
        case starting
        case listening
        case writing
        /// The app records.
        case listeningInApp
        case message(String)
    }

    private(set) var state = State.idle { didSet { if state != oldValue { changed?() } } }
    /// Goes on when the finger is lifted.
    private(set) var latched = false { didSet { changed?() } }

    var changed: (() -> Void)?
    var level: ((Float) -> Void)?
    var insert: ((String) -> Void)?
    var undo: (() -> Void)?
    var openApp: (() -> Void)?

    let bridge: Bridge?
    let preferences: Preferences

    // iOS makes new controllers in the same process: the model and its memory are kept once
    private static var transcriber: Transcriber?

    private let microphone: KeyboardMicrophone
    private var listener: Bridge.Listener?
    private var tapped = Date()
    private var firstSound = Date()
    private var asked: UUID?
    private var limit: DispatchWorkItem?
    private var visible = false

    init(host: UIView) {
        bridge = Bridge()
        preferences = Preferences(group: bridge?.group)
        microphone = KeyboardMicrophone(in: host)
        microphone.onSound = { [weak self] in self?.heard($0) }
        // what was said until then isn't lost
        microphone.onLost = { [weak self] in self?.transcribe() }
        listener = bridge?.listen(for: .status) { [weak self] in self?.appChanged() }
    }

    // MARK: Coming and going

    func appeared() {
        visible = true
        bridge?.markKeyboardSeen()
        warmUp()
        appChanged()
    }

    func disappeared() {
        visible = false
        if state == .starting || state == .listening { cancel() }
    }

    private func warmUp() {
        guard let bridge else { return }
        if Self.transcriber == nil { Self.transcriber = Transcriber(shared: bridge.shared, small: true) }
        Self.transcriber?.warmUp(preferences)
    }

    func languageChanged() { warmUp() }

    // MARK: The button

    func start(latched: Bool) {
        switch state {
        case .idle, .message: break
        default: return
        }
        self.latched = latched
        tapped = Date()
        guard preferences.microphoneAllowed, !testsWithoutMicrophone else { return askApp() }
        state = .starting
        Self.transcriber?.begin(preferences)
        microphone.start { [weak self] ok in
            guard let self, self.state == .starting else { return }
            guard ok else {
                Self.transcriber?.cancel()
                return self.askApp()
            }
            self.firstSound = Date()
            NSLog("SAYLET hears after \(Int(self.firstSound.timeIntervalSince(self.tapped) * 1000)) ms")
            self.state = .listening
            let stop = DispatchWorkItem { [weak self] in self?.finish() }
            self.limit = stop
            DispatchQueue.main.asyncAfter(deadline: .now() + 600, execute: stop)
        }
    }

    func latch() {
        if state == .starting || state == .listening { latched = true }
    }

    func finish() {
        switch state {
        case .starting: cancel() // let go before the microphone was on: nothing was heard
        case .listening:
            limit?.cancel()
            state = .writing
            microphone.stop { [weak self] in self?.transcribe() }
        case .listeningInApp: tellApp(.finish)
        default: break
        }
    }

    func cancel() {
        limit?.cancel()
        latched = false
        if state == .listeningInApp { return tellApp(.cancel) }
        microphone.cancel()
        Self.transcriber?.cancel()
        state = .idle
    }

    func explain(_ message: String) { show(message) }

    private func show(_ message: String) {
        limit?.cancel()
        latched = false
        state = .message(message)
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in
            if self?.state == .message(message) { self?.state = .idle }
        }
    }

    // MARK: In the keyboard

    private func heard(_ pcm: [Float]) {
        Self.transcriber?.push(pcm)
        level?(Level.of(pcm))
    }

    private func transcribe() {
        limit?.cancel()
        state = .writing
        let microphoneMs = Int(firstSound.timeIntervalSince(tapped) * 1000)
        let keep = preferences.saveHistory
        Self.transcriber?.finish(save: keep) { [weak self] result, report in
            var report = report
            report.inKeyboard = true
            report.microphoneMs = microphoneMs
            self?.preferences.report = report
            NSLog("SAYLET \(report)")
            self?.done(result)
        }
    }

    private func done(_ result: Swift.Result<Dictated, Error>) {
        latched = false
        switch result {
        case .success(let d) where d.undo: give(.init(text: "", undo: true))
        case .success(let d) where d.text.isEmpty: show("Didn't catch that")
        case .success(let d): give(.init(text: d.text))
        case .failure(let e): show(e.localizedDescription)
        }
    }

    private func give(_ r: Bridge.Result) {
        state = .idle
        // when the keyboard is gone, so is the field: the text waits for the next time
        if !visible { if !r.undo { bridge?.deliver(r) } } else if r.undo { undo?() } else { insert?(r.text) }
    }

    // MARK: Through the app

    var hasWaitingText: Bool { bridge?.hasResult ?? false }

    func insertWaitingText() {
        if let r = bridge?.claimResult() { give(r) }
        changed?()
    }

    private func askApp() {
        guard bridge != nil else { return show("Saylet isn't installed correctly") }
        latched = true // the finger can't stay down in another app
        state = .starting
        tellApp(.start)
    }

    private func tellApp(_ action: Bridge.Command.Action) {
        guard let bridge else { return }
        let c = Bridge.Command(action: action)
        asked = c.id
        bridge.send(c)
        // the app answers at once if it is running in the background
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { [weak self] in
            guard let self, self.asked == c.id else { return }
            self.asked = nil
            if action == .start {
                self.latched = false
                self.state = .idle
                self.openApp?()
            } else {
                self.show("The recording was lost")
            }
        }
    }

    private func appChanged() {
        guard visible, let s = bridge?.status else { return }
        if let id = asked, s.answered == id { asked = nil }
        guard s.forKeyboard || state == .listeningInApp else { return }
        switch s.phase {
        case .recording:
            if asked == nil { latched = true; state = .listeningInApp }
        case .working:
            if state == .listeningInApp { state = .writing }
        case .idle:
            guard state == .listeningInApp || state == .writing else { return }
            latched = false
            if let r = bridge?.claimResult() {
                give(r)
            } else if let problem = s.problem {
                show(problem)
            } else {
                state = .idle
            }
        }
    }

    private var testsWithoutMicrophone: Bool {
        #if DEBUG
        return preferences.store.bool(forKey: "testNoKeyboardMicrophone")
        #else
        return false
        #endif
    }
}
