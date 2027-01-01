import AppKit

/// Other dictation apps that are running. Many listen to Fn too, also while they have no window open, and then both
/// apps type what was said.
@MainActor
final class OtherApps: ObservableObject {
    private static let names = [
        "wispr flow", "freeflow", "free flow", "superwhisper", "aqua voice", "voiceink", "willow", "willow voice", "handy",
        "typeless", "macwhisper", "spokenly", "voicetypr", "monologue", "whispering", "openwhispr", "superwhisper beta",
    ]

    @Published private(set) var running: [NSRunningApplication] = []
    private var watching: NSKeyValueObservation?

    /// "FreeFlow", or "FreeFlow and Wispr Flow".
    var name: String? {
        let all = Set(running.compactMap(\.localizedName)).sorted()
        return all.isEmpty ? nil : all.formatted(.list(type: .and).locale(Locale(identifier: "en")))
    }
    var several: Bool { Set(running.compactMap(\.localizedName)).count > 1 }

    init(watch: Bool = true) {
        guard watch else { return }
        // The notices that an app launched or ended aren't sent for menu bar apps, which most of these are. This list
        // does change for them.
        watching = NSWorkspace.shared.observe(\.runningApplications, options: [.initial]) { [weak self] _, _ in
            DispatchQueue.main.async { self?.look() }
        }
    }

    private func look() {
        // its helpers have the same name and more, and aren't to be quit one by one
        let now = NSWorkspace.shared.runningApplications.filter {
            !$0.isTerminated && $0.activationPolicy != .prohibited && Self.names.contains(($0.localizedName ?? "").lowercased())
        }
        if now != running { running = now }
    }

    /// Asks it to quit, as its own menu would.
    func quit() {
        running.forEach { $0.terminate() }
    }
}
