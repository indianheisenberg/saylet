import Foundation

/// How the keyboard and the app talk. A keyboard may not use the microphone, so it asks the app to record, and the app
/// hands back the text. Everything goes through small files in the folder the two share on this iPhone; a Darwin
/// notification only says "look at the files again".
struct Bridge {
    enum Phase: String, Codable { case idle, recording, working }

    /// Written by the app.
    struct Status: Codable, Equatable {
        var phase = Phase.idle
        /// The microphone session is on: the keyboard can start a dictation without opening the app.
        var live = false
        var recordingSince: Date?
        /// The current dictation is meant for the keyboard, not for the app's own screen.
        var forKeyboard = false
        /// The last command the app has seen.
        var answered: UUID?
        /// Why the last dictation gave no text.
        var problem: String?
    }

    /// Written by the keyboard.
    struct Command: Codable, Equatable {
        enum Action: String, Codable { case start, finish, cancel }
        var id = UUID()
        var action: Action
        var at = Date()
        /// A command is a reaction to a tap. An old one must never turn the microphone on.
        func isFresh(_ now: Date = Date()) -> Bool { abs(now.timeIntervalSince(at)) < 10 }
    }

    /// A finished text that waits for the keyboard.
    struct Result: Codable, Equatable {
        var text: String
        /// Take the last dictation back instead.
        var undo = false
        var at = Date()
        func isFresh(_ now: Date = Date()) -> Bool { abs(now.timeIntervalSince(at)) < 600 }
    }

    /// The folder of everything the app and the keyboard share.
    var shared: URL { folder.deletingLastPathComponent() }

    enum Signal: String { case status, command }

    let folder: URL
    let group: String

    init?() {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "SayletGroup") as? String,
              let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) else { return nil }
        self.init(folder: url.appendingPathComponent("bridge", isDirectory: true), group: group)
    }

    init(folder: URL, group: String) {
        self.folder = folder
        self.group = group
        _ = ModelFolder.onlyHere(folder)
    }

    var status: Status { read("status.json") ?? Status() }
    func write(_ s: Status) { write(s, "status.json"); post(.status) }

    var command: Command? { read("command.json") }
    func send(_ c: Command) { write(c, "command.json"); post(.command) }

    var hasResult: Bool { (read("result.json") as Result?)?.isFresh() ?? false }
    func deliver(_ r: Result) { write(r, "result.json") }
    func discardResult() { try? FileManager.default.removeItem(at: url("result.json")) }

    /// Takes the finished text. Of several takers only one gets it, so that it is never typed twice.
    func claimResult() -> Result? {
        let mine = url("claimed-\(UUID().uuidString).json")
        guard (try? FileManager.default.moveItem(at: url("result.json"), to: mine)) != nil else { return nil }
        defer { try? FileManager.default.removeItem(at: mine) }
        guard let data = try? Data(contentsOf: mine), let r = try? JSONDecoder().decode(Result.self, from: data), r.isFresh() else { return nil }
        return r
    }

    /// Only a keyboard with Full Access can leave this mark.
    var keyboardWasSeen: Bool { FileManager.default.fileExists(atPath: url("keyboard-seen").path) }
    func markKeyboardSeen() {
        if !keyboardWasSeen { try? Data().write(to: url("keyboard-seen")) }
    }

    // MARK: Files

    private func url(_ name: String) -> URL { folder.appendingPathComponent(name) }

    private func read<T: Decodable>(_ name: String) -> T? {
        (try? Data(contentsOf: url(name))).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }

    private func write<T: Encodable>(_ value: T, _ name: String) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        // readable while the phone is locked, for a dictation that ends then
        try? data.write(to: url(name), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    // MARK: Signals

    private func name(_ s: Signal) -> String { "\(group).\(s.rawValue)" }

    private func post(_ s: Signal) {
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), CFNotificationName(name(s) as CFString), nil, nil, true)
    }

    func listen(for s: Signal, _ action: @escaping () -> Void) -> Listener { Listener(name(s), action) }

    /// Calls `action` on the main queue for as long as it is kept.
    final class Listener {
        private let action: () -> Void

        fileprivate init(_ name: String, _ action: @escaping () -> Void) {
            self.action = action
            CFNotificationCenterAddObserver(
                CFNotificationCenterGetDarwinNotifyCenter(), Unmanaged.passUnretained(self).toOpaque(),
                { _, me, _, _, _ in
                    guard let me else { return }
                    let l = Unmanaged<Listener>.fromOpaque(me).takeUnretainedValue()
                    DispatchQueue.main.async { l.action() }
                }, name as CFString, nil, .deliverImmediately)
        }

        deinit {
            CFNotificationCenterRemoveEveryObserver(CFNotificationCenterGetDarwinNotifyCenter(), Unmanaged.passUnretained(self).toOpaque())
        }
    }
}
