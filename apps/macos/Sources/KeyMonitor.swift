import AppKit

/// Watches the keyboard in every app (needs the Accessibility permission).
/// Hold the hotkey: dictate until it is let go. Double-tap it, or press Space while holding: hands-free, until the
/// next press. Esc: cancel. Any other key while holding: it was a shortcut such as Fn+Delete, so cancel quietly.
@MainActor
final class KeyMonitor {
    enum Action { case start, handsFree, finish, cancel }

    /// Marks the events Saylet itself sends.
    nonisolated static let ownEvent: Int64 = 0x5341_594C

    var hotKey: HotKey = .fn { didSet { reset() } }
    var onAction: ((Action) -> Void)?
    /// The user typed or clicked since this was last set to false.
    var userActed = true

    private enum State { case idle, holding(since: TimeInterval), handsFree }
    private var state = State.idle
    private var isDown = false
    private var lastTap: TimeInterval = 0
    private var tap: CFMachPort?

    var isRunning: Bool { tap != nil }

    func startIfAllowed() {
        guard tap == nil, AXIsProcessTrusted() else { return }
        let types: [CGEventType] = [.flagsChanged, .keyDown, .leftMouseDown]
        let mask = types.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        let me = Unmanaged.passUnretained(self).toOpaque()
        tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: mask, callback: { _, type, event, me in
            // the tap's source is on the main run loop
            let swallow = MainActor.assumeIsolated {
                Unmanaged<KeyMonitor>.fromOpaque(me!).takeUnretainedValue().handle(type, event)
            }
            return swallow ? nil : Unmanaged.passUnretained(event)
        }, userInfo: me)
        guard let tap else { return }
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    /// The dictation ended for another reason (an error, the time limit).
    func reset() { state = .idle }

    /// Returns whether the event is ours alone, and must not reach the app in front.
    private func handle(_ type: CGEventType, _ event: CGEvent) -> Bool {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            // the key may have been let go meanwhile
            if isDown, CGEventSource.flagsState(.combinedSessionState).rawValue & hotKey.mask == 0 { released() }
            return false
        case .leftMouseDown:
            userActed = true
            return false
        case .flagsChanged:
            guard event.getIntegerValueField(.keyboardEventKeycode) == hotKey.keyCode else { return false }
            let down = event.flags.rawValue & hotKey.mask != 0
            guard down != isDown else { return false }
            down ? pressed() : released()
            return false
        case .keyDown:
            guard event.getIntegerValueField(.eventSourceUserData) != KeyMonitor.ownEvent else { return false }
            let key = event.getIntegerValueField(.keyboardEventKeycode)
            switch state {
            case .idle:
                userActed = true
                return false
            case .holding where key == 49: // Space
                state = .handsFree
                onAction?(.handsFree)
                return true
            case .holding, .handsFree:
                if key == 53 { // Esc
                    state = .idle
                    onAction?(.cancel)
                    return true
                }
                if case .holding = state {
                    state = .idle
                    onAction?(.cancel)
                }
                userActed = true
                return false
            }
        default:
            return false
        }
    }

    private func pressed() {
        isDown = true
        let now = ProcessInfo.processInfo.systemUptime
        switch state {
        case .handsFree:
            state = .idle
            onAction?(.finish)
        case .idle, .holding:
            if now - lastTap < 0.4 {
                lastTap = 0
                state = .handsFree
                onAction?(.start)
                onAction?(.handsFree)
            } else {
                state = .holding(since: now)
                onAction?(.start)
            }
        }
    }

    private func released() {
        isDown = false
        guard case .holding(let since) = state else { return }
        state = .idle
        let now = ProcessInfo.processInfo.systemUptime
        if now - since < 0.25 {
            lastTap = now
            onAction?(.cancel)
        } else {
            onAction?(.finish)
        }
    }
}
