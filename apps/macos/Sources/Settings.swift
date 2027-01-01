import Foundation
import ServiceManagement

enum HotKey: String, CaseIterable, Identifiable {
    case fn, rightOption, rightCommand, rightControl
    var id: String { rawValue }

    var label: String {
        switch self {
        case .fn: return "Fn (🌐)"
        case .rightOption: return "Right Option (⌥)"
        case .rightCommand: return "Right Command (⌘)"
        case .rightControl: return "Right Control (⌃)"
        }
    }

    var keyCode: Int64 {
        switch self {
        case .fn: return 63
        case .rightOption: return 61
        case .rightCommand: return 54
        case .rightControl: return 62
        }
    }

    /// The device-dependent bit that is set while this very key (not its left twin) is down.
    var mask: UInt64 {
        switch self {
        case .fn: return 0x800000
        case .rightOption: return 0x40
        case .rightCommand: return 0x10
        case .rightControl: return 0x2000
        }
    }
}

/// A word to recognize (`to` is empty), a correction, or a snippet.
struct Phrase: Codable, Identifiable, Equatable {
    var id = UUID()
    var from: String
    var to: String

    /// The core's format: one line each.
    var line: String {
        let from = from.replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "=>", with: " ").trimmingCharacters(in: .whitespaces)
        guard !from.isEmpty else { return "" }
        return to.isEmpty ? from : "\(from) => \(to.replacingOccurrences(of: "\n", with: "\\n"))"
    }
}

@MainActor
final class Settings: ObservableObject {
    private let d = UserDefaults.standard

    @Published var hotKey: HotKey { didSet { d.set(hotKey.rawValue, forKey: "hotKey") } }
    @Published var languages: [String] { didSet { d.set(languages, forKey: "languages") } }
    @Published var words: [Phrase] { didSet { store(words, "words") } }
    @Published var snippets: [Phrase] { didSet { store(snippets, "snippets") } }
    @Published var latinHindi: Bool { didSet { d.set(latinHindi, forKey: "latinHindi") } }
    @Published var largeModel: Bool { didSet { d.set(largeModel, forKey: "largeModel") } }
    @Published var saveHistory: Bool { didSet { d.set(saveHistory, forKey: "saveHistory") } }
    @Published var checkForUpdates: Bool { didSet { d.set(checkForUpdates, forKey: "checkForUpdates") } }
    @Published var bannerClosed: Bool { didSet { d.set(bannerClosed, forKey: "bannerClosed") } }
    @Published var removeFillers: Bool { didSet { d.set(removeFillers, forKey: "removeFillers") } }
    @Published var sounds: Bool { didSet { d.set(sounds, forKey: "sounds") } }
    @Published var showInDock: Bool { didSet { d.set(showInDock, forKey: "showInDock") } }
    @Published var launchAtLogin: Bool {
        didSet {
            guard launchAtLogin != oldValue else { return }
            do {
                if launchAtLogin { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            } catch {
                NSLog("Launch at login: \(error)")
            }
        }
    }

    /// What the core takes as its dictionary.
    var dictionary: String { (words + snippets).map(\.line).filter { !$0.isEmpty }.joined(separator: "\n") }

    private func store(_ list: [Phrase], _ key: String) { d.set(try? JSONEncoder().encode(list), forKey: key) }

    init() {
        let d = UserDefaults.standard
        func load(_ key: String) -> [Phrase] { d.data(forKey: key).flatMap { try? JSONDecoder().decode([Phrase].self, from: $0) } ?? [] }
        d.register(defaults: ["removeFillers": true, "sounds": true, "latinHindi": true, "saveHistory": true, "showInDock": true, "checkForUpdates": true])
        hotKey = HotKey(rawValue: d.string(forKey: "hotKey") ?? "") ?? .fn
        let known = Set(Core.languages.map(\.code))
        let saved = (d.stringArray(forKey: "languages") ?? []).filter(known.contains)
        languages = saved.isEmpty ? ["en"] : saved
        words = load("words")
        snippets = load("snippets")
        latinHindi = d.bool(forKey: "latinHindi")
        largeModel = d.bool(forKey: "largeModel")
        saveHistory = d.bool(forKey: "saveHistory")
        checkForUpdates = d.bool(forKey: "checkForUpdates")
        bannerClosed = d.bool(forKey: "bannerClosed")
        removeFillers = d.bool(forKey: "removeFillers")
        showInDock = d.bool(forKey: "showInDock")
        sounds = d.bool(forKey: "sounds")
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }
}
