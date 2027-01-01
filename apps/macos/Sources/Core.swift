import CSaylet
import Foundation

struct Language: Decodable, Identifiable, Hashable {
    let code: String
    let name: String
    let file: String
    let built_in: Bool
    var id: String { code }
}

struct ModelFile: Decodable {
    let name: String
    let bytes: Int64
    let url: URL
}

/// The optional larger model for mixed Hindi and English.
struct LargeModel: Decodable {
    let available: Bool
    let installed: Bool
    let file: ModelFile
}

struct CoreError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

/// The shared Rust core (core/include/saylet_core.h). Its calls block: use them off the main thread.
final class Core: @unchecked Sendable {
    private let engine: OpaquePointer

    static let modelsFolder: URL = FileManager.default
        .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Saylet/models", isDirectory: true)

    init() {
        var cores: Int32 = 0
        var size = MemoryLayout<Int32>.size
        if sysctlbyname("hw.perflevel0.physicalcpu", &cores, &size, nil, 0) != 0 || cores < 1 { cores = 4 }
        engine = saylet_engine_new(Core.modelsFolder.path, UInt32(cores))
    }

    deinit { saylet_engine_free(engine) }

    private static func decode<T: Decodable>(_ type: T.Type, _ p: UnsafeMutablePointer<CChar>?) throws -> T {
        guard let p else { throw CoreError(message: "No answer from the speech engine") }
        defer { saylet_string_free(p) }
        let data = Data(String(cString: p).utf8)
        if let e = try? JSONDecoder().decode([String: String].self, from: data), let message = e["error"] {
            throw CoreError(message: message)
        }
        return try JSONDecoder().decode(type, from: data)
    }

    private struct Empty: Decodable {}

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

    func large() throws -> LargeModel { try Core.decode(LargeModel.self, saylet_large_status(engine)) }
    func useLarge(_ on: Bool) throws { _ = try Core.decode(Empty.self, saylet_large_use(engine, on ? 1 : 0)) }
    func removeLarge() throws { _ = try Core.decode(Empty.self, saylet_large_remove(engine)) }

    func begin(_ langs: [String], dictionary: String, options: UInt32) -> LiveSession? {
        saylet_session_begin(engine, langs.joined(separator: ","), dictionary, options).map(LiveSession.init)
    }

    static func findUpdate(in release: String, asset: String, current: String) throws -> Update? {
        struct R: Decodable { let version, notes: String?; let url, signature_url: URL?; let bytes: Int64? }
        let r = try decode(R.self, saylet_update_find(release, asset, current))
        guard let version = r.version, let url = r.url, let signature = r.signature_url else { return nil }
        return Update(version: version, notes: r.notes ?? "", url: url, signature: signature, bytes: r.bytes ?? 0)
    }

    static func verifyUpdate(_ file: URL, signature: String) throws {
        _ = try decode(Empty.self, saylet_update_verify(file.path, signature))
    }

    fileprivate static func call<T: Decodable>(_ type: T.Type, _ p: UnsafeMutablePointer<CChar>?) throws -> T { try decode(type, p) }
    fileprivate static func done(_ p: UnsafeMutablePointer<CChar>?) throws { _ = try decode(Empty.self, p) }
}

struct Update: Equatable {
    let version: String
    let notes: String
    let url: URL
    let signature: URL
    let bytes: Int64
}

struct Dictated: Decodable {
    let text: String
    let lang: String
    let undo: Bool
}

/// A dictation while it is spoken. Letting go of it without `finish` cancels it.
final class LiveSession: @unchecked Sendable {
    private let p: OpaquePointer
    init(_ p: OpaquePointer) { self.p = p }
    deinit { saylet_session_free(p) }

    func push(_ pcm: [Float]) { saylet_session_push(p, pcm, pcm.count) }
    /// Waits for the text.
    func finish() throws -> Dictated { try Core.call(Dictated.self, saylet_session_finish(p)) }
}

struct Entry: Decodable, Identifiable, Equatable {
    let id: UInt64
    let time: UInt64
    let text: String
    let lang: String
    let app: String
    var date: Date { Date(timeIntervalSince1970: Double(time) / 1000) }
}

struct Stats: Decodable, Equatable {
    var words = 0
    var wpm = 0
    var streak = 0
}

/// Past dictations, in one file on this Mac.
final class History: @unchecked Sendable {
    private let p: OpaquePointer
    init() { p = saylet_history_open(Core.modelsFolder.deletingLastPathComponent().appendingPathComponent("history.jsonl").path) }
    deinit { saylet_history_free(p) }

    func add(_ d: Dictated, app: String, milliseconds: UInt64) throws {
        _ = try Core.call(Entry.self, saylet_history_add(p, d.text, d.lang, app, milliseconds))
    }

    func list(_ query: String, limit: Int) throws -> [Entry] {
        struct R: Decodable { let entries: [Entry] }
        return try Core.call(R.self, saylet_history_list(p, query, 0, limit)).entries
    }

    func stats() throws -> Stats { try Core.call(Stats.self, saylet_history_stats(p, Int32(TimeZone.current.secondsFromGMT() / 60))) }
    func delete(_ id: UInt64) throws { try Core.done(saylet_history_delete(p, id)) }
    func deleteAll() throws { try Core.done(saylet_history_prune(p, 0)) }
}
