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

    func transcribe(_ pcm: [Float], langs: [String], dictionary: String, removeFillers: Bool) throws -> String {
        struct R: Decodable { let text: String }
        let flags = UInt32(SAYLET_SPOKEN_BREAKS) | (removeFillers ? UInt32(SAYLET_REMOVE_FILLERS) : 0)
        return try Core.decode(R.self, saylet_transcribe(engine, pcm, pcm.count, langs.joined(separator: ","), dictionary, flags)).text
    }
}
