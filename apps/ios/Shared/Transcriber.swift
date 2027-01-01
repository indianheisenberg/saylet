import Foundation

/// The engine and the history behind one queue, so that nothing waits for them on the main thread. Everything heard
/// between `begin` and `finish` is one dictation.
final class Transcriber: @unchecked Sendable {
    let history: History
    private let models: URL
    private let small: Bool
    private let queue = DispatchQueue(label: "app.saylet.engine", qos: .userInteractive)
    private lazy var core = Core(models: models, small: small)
    private var session: Core.Session?
    private var heard = 0
    #if DEBUG
    private var test: [Float]?
    #endif

    init(shared: URL, small: Bool) {
        models = ModelFolder.prepare(in: shared)
        history = History(folder: ModelFolder.onlyHere(shared.appendingPathComponent("data", isDirectory: true)))
        self.small = small
    }

    /// Loads a language ahead of the first dictation.
    func warmUp(_ p: Preferences) {
        let langs = p.listening
        queue.async { [self] in
            guard session == nil else { return }
            try? core.prepare(small ? Array(langs.prefix(1)) : langs)
        }
    }

    func begin(_ p: Preferences) {
        queue.async { [self] in
            heard = 0
            session = Core.Session(core, p)
            #if DEBUG
            test = p.testAudio.flatMap(TestAudio.read)
            #endif
        }
    }

    func push(_ pcm: [Float]) {
        queue.async { [self] in
            #if DEBUG
            if test != nil { return }
            #endif
            heard += pcm.count
            session?.push(pcm)
        }
    }

    func cancel() { queue.async { [self] in session = nil } }

    /// `done` is called on the main queue.
    func finish(save: Bool, _ done: @escaping (Result<Dictated, Error>, Report) -> Void) {
        queue.async { [self] in
            #if DEBUG
            if let test { heard = test.count; session?.push(test) }
            #endif
            let began = Date()
            let result = Result { () throws -> Dictated in
                guard let session else { throw CoreError(message: "Nothing was recorded") }
                return try session.finish()
            }
            session = nil
            let seconds = Double(heard) / 16_000
            if save, case .success(let d) = result, !d.text.isEmpty { history.add(d, seconds: seconds) }
            var r = Report(inKeyboard: small)
            r.spokenSeconds = seconds
            r.waitedMs = Int(Date().timeIntervalSince(began) * 1000)
            (r.memoryMB, r.memoryPeakMB) = Memory.footprint
            r.memoryLeftMB = Memory.left
            if case .failure(let e) = result { r.problem = e.localizedDescription }
            DispatchQueue.main.async { done(result, r) }
        }
    }

    /// Runs `body` with the engine, for downloads.
    func withCore<T>(_ body: @escaping (Core) throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { c in
            queue.async { [self] in c.resume(with: Result { try body(core) }) }
        }
    }
}
