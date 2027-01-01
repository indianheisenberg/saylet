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
    private var watching: [NSObjectProtocol] = []

    var name: String? { running.first?.localizedName }

    init(watch: Bool = true) {
        guard watch else { return }
        look()
        for n in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            watching.append(NSWorkspace.shared.notificationCenter.addObserver(forName: n, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.look() }
            })
        }
    }

    private func look() {
        // its helpers have the same name and more, and aren't to be quit one by one
        running = NSWorkspace.shared.runningApplications.filter {
            !$0.isTerminated && $0.activationPolicy != .prohibited && Self.names.contains(($0.localizedName ?? "").lowercased())
        }
    }

    /// Asks it to quit, as its own menu would.
    func quit() {
        running.forEach { $0.terminate() }
    }
}
