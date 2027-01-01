import SwiftUI

struct DictionaryView: View {
    @ObservedObject var settings: Settings
    @State private var word = ""
    @State private var written = ""

    var body: some View {
        PageView(title: "Dictionary", subtitle: "Add names and terms so Saylet recognizes them. If it keeps hearing something wrong, also say how it should be written.") {
            HStack(spacing: 10) {
                TextField("Word or name", text: $word).onSubmit(add)
                TextField("Write it as (optional)", text: $written).onSubmit(add)
                Button("Add", action: add).buttonStyle(AmberButton()).disabled(word.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .textFieldStyle(.roundedBorder).controlSize(.large)
            PhraseList(phrases: $settings.words, empty: "No words yet.")
        }
    }

    private func add() {
        let from = word.trimmingCharacters(in: .whitespaces)
        guard !from.isEmpty else { return }
        settings.words.removeAll { $0.from.lowercased() == from.lowercased() }
        settings.words.insert(Phrase(from: from, to: written.trimmingCharacters(in: .whitespaces)), at: 0)
        (word, written) = ("", "")
    }
}

struct SnippetsView: View {
    @ObservedObject var settings: Settings
    @State private var phrase = ""
    @State private var text = ""

    var body: some View {
        PageView(title: "Snippets", subtitle: "Say a short phrase, and Saylet types the whole text. For example, “my address” for your full address.") {
            VStack(alignment: .leading, spacing: 10) {
                TextField("When I say", text: $phrase)
                TextField("Type this", text: $text, axis: .vertical).lineLimit(3...8)
                Button("Add", action: add).buttonStyle(AmberButton())
                    .disabled(phrase.trimmingCharacters(in: .whitespaces).isEmpty || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .textFieldStyle(.roundedBorder).controlSize(.large)
            PhraseList(phrases: $settings.snippets, empty: "No snippets yet.")
        }
    }

    private func add() {
        let from = phrase.trimmingCharacters(in: .whitespaces)
        settings.snippets.removeAll { $0.from.lowercased() == from.lowercased() }
        settings.snippets.insert(Phrase(from: from, to: text.trimmingCharacters(in: .whitespacesAndNewlines)), at: 0)
        (phrase, text) = ("", "")
    }
}

private struct PhraseList: View {
    @Binding var phrases: [Phrase]
    let empty: String

    var body: some View {
        VStack(spacing: 0) {
            if phrases.isEmpty { Text(empty).foregroundStyle(Theme.faint).padding(18).frame(maxWidth: .infinity, alignment: .leading) }
            ForEach(phrases) { p in
                if p != phrases.first { Rectangle().fill(Theme.line).frame(height: 1) }
                HStack(alignment: .top, spacing: 16) {
                    Text(p.from).font(Theme.font(14, .medium)).frame(width: p.to.isEmpty ? nil : 180, alignment: .leading)
                    if !p.to.isEmpty { Text(p.to).foregroundStyle(Theme.faint).lineLimit(4) }
                    Spacer()
                    Button { phrases.removeAll { $0.id == p.id } } label: { Image(systemName: "trash").frame(width: 28, height: 20).contentShape(Rectangle()) }
                        .buttonStyle(.plain).foregroundStyle(Theme.faint).accessibilityLabel("Delete \(p.from)")
                }
                .padding(.horizontal, 16).padding(.vertical, 12)
            }
        }
        .card(.clear)
    }
}

struct LanguagesView: View {
    @ObservedObject var dictation: Dictation
    @ObservedObject var settings: Settings
    @State private var search = ""

    var body: some View {
        PageView(title: "Languages", subtitle: "Turn on only what you speak. With several, Saylet detects which one you're using each time.") {
            if dictation.models != .ready { ModelStatus(dictation: dictation).padding(16).frame(maxWidth: .infinity, alignment: .leading).card(Theme.raised) }
            list(Core.languages.filter { mine($0) })
            Toggle("Write Hindi and Marathi in English letters", isOn: $settings.latinHindi).toggleStyle(.switch).tint(Theme.amber)
            LargeModelCard(dictation: dictation)
            HStack {
                Text("Add a language").font(Theme.font(16, .semibold)).accessibilityAddTraits(.isHeader)
                Spacer()
                TextField("Search", text: $search).textFieldStyle(.roundedBorder).frame(width: 200)
            }
            Text("Each is downloaded once, about 35 MB, and then works offline.").foregroundStyle(Theme.faint)
            list(Core.languages.filter { !mine($0) && (search.isEmpty || $0.name.localizedCaseInsensitiveContains(search)) })
        }
    }

    private func mine(_ l: Language) -> Bool { l.built_in || settings.languages.contains(l.code) }

    private func list(_ languages: [Language]) -> some View {
        LazyVStack(spacing: 0) {
            ForEach(languages) { l in
                if l != languages.first { Rectangle().fill(Theme.line).frame(height: 1) }
                HStack {
                    Text(l.name)
                    Spacer()
                    if mine(l) {
                        Toggle(l.name, isOn: Binding(get: { settings.languages.contains(l.code) }, set: { set(l, $0) }))
                            .labelsHidden().toggleStyle(.switch).tint(Theme.amber)
                            .disabled(settings.languages == [l.code]) // one has to stay
                    } else {
                        Button("Add") { set(l, true) }.buttonStyle(QuietButton()).accessibilityLabel("Add \(l.name)")
                    }
                }
                .padding(.horizontal, 16).padding(.vertical, 9)
            }
        }
        .card(.clear)
    }

    private func set(_ l: Language, _ on: Bool) {
        var now = settings.languages.filter { $0 != l.code }
        if on { now.append(l.code) }
        guard !now.isEmpty else { return }
        settings.languages = now
        dictation.loadModels()
    }
}

/// The optional larger model.
private struct LargeModelCard: View {
    @ObservedObject var dictation: Dictation
    @State private var asking = false

    private var size: String { ByteCountFormatter.string(fromByteCount: dictation.largeBytes, countStyle: .file) }

    var body: some View {
        if dictation.large != .unavailable {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Mixed Hindi and English").font(Theme.font(16, .semibold)).accessibilityAddTraits(.isHeader)
                    Spacer()
                    control
                }
                Text("A larger model for sentences that mix both languages, like “Kal ki meeting postpone kar do”. It writes in English letters and works offline.")
                    .fixedSize(horizontal: false, vertical: true)
                Label("It can make Saylet slow: text may take several seconds to appear, and it uses about 1 GB of memory while it's on.", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(Theme.faint).fixedSize(horizontal: false, vertical: true)
                if case .downloading(let part) = dictation.large { ProgressView(value: min(1, part)).tint(Theme.amber) }
                if case .failed(let why) = dictation.large { Text(why).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
            }
            .padding(16).frame(maxWidth: .infinity, alignment: .leading).card(Theme.raised)
            .confirmationDialog("Add the larger model?", isPresented: $asking) {
                Button("Download \(size)") { dictation.setLarge(true) }
            } message: {
                Text("Every dictation in Hindi or English will use it, and will be slower. You can turn it off at any time.")
            }
        }
    }

    @ViewBuilder private var control: some View {
        switch dictation.large {
        case .unavailable: EmptyView()
        case .notAdded: Button("Add (\(size))") { asking = true }.buttonStyle(QuietButton())
        case .downloading(let part):
            Text("\(Int(part * 100))%").foregroundStyle(Theme.faint).monospacedDigit()
            Button("Cancel") { dictation.setLarge(false) }.buttonStyle(QuietButton())
        case .loading: ProgressView().controlSize(.small)
        case .failed:
            Button("Try again") { dictation.setLarge(true) }.buttonStyle(QuietButton())
            Button("Cancel") { dictation.setLarge(false) }.buttonStyle(QuietButton())
        case .on, .off:
            Button("Remove") { dictation.removeLarge() }.buttonStyle(QuietButton())
            Toggle("Use the larger model", isOn: Binding(get: { dictation.large == .on }, set: { dictation.setLarge($0) }))
                .labelsHidden().toggleStyle(.switch).tint(Theme.amber)
        }
    }
}

struct SettingsView: View {
    @ObservedObject var dictation: Dictation
    @ObservedObject var settings: Settings
    @ObservedObject var updater: Updater
    @State private var fnIsFree = SettingsView.fnDoesNothing()
    @State private var asking = false

    var body: some View {
        PageView(title: "Settings") {
            group("Dictating") {
                row("Hold to talk", "Double-tap to keep listening, or press Space while holding. Esc cancels.") {
                    Picker("Hold to talk", selection: $settings.hotKey) { ForEach(HotKey.allCases) { Text($0.label).tag($0) } }
                        .labelsHidden().frame(width: 190)
                        .onChange(of: settings.hotKey) { _ in dictation.hotKeyChanged() }
                }
                if settings.hotKey == .fn, !fnIsFree {
                    row("Keep the 🌐 key for Saylet", "In Keyboard settings, set “Press 🌐 key to” to “Do Nothing”, so it doesn't also open emoji.") {
                        Button("Open") { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension")!) }.buttonStyle(QuietButton())
                    }
                }
                toggle("Remove “um” and “uh”", "", $settings.removeFillers)
                toggle("Play sounds", "", $settings.sounds)
                toggle("Open at login", "", $settings.launchAtLogin)
                toggle("Show in the Dock", "Saylet is always in the menu bar.", $settings.showInDock)
            }
            group("Privacy") {
                Text("Your speech is recognized on this Mac. Audio is never saved, and nothing you say is sent anywhere. Saylet goes online only to look for updates and to fetch what you ask for.")
                    .foregroundStyle(Theme.faint).fixedSize(horizontal: false, vertical: true)
                toggle("Save history on this Mac", "Text only. It's kept until you delete it.", $settings.saveHistory)
                row("Delete history", "") {
                    Button("Delete all…") { asking = true }.buttonStyle(QuietButton())
                        .confirmationDialog("Delete all past dictations?", isPresented: $asking) {
                            Button("Delete all", role: .destructive) { dictation.deleteHistory() }
                        } message: { Text("This can't be undone.") }
                }
            }
            group("Updates") {
                row("Saylet \(Updater.version)", status) {
                    if updater.available == nil {
                        Button("Check now") { Task { await updater.check() } }.buttonStyle(QuietButton()).disabled(updater.state == .checking)
                    } else {
                        UpdateProgress(updater: updater).frame(maxWidth: 200)
                    }
                }
                if let notes = updater.available?.notes, !notes.isEmpty { Text(notes).foregroundStyle(Theme.faint) }
                toggle("Look for updates automatically", "Saylet asks before it installs one.", $settings.checkForUpdates)
            }
            group("About") {
                Text("Free and open source, under the Apache 2.0 license. Speech recognition by TinyASR. Not affiliated with Telegram.").foregroundStyle(Theme.faint)
                Link("Source code on GitHub", destination: URL(string: "https://github.com/indianheisenberg/saylet")!).foregroundStyle(Theme.accent)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in fnIsFree = Self.fnDoesNothing() }
    }

    private var status: String {
        if let u = updater.available { return "Version \(u.version) is available" }
        switch updater.state {
        case .checking: return "Checking…"
        case .upToDate: return "This is the newest version"
        case .failed(let why): return why
        default: return ""
        }
    }

    private func group<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(Theme.font(16, .semibold)).accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 14, content: content).padding(18).frame(maxWidth: .infinity, alignment: .leading).card()
        }
    }

    private func row<C: View>(_ title: String, _ detail: String, @ViewBuilder _ control: () -> C) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(Theme.font(14, .medium))
                if !detail.isEmpty { Text(detail).font(Theme.font(13)).foregroundStyle(Theme.faint).fixedSize(horizontal: false, vertical: true) }
            }
            Spacer(minLength: 16)
            control()
        }
    }

    private func toggle(_ title: String, _ detail: String, _ on: Binding<Bool>) -> some View {
        row(title, detail) { Toggle(title, isOn: on).labelsHidden().toggleStyle(.switch).tint(Theme.amber) }
    }

    private static func fnDoesNothing() -> Bool {
        UserDefaults(suiteName: "com.apple.HIToolbox")?.object(forKey: "AppleFnUsageType") as? Int == 0
    }
}
