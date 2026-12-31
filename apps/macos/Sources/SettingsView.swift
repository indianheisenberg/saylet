import SwiftUI

struct SettingsView: View {
    @ObservedObject var dictation: Dictation
    @ObservedObject var settings: Settings
    @State private var trial = ""
    @State private var search = ""
    @State private var fnIsFree = SettingsView.fnDoesNothing()

    var body: some View {
        TabView {
            start.tabItem { Label("Start", systemImage: "mic") }
            languages.tabItem { Label("Languages", systemImage: "globe") }
            dictionary.tabItem { Label("Dictionary", systemImage: "character.book.closed") }
        }
        .frame(width: 520, height: 520)
    }

    // MARK: Start

    private var start: some View {
        Form {
            Section {
                step(dictation.micAllowed, "Microphone", "To hear you. Your voice never leaves this Mac.", "Allow", dictation.askForMicrophone)
                step(dictation.accessibilityAllowed, "Accessibility", "To notice the key and type into other apps.", "Allow", dictation.askForAccessibility)
                modelStep
            }
            Section {
                Picker("Hold to dictate", selection: $settings.hotKey) {
                    ForEach(HotKey.allCases) { Text($0.label).tag($0) }
                }
                .onChange(of: settings.hotKey) { _ in dictation.hotKeyChanged() }
                if settings.hotKey == .fn, !fnIsFree {
                    HStack {
                        Text("Set “Press 🌐 key to” to “Do Nothing” so the key doesn't also open emoji.").font(.callout).foregroundStyle(.secondary)
                        Spacer()
                        Button("Keyboard Settings") {
                            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension")!)
                        }
                    }
                }
                Text("Double-tap it, or press Space while holding, to talk hands-free. Esc cancels.").font(.callout).foregroundStyle(.secondary)
            }
            Section("Try it") {
                TextField("Try it", text: $trial, prompt: Text("Click here, hold the key, and say something"), axis: .vertical)
                    .labelsHidden().lineLimit(3...5)
            }
            Section {
                Toggle("Remove “um” and “uh”", isOn: $settings.removeFillers)
                Toggle("Play sounds", isOn: $settings.sounds)
                Toggle("Open at login", isOn: $settings.launchAtLogin)
            }
        }
        .formStyle(.grouped)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            fnIsFree = SettingsView.fnDoesNothing()
        }
    }

    private func step(_ done: Bool, _ title: String, _ why: String, _ button: String, _ action: @escaping () -> Void) -> some View {
        HStack {
            Image(systemName: done ? "checkmark.circle.fill" : "circle").foregroundStyle(done ? .green : .secondary)
                .accessibilityLabel(done ? "Done" : "To do")
            VStack(alignment: .leading) {
                Text(title)
                Text(why).font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            if !done { Button(button, action: action) }
        }
    }

    @ViewBuilder private var modelStep: some View {
        switch dictation.models {
        case .ready: step(true, "Language", names, "", {})
        case .loading: step(false, "Language", "Getting ready…", "Retry", dictation.loadModels)
        case .downloading(let p):
            VStack(alignment: .leading) {
                Text("Downloading \(names)")
                ProgressView(value: min(1, p))
            }
        case .failed(let why): step(false, "Language", why, "Retry", dictation.loadModels)
        }
    }

    private var names: String {
        settings.languages.compactMap { c in Core.languages.first { $0.code == c }?.name }.joined(separator: ", ")
    }

    private static func fnDoesNothing() -> Bool {
        UserDefaults(suiteName: "com.apple.HIToolbox")?.object(forKey: "AppleFnUsageType") as? Int == 0
    }

    // MARK: Languages

    private var languages: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Choose only the languages you speak. With several, Saylet detects which one you're speaking each time, and one alone is the most reliable. Each needs a download of about 35 MB once.")
                .font(.callout).foregroundStyle(.secondary)
            TextField("Search", text: $search).textFieldStyle(.roundedBorder)
            List(Core.languages.filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) }) { l in
                Toggle(l.name, isOn: Binding(
                    get: { settings.languages.contains(l.code) },
                    set: { on in
                        var now = settings.languages.filter { $0 != l.code }
                        if on { now.append(l.code) }
                        guard !now.isEmpty else { return }
                        settings.languages = now
                        dictation.loadModels()
                    }))
            }
            modelStep
        }
        .padding()
    }

    // MARK: Dictionary

    private var dictionary: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("One entry per line. Write a name to help Saylet recognize it, or “heard => written” to replace something.\nExample: my email => me@example.com")
                .font(.callout).foregroundStyle(.secondary)
            TextEditor(text: $settings.dictionary).font(.body.monospaced())
                .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(.separator))
                .accessibilityLabel("Dictionary")
        }
        .padding()
    }
}
