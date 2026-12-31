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

@MainActor
final class Settings: ObservableObject {
    private let d = UserDefaults.standard

    @Published var hotKey: HotKey { didSet { d.set(hotKey.rawValue, forKey: "hotKey") } }
    @Published var languages: [String] { didSet { d.set(languages, forKey: "languages") } }
    @Published var dictionary: String { didSet { d.set(dictionary, forKey: "dictionary") } }
    @Published var removeFillers: Bool { didSet { d.set(removeFillers, forKey: "removeFillers") } }
    @Published var sounds: Bool { didSet { d.set(sounds, forKey: "sounds") } }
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

    init() {
        d.register(defaults: ["removeFillers": true, "sounds": true])
        hotKey = HotKey(rawValue: d.string(forKey: "hotKey") ?? "") ?? .fn
        let known = Set(Core.languages.map(\.code))
        let saved = (d.stringArray(forKey: "languages") ?? []).filter(known.contains)
        languages = saved.isEmpty ? ["en"] : saved
        dictionary = d.string(forKey: "dictionary") ?? ""
        removeFillers = d.bool(forKey: "removeFillers")
        sounds = d.bool(forKey: "sounds")
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }
}
