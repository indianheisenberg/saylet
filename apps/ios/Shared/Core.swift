import CSaylet
import Foundation

struct Language: Decodable, Identifiable, Hashable {
    let code: String
    let name: String
    let file: String
    var id: String { code }
}

struct ModelFile: Decodable {
    let name: String
    let bytes: Int64
    let url: URL
}

struct Dictated: Decodable {
    let text: String
    let lang: String
    /// The person only said "scratch that": take the last dictation back.
    let undo: Bool
}

struct CoreError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

/// The shared Rust core (core/include/saylet_core.h). Its calls block: use them off the main thread.
final class Core: @unchecked Sendable {
    fileprivate let engine: OpaquePointer

    /// `small`: keep only one language in memory. A keyboard may use little of it.
    init(models: URL, small: Bool) {
        var cores: Int32 = 0
        var size = MemoryLayout<Int32>.size
        if sysctlbyname("hw.perflevel0.physicalcpu", &cores, &size, nil, 0) != 0 || cores < 1 { cores = 2 }
        engine = saylet_engine_new(models.path, UInt32(cores))
        if small { saylet_engine_set_low_memory(engine, 1) }
    }

    deinit { saylet_engine_free(engine) }

    fileprivate static func decode<T: Decodable>(_ type: T.Type, _ p: UnsafeMutablePointer<CChar>?) throws -> T {
        guard let p else { throw CoreError(message: "No answer from the speech engine") }
        defer { saylet_string_free(p) }
        let data = Data(String(cString: p).utf8)
        if let e = try? JSONDecoder().decode([String: String].self, from: data), let message = e["error"] {
            throw CoreError(message: message)
        }
        return try JSONDecoder().decode(type, from: data)
    }

    fileprivate struct Empty: Decodable {}

    static let languages: [Language] = {
        struct R: Decodable { let languages: [Language] }
        return (try? decode(R.self, saylet_languages()))?.languages ?? []
    }()

    func missing(_ langs: [String]) throws -> [ModelFile] {
        struct R: Decodable { let files: [ModelFile] }
        return try Core.decode(R.self, saylet_missing(engine, langs.joined(separator: ","))).files
    }

    func install(_ name: String, from file: URL) throws {
        _ = try Core.decode(Empty.self, saylet_install(engine, name, file.path))
    }

    func prepare(_ langs: [String]) throws {
        _ = try Core.decode(Empty.self, saylet_prepare(engine, langs.joined(separator: ",")))
    }

    /// A dictation while it is spoken. Sentences are recognized as they come. Dropping it cancels it.
    final class Session: @unchecked Sendable {
        private let core: Core // must outlive the session
        private let session: OpaquePointer

        init(_ core: Core, _ p: Preferences) {
            self.core = core
            let flags = UInt32(SAYLET_SPOKEN_COMMANDS) | (p.removeFillers ? UInt32(SAYLET_REMOVE_FILLERS) : 0) | (p.latin ? UInt32(SAYLET_LATIN) : 0)
            session = saylet_session_begin(core.engine, p.listening.joined(separator: ","), p.engineText, flags)
        }

        deinit { saylet_session_free(session) }

        func push(_ pcm: [Float]) { saylet_session_push(session, pcm, pcm.count) }
        func finish() throws -> Dictated { try Core.decode(Dictated.self, saylet_session_finish(session)) }
    }
}

struct Entry: Decodable, Identifiable, Equatable {
    let id: UInt64
    let time: Double
    let text: String
    let lang: String
    var date: Date { Date(timeIntervalSince1970: time / 1000) }
}

struct Stats: Decodable, Equatable {
    var words = 0
    var wpm = 0
    var streak = 0
}

/// Past dictations: one file on this iPhone that the app and the keyboard both write.
final class History: @unchecked Sendable {
    private let history: OpaquePointer

    init(folder: URL) { history = saylet_history_open(folder.appendingPathComponent("history").path) }
    deinit { saylet_history_free(history) }

    func add(_ d: Dictated, seconds: Double) {
        saylet_string_free(saylet_history_add(history, d.text, d.lang, "", UInt64(seconds * 1000)))
    }

    func list(_ query: String, limit: Int) throws -> [Entry] {
        struct R: Decodable { let entries: [Entry] }
        return try Core.decode(R.self, saylet_history_list(history, query, 0, limit)).entries
    }

    func delete(_ id: UInt64) throws { _ = try Core.decode(Core.Empty.self, saylet_history_delete(history, id)) }
    func deleteAll() throws { _ = try Core.decode(Core.Empty.self, saylet_history_prune(history, 0)) }

    func stats() throws -> Stats {
        try Core.decode(Stats.self, saylet_history_stats(history, Int32(TimeZone.current.secondsFromGMT() / 60)))
    }
}
