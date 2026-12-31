import Foundation

/// What the user chose in the app, readable by the keyboard.
struct Preferences {
    let store: UserDefaults

    init(group: String?) { store = group.flatMap { UserDefaults(suiteName: $0) } ?? .standard }

    var languages: [String] {
        get { store.stringArray(forKey: "languages") ?? ["en", "hi"] }
        nonmutating set { store.set(newValue, forKey: "languages") }
    }

    /// The one language the keyboard was set to, or nil to detect it.
    var spoken: String? {
        get { store.string(forKey: "spoken").flatMap { languages.contains($0) ? $0 : nil } }
        nonmutating set { store.set(newValue, forKey: "spoken") }
    }

    /// The languages to listen for now.
    var listening: [String] { spoken.map { [$0] } ?? languages }

    /// Names and terms to recognize.
    var words: [String] {
        get { store.stringArray(forKey: "words") ?? [] }
        nonmutating set { store.set(newValue, forKey: "words") }
    }

    /// Words that are often heard wrong, and what to write.
    var corrections: [Replacement] {
        get { read("corrections") ?? [] }
        nonmutating set { write(newValue, "corrections") }
    }

    var snippets: [Replacement] {
        get { read("snippets") ?? [] }
        nonmutating set { write(newValue, "snippets") }
    }

    /// All three, as the core takes them: one entry per line.
    var engineText: String {
        (words + (corrections + snippets).map { "\($0.heard) => \($0.written.replacingOccurrences(of: "\n", with: "\\n"))" }).joined(separator: "\n")
    }

    /// Hindi in English letters.
    var latin: Bool {
        get { store.object(forKey: "latin") as? Bool ?? true }
        nonmutating set { store.set(newValue, forKey: "latin") }
    }

    var saveHistory: Bool {
        get { store.object(forKey: "saveHistory") as? Bool ?? true }
        nonmutating set { store.set(newValue, forKey: "saveHistory") }
    }

    /// How long the app keeps the microphone ready after it recorded for the keyboard. 0: not at all.
    var readyMinutes: Int {
        get { store.object(forKey: "readyMinutes") as? Int ?? 5 }
        nonmutating set { store.set(newValue, forKey: "readyMinutes") }
    }

    var removeFillers: Bool {
        get { store.object(forKey: "removeFillers") as? Bool ?? true }
        nonmutating set { store.set(newValue, forKey: "removeFillers") }
    }

    /// The app was allowed to use the microphone. The keyboard can't ask for it.
    var microphoneAllowed: Bool {
        get { store.bool(forKey: "microphoneAllowed") }
        nonmutating set { store.set(newValue, forKey: "microphoneAllowed") }
    }

    /// How the last dictation went, for Settings > Diagnostics. Holds no text.
    var report: Report? {
        get { read("report") }
        nonmutating set { write(newValue, "report") }
    }

    private func read<T: Decodable>(_ key: String) -> T? { store.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) } }
    private func write<T: Encodable>(_ value: T, _ key: String) { store.set(try? JSONEncoder().encode(value), forKey: key) }

    #if DEBUG
    /// A recording that stands in for the microphone's sound in tests, since a simulator hears nothing.
    var testAudio: String? { store.string(forKey: "testAudio") }
    #endif
}

struct Replacement: Codable, Equatable, Identifiable {
    var id = UUID()
    var heard: String
    var written: String
}

struct Report: Codable, Equatable {
    var at = Date()
    var inKeyboard: Bool
    /// From the tap until the first sound arrived.
    var microphoneMs = 0
    var spokenSeconds = 0.0
    /// From the end of the recording until the text was there.
    var waitedMs = 0
    var memoryMB = 0
    var memoryPeakMB = 0
    var memoryLeftMB = 0
    var problem: String?
}
