import AVFAudio
import SwiftUI

/// What the screens show: setup, dictating in the app and for the keyboard, history and languages.
@MainActor
final class AppModel: ObservableObject {
    typealias Phase = Bridge.Phase

    @Published private(set) var phase = Phase.idle
    /// The dictation goes to the keyboard in another app.
    @Published private(set) var forKeyboard = false
    /// The microphone is kept ready for the keyboard.
    @Published private(set) var ready = false
    @Published private(set) var levels = [Float](repeating: 0, count: 24)
    @Published var problem: String?

    @Published private(set) var microphone = AVAudioApplication.shared.recordPermission
    @Published private(set) var keyboardAdded = false
    @Published private(set) var fullAccess = false

    @Published private(set) var entries: [Entry] = []
    @Published private(set) var stats = Stats()
    @Published var search = "" { didSet { if search != oldValue { reloadHistory() } } }

    /// Language codes that are being fetched, with how far they are.
    @Published private(set) var fetching: [String: Double] = [:]

    let preferences: Preferences
    private let bridge: Bridge?
    private let transcriber: Transcriber
    private let mic = AppMicrophone()
    private var listener: Bridge.Listener?
    private var handled: UUID?
    private var limit: Task<Void, Never>?
    private var closing: Task<Void, Never>?

    init() {
        bridge = Bridge()
        preferences = Preferences(group: bridge?.group)
        // without a shared folder (a build signed without the App Group) the app alone still works
        let shared = bridge?.shared ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        transcriber = Transcriber(shared: shared, small: false)
        mic.onSound = { [weak self, transcriber] pcm in
            transcriber.push(pcm)
            let level = Level.of(pcm)
            DispatchQueue.main.async { self?.push(level) }
        }
        mic.onLost = { [weak self] in MainActor.assumeIsolated { self?.lost() } }
        listener = bridge?.listen(for: .command) { [weak self] in MainActor.assumeIsolated { self?.obey() } }
        tell() // what a former run left behind is over
        transcriber.warmUp(preferences)
        refresh()
    }

    /// When the app comes to the front.
    func becameActive() {
        obey(onScreen: true) // the application itself may still say it is inactive
        refresh()
    }

    func refresh() {
        microphone = AVAudioApplication.shared.recordPermission
        preferences.microphoneAllowed = microphone == .granted
        #if DEBUG
        if preferences.testAudio != nil { preferences.microphoneAllowed = true }
        #endif
        let id = (Bundle.main.bundleIdentifier ?? "") + ".keyboard"
        keyboardAdded = (UserDefaults.standard.stringArray(forKey: "AppleKeyboards") ?? []).contains(id)
        fullAccess = bridge?.keyboardWasSeen ?? false
        reloadHistory()
    }

    var isSetUp: Bool { microphone == .granted && keyboardAdded && fullAccess }

    func askForMicrophone() {
        if microphone == .undetermined {
            AVAudioApplication.requestRecordPermission { _ in DispatchQueue.main.async { self.refresh() } }
        } else {
            openSettings()
        }
    }

    func openSettings() { UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!) }

    // MARK: Dictating

    /// A command from the keyboard. The app may only turn the microphone on while it is on the screen.
    private func obey(onScreen: Bool = false) {
        guard let c = bridge?.command, c.id != handled, c.isFresh() else { return }
        switch c.action {
        case .start:
            guard mic.isOpen || onScreen || UIApplication.shared.applicationState == .active else { return }
            handled = c.id
            if phase == .idle { start(forKeyboard: true) } else { tell() }
        case .finish: handled = c.id; finish()
        case .cancel: handled = c.id; cancel()
        }
    }

    func start(forKeyboard: Bool = false) {
        guard phase == .idle else { return }
        problem = nil
        guard preferences.microphoneAllowed else {
            fail("Saylet may not use the microphone. Allow it in Settings.")
            return tell()
        }
        do { try mic.open() } catch {
            fail("The microphone couldn't be started. Another app may be using it.")
            return tell()
        }
        self.forKeyboard = forKeyboard
        closing?.cancel()
        levels = levels.map { _ in 0 }
        transcriber.begin(preferences)
        mic.capturing = true
        phase = .recording
        tell()
        limit = Task { [weak self] in
            try? await Task.sleep(for: .seconds(600))
            if !Task.isCancelled { self?.finish() }
        }
    }

    func finish() {
        guard phase == .recording else { return tell() }
        limit?.cancel()
        phase = .working
        tell()
        Task {
            try? await Task.sleep(for: .milliseconds(150)) // the end of the last word
            write()
        }
    }

    private func write() {
        // the app may be on its way to the background
        let task = UIApplication.shared.beginBackgroundTask()
        mic.capturing = false
        rest()
        transcriber.finish(save: preferences.saveHistory) { [weak self] result, report in
            defer { UIApplication.shared.endBackgroundTask(task) }
            guard let self else { return }
            self.preferences.report = report
            switch result {
            case .failure(let e): self.fail(e.localizedDescription)
            case .success(let d) where d.undo: if self.forKeyboard { self.bridge?.deliver(.init(text: "", undo: true)) }
            case .success(let d) where d.text.isEmpty: self.fail("Didn't catch that")
            case .success(let d): if self.forKeyboard { self.bridge?.deliver(.init(text: d.text)) }
            }
            self.phase = .idle
            self.tell()
            self.reloadHistory()
        }
    }

    func cancel() {
        guard phase == .recording else { return tell() }
        limit?.cancel()
        transcriber.cancel()
        mic.capturing = false
        phase = .idle
        rest()
        tell()
    }

    private func lost() {
        // what was said until then isn't lost
        ready = false
        if phase == .recording { finish() } else { tell() }
    }

    /// Between dictations: keep the microphone for the keyboard for a while, or turn it off.
    private func rest() {
        closing?.cancel()
        let minutes = preferences.readyMinutes
        guard mic.isOpen, minutes > 0, forKeyboard || ready else { return close() }
        ready = true
        closing = Task { [weak self] in
            try? await Task.sleep(for: .seconds(minutes * 60))
            if !Task.isCancelled { self?.close() }
        }
    }

    func close() {
        guard phase != .recording else { return }
        closing?.cancel()
        mic.close()
        ready = false
        tell()
    }

    private func fail(_ message: String) { problem = message }

    private func tell() {
        bridge?.write(.init(phase: phase, live: mic.isOpen, recordingSince: phase == .recording ? Date() : nil,
                            forKeyboard: forKeyboard, answered: handled, problem: problem))
    }

    private func push(_ level: Float) {
        guard phase == .recording else { return }
        levels.removeFirst()
        levels.append(level)
    }

    // MARK: History

    func reloadHistory() {
        let (query, history) = (search, transcriber.history)
        Task.detached(priority: .userInitiated) {
            let entries = (try? history.list(query, limit: 500)) ?? []
            let stats = (try? history.stats()) ?? Stats()
            await MainActor.run { [weak self] in
                guard let self, self.search == query else { return }
                self.entries = entries
                self.stats = stats
            }
        }
    }

    func delete(_ e: Entry) {
        do { try transcriber.history.delete(e.id) } catch { fail(error.localizedDescription) }
        reloadHistory()
    }

    func deleteAll() {
        do { try transcriber.history.deleteAll() } catch { fail(error.localizedDescription) }
        reloadHistory()
    }

    // MARK: Languages

    var languages: [Language] {
        preferences.languages.compactMap { c in Core.languages.first { $0.code == c } }
    }

    /// Fetches what a language needs, then speaks it. The only time the app uses the network.
    func add(_ l: Language) {
        guard fetching[l.code] == nil else { return }
        fetching[l.code] = 0
        problem = nil
        Task {
            defer { fetching[l.code] = nil }
            do {
                let files = try await transcriber.withCore { try $0.missing([l.code]) }
                let total = Double(max(1, files.reduce(0) { $0 + $1.bytes }))
                var before = 0.0
                for f in files {
                    let done = before
                    let got = try await Download.fetch(f.url) { bytes in
                        Task { @MainActor in if self.fetching[l.code] != nil { self.fetching[l.code] = min(1, (done + Double(bytes)) / total) } }
                    }
                    defer { try? FileManager.default.removeItem(at: got) }
                    try await transcriber.withCore { try $0.install(f.name, from: got) }
                    before += Double(f.bytes)
                }
                if !preferences.languages.contains(l.code) { preferences.languages.append(l.code) }
                transcriber.warmUp(preferences)
            } catch {
                fail("\(l.name) couldn't be added: \(error.localizedDescription)")
            }
        }
    }

    func remove(_ l: Language) {
        guard preferences.languages.count > 1 else { return }
        objectWillChange.send()
        preferences.languages.removeAll { $0 == l.code }
        transcriber.warmUp(preferences)
        // several languages can share a file
        guard !languages.contains(where: { $0.file == l.file }) else { return }
        let file = ModelFolder.file(l.file)
        if FileManager.default.fileExists(atPath: file.builtIn.path) { return }
        if let shared = bridge?.shared { try? FileManager.default.removeItem(at: shared.appendingPathComponent("models/\(file.name)")) }
    }
}

/// A download with progress.
private final class Download: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let progress: @Sendable (Int64) -> Void
    private var continuation: CheckedContinuation<URL, Error>?

    private init(_ progress: @escaping @Sendable (Int64) -> Void) { self.progress = progress }

    static func fetch(_ url: URL, progress: @escaping @Sendable (Int64) -> Void) async throws -> URL {
        let d = Download(progress)
        let session = URLSession(configuration: .ephemeral, delegate: d, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        return try await withCheckedThrowingContinuation { c in
            d.continuation = c
            session.downloadTask(with: url).resume()
        }
    }

    func urlSession(_ s: URLSession, downloadTask: URLSessionDownloadTask, didWriteData: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        progress(totalBytesWritten)
    }

    func urlSession(_ s: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        let status = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else {
            continuation?.resume(throwing: CoreError(message: "the server answered \(status)"))
            continuation = nil
            return
        }
        let kept = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        continuation?.resume(with: Result { try FileManager.default.moveItem(at: location, to: kept); return kept })
        continuation = nil
    }

    func urlSession(_ s: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error { continuation?.resume(throwing: error) }
        continuation = nil
    }
}
