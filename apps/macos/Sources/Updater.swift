import AppKit

/// Looks for a new version on GitHub, and installs it when the user asks.
@MainActor
final class Updater: ObservableObject {
    enum State: Equatable { case idle, checking, upToDate, installing(Double), failed(String) }

    @Published private(set) var available: Update?
    @Published private(set) var state = State.idle

    static let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
    private static let latest = URL(string: "https://api.github.com/repos/indianheisenberg/saylet/releases/latest")!
    private static let asset = "Saylet-macos.zip"
    private let settings: Settings

    /// `sample`: made-up content, for `Screenshots`.
    init(settings: Settings, sample: Bool = false) {
        self.settings = settings
        if sample {
            let any = URL(string: "https://example.com")!
            available = Update(version: "0.2.0", notes: "Faster start.", url: any, signature: any, bytes: 1)
            return
        }
        Timer.scheduledTimer(withTimeInterval: 24 * 3600, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkQuietly() }
        }
        checkQuietly()
    }

    private func checkQuietly() {
        if settings.checkForUpdates { Task { await check(quietly: true) } }
    }

    func check(quietly: Bool = false) async {
        if case .installing = state { return }
        if !quietly { state = .checking }
        do {
            let (data, response) = try await URLSession(configuration: .ephemeral).data(from: Self.latest)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            // 404: there is no release yet
            guard status == 200 || status == 404 else { throw CoreError(message: "GitHub didn't answer (\(status))") }
            available = status == 404 ? nil : try Core.findUpdate(in: String(decoding: data, as: UTF8.self), asset: Self.asset, current: Self.version)
            if !quietly { state = available == nil ? .upToDate : .idle }
        } catch {
            if !quietly { state = .failed(error.localizedDescription) }
        }
    }

    func install() {
        guard let update = available else { return }
        if case .installing = state { return }
        state = .installing(0)
        Task {
            do {
                let app = Bundle.main.bundleURL
                guard app.pathExtension == "app", !app.path.contains("/AppTranslocation/"), FileManager.default.isWritableFile(atPath: app.deletingLastPathComponent().path) else {
                    throw CoreError(message: "Move Saylet to the Applications folder first, then open it from there")
                }
                let (signature, _) = try await URLSession(configuration: .ephemeral).data(from: update.signature)
                let zip = try await Downloader.fetch(update.url) { bytes in
                    Task { @MainActor in
                        if case .installing = self.state { self.state = .installing(Double(bytes) / Double(max(1, update.bytes))) }
                    }
                }
                defer { try? FileManager.default.removeItem(at: zip) }
                try await Task.detached { try Self.replace(app, with: zip, signature: String(decoding: signature, as: UTF8.self), version: update.version) }.value
                relaunch(app)
            } catch {
                state = .failed(error.localizedDescription)
            }
        }
    }

    nonisolated private static func replace(_ app: URL, with zip: URL, signature: String, version: String) throws {
        try Core.verifyUpdate(zip, signature: signature)
        let fm = FileManager.default
        // beside the app, so that the exchange is a rename on the same disk
        let folder = try fm.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: app, create: true)
        defer { try? fm.removeItem(at: folder) }
        let unzip = Process()
        unzip.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        unzip.arguments = ["-x", "-k", zip.path, folder.path]
        try unzip.run()
        unzip.waitUntilExit()
        let new = folder.appendingPathComponent("Saylet.app")
        guard unzip.terminationStatus == 0, let info = Bundle(url: new)?.infoDictionary,
              info["CFBundleIdentifier"] as? String == Bundle.main.bundleIdentifier, info["CFBundleShortVersionString"] as? String == version
        else { throw CoreError(message: "The update is damaged, so it wasn't installed") }
        _ = try fm.replaceItemAt(app, withItemAt: new)
    }

    private func relaunch(_ app: URL) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "while kill -0 \"$1\" 2>/dev/null; do sleep 0.2; done; open \"$2\"", "sh", String(getpid()), app.path]
        try? p.run()
        NSApp.terminate(nil)
    }
}
