import AppKit
import AVFoundation

/// Ties the parts together: key, microphone, models, text.
@MainActor
final class Dictation: ObservableObject {
    enum Models: Equatable { case loading, downloading(Double), ready, failed(String) }

    @Published private(set) var models = Models.loading
    @Published private(set) var recent: [String] = []
    @Published private(set) var micAllowed = false
    @Published private(set) var accessibilityAllowed = false
    @Published private(set) var isRecording = false

    let settings: Settings
    private let core = Core()
    private let work = DispatchQueue(label: "app.saylet.engine", qos: .userInteractive)
    private let recorder = Recorder()
    private let overlay = Overlay()
    private let keys = KeyMonitor()
    private var loadTask: Task<Void, Never>?
    private var limit: DispatchWorkItem?
    private var starting: DispatchWorkItem?

    init(settings: Settings) {
        self.settings = settings
        recorder.onLevel = { [weak self] in self?.overlay.model.push($0) }
        keys.hotKey = settings.hotKey
        keys.onAction = { [weak self] in self?.act($0) }
        refreshPermissions()
        // macOS has no notice for a permission that was just given
        Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshPermissions() }
        }
        loadModels()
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

    private func run<T: Sendable>(_ body: @escaping @Sendable (Core) throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { c in
            work.async { [core] in c.resume(with: Result { try body(core) }) }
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
        guard micAllowed else { return refuse("Saylet needs the microphone. Open Saylet's settings to allow it.") }
        switch models {
        case .ready: break
        case .failed(let why): return refuse(why)
        default: return refuse("Still getting the language ready, one moment")
        }
        isRecording = true
        recorder.start { [weak self] in self?.refuse($0) }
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
        recorder.stop(tail: 0) { _ in }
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
        recorder.stop(tail: 0) { _ in }
        overlay.show(.hidden)
    }

    private func finish() {
        guard isRecording else { return }
        ended()
        overlay.show(.working)
        recorder.stop { [weak self] pcm in
            guard let self else { return }
            let (langs, dictionary, fillers) = (self.settings.languages, self.settings.dictionary, self.settings.removeFillers)
            Task {
                do {
                    let text = try await self.run { try $0.transcribe(pcm, langs: langs, dictionary: dictionary, removeFillers: fillers) }
                    self.deliver(text)
                } catch {
                    if !self.isRecording { self.overlay.show(.message(error.localizedDescription)) }
                }
            }
        }
    }

    private func deliver(_ text: String) {
        // the next dictation may have begun already: its pill stays
        if !isRecording { overlay.show(text.isEmpty ? .message("Didn't catch that") : .hidden) }
        guard !text.isEmpty else { return }
        recent.insert(text, at: 0)
        if recent.count > 10 { recent.removeLast() }
        Inserter.insert(text, untouched: !keys.userActed)
        keys.userActed = false
        play("Pop")
    }

    private func play(_ name: String) {
        guard settings.sounds, let sound = NSSound(named: name) else { return }
        sound.volume = 0.25
        sound.play()
    }
}

/// A download with progress.
private final class Downloader: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let progress: @Sendable (Int64) -> Void
    private var continuation: CheckedContinuation<URL, Error>?

    private init(_ progress: @escaping @Sendable (Int64) -> Void) { self.progress = progress }

    static func fetch(_ url: URL, progress: @escaping @Sendable (Int64) -> Void) async throws -> URL {
        let d = Downloader(progress)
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
            continuation?.resume(throwing: CoreError(message: "The language download failed (\(status))"))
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
