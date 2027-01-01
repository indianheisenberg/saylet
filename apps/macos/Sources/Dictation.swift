import AppKit
import AVFoundation
import CSaylet

/// Ties the parts together: key, microphone, models, text.
@MainActor
final class Dictation: ObservableObject {
    enum Models: Equatable { case loading, downloading(Double), ready, failed(String) }

    /// The optional larger model. `off`: on this Mac, but not used.
    enum Large: Equatable { case unavailable, notAdded, downloading(Double), loading, on, off, failed(String) }

    @Published private(set) var models = Models.loading
    @Published private(set) var large = Large.unavailable
    @Published private(set) var largeBytes: Int64 = 0
    @Published private(set) var entries: [Entry] = []
    @Published private(set) var stats = Stats()
    @Published var query = "" { didSet { if query != oldValue { reloadHistory() } } }
    @Published private(set) var micAllowed = false
    @Published private(set) var accessibilityAllowed = false
    @Published private(set) var isRecording = false

    let settings: Settings
    private let core = Core()
    private let history = History()
    private let files = DispatchQueue(label: "app.saylet.history", qos: .userInitiated)
    private var session: LiveSession?
    private var began = Date()
    private var shown = 100
    private let work = DispatchQueue(label: "app.saylet.engine", qos: .userInteractive)
    private let recorder = Recorder()
    private let overlay = Overlay()
    private let keys = KeyMonitor()
    let others: OtherApps
    private var warned = false
    private var loadTask: Task<Void, Never>?
    private var largeTask: Task<Void, Never>?
    private var limit: DispatchWorkItem?
    private var starting: DispatchWorkItem?

    /// `sample`: made-up content, for `Screenshots`.
    init(settings: Settings, sample: Bool = false) {
        self.settings = settings
        others = OtherApps(watch: !sample)
        if sample {
            let now = UInt64(Date().timeIntervalSince1970 * 1000)
            entries = [(0, "Let's move the review to Thursday, so everyone has time to read the draft first."), (1, "Kal meeting hai, office jana hai."), (30, "Thanks, that works for me. I'll bring the printed copies and the two sample boards, and we can decide on the colors together before lunch.")]
                .map { Entry(id: UInt64(100 - $0.0), time: now - UInt64($0.0) * 3_600_000, text: $0.1, lang: "en", app: "Notes") }
            stats = Stats(words: 13_400, wpm: 134, streak: 8)
            micAllowed = true
            large = .notAdded
            largeBytes = 574_041_195
            return
        }
        recorder.onLevel = { [weak self] in self?.overlay.model.push($0) }
        keys.hotKey = settings.hotKey
        keys.onAction = { [weak self] in self?.act($0) }
        refreshPermissions()
        // macOS has no notice for a permission that was just given
        Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshPermissions() }
        }
        loadModels()
        loadLarge()
        reloadHistory()
    }

    var isReady: Bool { micAllowed && accessibilityAllowed && models == .ready }

    func hotKeyChanged() { keys.hotKey = settings.hotKey }

    // MARK: Permissions

    private func refreshPermissions() {
        let mic = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
        let ax = AXIsProcessTrusted()
        if mic != micAllowed { micAllowed = mic }
        if ax != accessibilityAllowed { accessibilityAllowed = ax }
        keys.startIfAllowed()
    }

    func askForMicrophone() {
        if AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined {
            AVCaptureDevice.requestAccess(for: .audio) { _ in
                DispatchQueue.main.async { self.refreshPermissions() }
            }
        } else {
            openPrivacy("Privacy_Microphone")
        }
    }

    func askForAccessibility() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        if !AXIsProcessTrustedWithOptions(options) { openPrivacy("Privacy_Accessibility") }
    }

    private func openPrivacy(_ pane: String) {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)")!)
    }

    // MARK: Models

    /// Installs (from the app itself, else by download) and loads what the chosen languages need.
    func loadModels() {
        loadTask?.cancel()
        models = .loading
        let langs = settings.languages
        loadTask = Task {
            do {
                let files = try await run { try $0.missing(langs) }
                let total = max(1, files.reduce(0) { $0 + $1.bytes })
                var done: Int64 = 0
                for file in files {
                    if let bundled = Bundle.main.resourceURL?.appendingPathComponent("models/\(file.name)"), FileManager.default.fileExists(atPath: bundled.path) {
                        try await run { try $0.install(file.name, from: bundled) }
                    } else {
                        models = .downloading(Double(done) / Double(total))
                        let base = done
                        let got = try await Downloader.fetch(file.url) { bytes in
                            Task { @MainActor in
                                if case .downloading = self.models { self.models = .downloading(Double(base + bytes) / Double(total)) }
                            }
                        }
                        defer { try? FileManager.default.removeItem(at: got) }
                        try await run { try $0.install(file.name, from: got) }
                    }
                    try Task.checkCancellation()
                    done += file.bytes
                }
                models = .loading
                try await run { try $0.prepare(langs) }
                try Task.checkCancellation()
                models = .ready
            } catch {
                if !Task.isCancelled { models = .failed(error.localizedDescription) }
            }
        }
    }

    /// Brings the larger model to what the settings say, downloading it first if it isn't here.
    private func loadLarge() {
        largeTask?.cancel()
        let wanted = settings.largeModel
        largeTask = Task {
            do {
                let status = try await run { try $0.large() }
                largeBytes = status.file.bytes
                guard status.available else { return large = .unavailable }
                guard wanted else {
                    try await run { try $0.useLarge(false) }
                    if !Task.isCancelled { large = status.installed ? .off : .notAdded }
                    return
                }
                if !status.installed {
                    large = .downloading(0)
                    let total = Double(max(1, status.file.bytes))
                    let got = try await Downloader.fetch(status.file.url) { bytes in
                        Task { @MainActor in
                            if case .downloading = self.large { self.large = .downloading(Double(bytes) / total) }
                        }
                    }
                    defer { try? FileManager.default.removeItem(at: got) }
                    try Task.checkCancellation()
                    large = .loading
                    try await run { try $0.install(status.file.name, from: got) }
                }
                try Task.checkCancellation()
                large = .loading
                try await run { try $0.useLarge(true) }
                if !Task.isCancelled { large = .on }
            } catch {
                if !Task.isCancelled { large = .failed(error.localizedDescription) }
            }
        }
    }

    func setLarge(_ on: Bool) {
        settings.largeModel = on
        loadLarge()
    }

    func removeLarge() {
        largeTask?.cancel()
        settings.largeModel = false
        largeTask = Task {
            do {
                try await run { try $0.removeLarge() }
                large = .notAdded
            } catch {
                large = .failed(error.localizedDescription)
            }
        }
    }

    private func run<T: Sendable>(_ body: @escaping @Sendable (Core) throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { c in
            work.async { [core] in c.resume(with: Result { try body(core) }) }
        }
    }

    // MARK: History

    private func reloadHistory() {
        let (query, limit) = (query, shown)
        files.async { [history] in
            let list = (try? history.list(query, limit: limit)) ?? []
            let stats = (try? history.stats()) ?? Stats()
            DispatchQueue.main.async {
                guard query == self.query else { return }
                self.entries = list
                self.stats = stats
            }
        }
    }

    var hasMore: Bool { entries.count >= shown }

    func showMore() {
        shown += 200
        reloadHistory()
    }

    func delete(_ entry: Entry) { change { try $0.delete(entry.id) } }
    func deleteHistory() { change { try $0.deleteAll() } }

    private func change(_ body: @escaping @Sendable (History) throws -> Void) {
        files.async { [history] in
            do {
                try body(history)
            } catch {
                DispatchQueue.main.async { self.overlay.show(.message(error.localizedDescription)) }
            }
            DispatchQueue.main.async { self.reloadHistory() }
        }
    }

    // MARK: Dictating

    private func act(_ action: KeyMonitor.Action) {
        switch action {
        case .start: start()
        case .handsFree:
            guard isRecording else { return }
            overlay.show(.handsFree)
        case .finish: finish()
        case .cancel: cancel()
        }
    }

    private func start() {
        guard !isRecording else { return }
        guard micAllowed else { return refuse("Saylet needs the microphone. Open Saylet to allow it.") }
        switch models {
        case .ready: break
        case .failed(let why): return refuse(why)
        default: return refuse("Still getting the language ready, one moment")
        }
        guard !Inserter.inPasswordField() else { return refuse("Saylet doesn't type into password fields") }
        var options = UInt32(SAYLET_SPOKEN_COMMANDS)
        if settings.removeFillers { options |= UInt32(SAYLET_REMOVE_FILLERS) }
        if settings.latinHindi { options |= UInt32(SAYLET_LATIN) }
        guard let live = core.begin(settings.languages, dictionary: settings.dictionary, options: options) else { return refuse("The speech engine couldn't start") }
        session = live
        began = Date()
        isRecording = true
        recorder.start(heard: { live.push($0) }, failed: { [weak self] in self?.refuse($0) })
        // not for a key that was only tapped, or used in a shortcut
        let begin = DispatchWorkItem { [weak self] in
            guard let self, self.isRecording else { return }
            if self.overlay.model.phase != .handsFree { self.overlay.show(.listening) }
            self.play("Tink")
        }
        starting = begin
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: begin)
        let stop = DispatchWorkItem { [weak self] in
            self?.keys.reset()
            self?.finish()
        }
        limit = stop
        DispatchQueue.main.asyncAfter(deadline: .now() + 600, execute: stop)
    }

    private func refuse(_ message: String) {
        keys.reset()
        ended()
        session = nil
        recorder.stop(tail: 0)
        overlay.show(.message(message))
    }

    private func ended() {
        isRecording = false
        starting?.cancel()
        limit?.cancel()
    }

    private func cancel() {
        guard isRecording else { return }
        ended()
        session = nil
        recorder.stop(tail: 0)
        overlay.show(.hidden)
    }

    private func finish() {
        guard isRecording else { return }
        ended()
        overlay.show(.working)
        guard let live = session else { return }
        session = nil
        let spoken = Date().timeIntervalSince(began)
        recorder.stop { [weak self] in
            guard let self else { return }
            self.work.async {
                let result = Result { try live.finish() }
                DispatchQueue.main.async { self.deliver(result, spoken: spoken) }
            }
        }
    }

    private func deliver(_ result: Result<Dictated, Error>, spoken: TimeInterval) {
        // the next dictation may have begun already: its pill stays
        func show(_ phase: OverlayModel.Phase) { if !isRecording { overlay.show(phase) } }
        switch result {
        case .failure(let error): show(.message(error.localizedDescription))
        case .success(let d) where d.undo:
            show(Inserter.undo(untouched: !keys.userActed) ? .hidden : .message("There is nothing to take back"))
        case .success(let d) where d.text.isEmpty: show(.message("Didn't catch that"))
        case .success(let d):
            // the field may have changed since the key was pressed
            guard !Inserter.inPasswordField() else { return show(.message("Saylet doesn't type into password fields")) }
            show(.hidden)
            Inserter.insert(d.text, untouched: !keys.userActed)
            keys.userActed = false
            play("Pop")
            if !warned, let other = others.name {
                warned = true
                show(.message("\(other) \(others.several ? "are" : "is") running too. If text appears twice, open Saylet"))
            }
            guard settings.saveHistory else { return }
            let app = NSWorkspace.shared.frontmostApplication?.localizedName ?? ""
            change { try $0.add(d, app: app, milliseconds: UInt64(max(0, spoken) * 1000)) }
        }
    }

    private func play(_ name: String) {
        guard settings.sounds, let sound = NSSound(named: name) else { return }
        sound.volume = 0.25
        sound.play()
    }
}

/// A download with progress.
final class Downloader: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let progress: @Sendable (Int64) -> Void
    private var continuation: CheckedContinuation<URL, Error>?

    private init(_ progress: @escaping @Sendable (Int64) -> Void) { self.progress = progress }

    static func fetch(_ url: URL, progress: @escaping @Sendable (Int64) -> Void) async throws -> URL {
        let d = Downloader(progress)
        let session = URLSession(configuration: .ephemeral, delegate: d, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { c in
                d.continuation = c
                session.downloadTask(with: url).resume()
            }
        } onCancel: {
            session.invalidateAndCancel()
        }
    }

    func urlSession(_ s: URLSession, downloadTask: URLSessionDownloadTask, didWriteData: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        progress(totalBytesWritten)
    }

    func urlSession(_ s: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        let status = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else {
            continuation?.resume(throwing: CoreError(message: "The download failed (\(status))"))
            continuation = nil
            return
        }
        let kept = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let result = Result { try FileManager.default.moveItem(at: location, to: kept) }.map { kept }
        continuation?.resume(with: result)
        continuation = nil
    }

    func urlSession(_ s: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error { continuation?.resume(throwing: error) }
        continuation = nil
    }
}
