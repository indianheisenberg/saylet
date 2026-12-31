import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @State private var fillers = true
    @State private var keep = true
    @State private var minutes = 5
    @State private var deleting = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    NavigationLink { LanguagesView() } label: {
                        LabeledContent("Languages", value: model.languages.map(\.name).joined(separator: ", "))
                    }
                    Toggle("Remove “um” and “uh”", isOn: $fillers)
                }
                Section {
                    Toggle("Save dictations", isOn: $keep)
                    Button("Delete all dictations", role: .destructive) { deleting = true }.disabled(model.entries.isEmpty)
                } header: { Text("History") } footer: { Text("Text only, on this iPhone only, until you delete it. It isn't part of iCloud backups.") }
                Section {
                    Picker("Keep the microphone ready", selection: $minutes) {
                        Text("Off").tag(0)
                        ForEach([1, 5, 15, 60], id: \.self) { Text($0 == 60 ? "1 hour" : "\($0) min").tag($0) }
                    }
                } header: { Text("When the app has to record") } footer: {
                    Text("Saylet normally records inside the keyboard, and the microphone is on only while you talk. If iOS doesn't allow that, this app records instead. It can then stay ready, so that you don't have to come here each time. The orange dot shows while it does, and nothing is recorded in between.")
                }
                Section {
                    Text("Your voice becomes text on this iPhone. Audio is never saved. What you say, your history, dictionary and snippets are never sent anywhere. There is no account, and nothing counts or watches what you do. Saylet goes online only when you add a language.")
                } header: { Text("Privacy") }
                Section {
                    NavigationLink("Diagnostics") { DiagnosticsView() }
                    NavigationLink("Licenses") { LicensesView() }
                    Link("Source code", destination: URL(string: "https://github.com/indianheisenberg/saylet")!)
                    LabeledContent("Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")
                } header: { Text("About") }
            }
            .paperList().navigationTitle("Settings")
            .confirmationDialog("Delete all dictations?", isPresented: $deleting, titleVisibility: .visible) {
                Button("Delete all", role: .destructive) { model.deleteAll() }
            } message: { Text("This can't be undone.") }
        }
        .onAppear {
            let p = model.preferences
            (fillers, keep, minutes) = (p.removeFillers, p.saveHistory, p.readyMinutes)
        }
        .onChange(of: fillers) { _, v in model.preferences.removeFillers = v }
        .onChange(of: keep) { _, v in model.preferences.saveHistory = v }
        .onChange(of: minutes) { _, v in model.preferences.readyMinutes = v }
    }
}

struct LanguagesView: View {
    @EnvironmentObject private var model: AppModel
    @State private var search = ""
    @State private var latin = true

    var body: some View {
        List {
            Section {
                ForEach(model.languages) { l in
                    HStack {
                        Text(l.name)
                        Spacer()
                        if model.languages.count > 1 {
                            Button("Remove") { model.remove(l) }.font(.text(14)).foregroundStyle(Color.quiet).buttonStyle(.borderless)
                        }
                    }
                }
            } header: { Text("You speak") } footer: {
                Text("Keep only the languages you use. With several, Saylet detects which one you speak in each dictation; with one, it is faster and makes fewer mistakes.")
            }
            if model.languages.contains(where: { $0.code == "hi" || $0.code == "mr" }) {
                Section {
                    Toggle("Write Hindi in English letters", isOn: $latin)
                } footer: { Text(latin ? "main theek hoon" : "मैं ठीक हूँ") }
            }
            Section {
                ForEach(others) { l in
                    HStack {
                        Text(l.name)
                        Spacer()
                        if let p = model.fetching[l.code] {
                            ProgressView(value: p).frame(width: 70)
                        } else {
                            Button("Add") { model.add(l) }.font(.text(14, .semibold)).foregroundStyle(Color.violet).buttonStyle(.borderless)
                                .accessibilityLabel("Add \(l.name)")
                        }
                    }
                }
            } header: { Text("Add a language") } footer: { Text("About 35 MB each, fetched once from GitHub.") }
        }
        .paperList().navigationTitle("Languages").searchable(text: $search)
        .onAppear { latin = model.preferences.latin }
        .onChange(of: latin) { _, v in model.preferences.latin = v }
    }

    private var others: [Language] {
        let mine = Set(model.languages)
        return Core.languages.filter { !mine.contains($0) && (search.isEmpty || $0.name.localizedCaseInsensitiveContains(search)) }
    }
}

/// How the last dictation went. For finding out why something is slow or fails on a certain iPhone.
private struct DiagnosticsView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        List {
            if let r = model.preferences.report {
                Section {
                    row("Recorded in", r.inKeyboard ? "the keyboard" : "the app")
                    if r.inKeyboard { row("Microphone ready after", "\(r.microphoneMs) ms") }
                    row("Spoken", String(format: "%.1f s", r.spokenSeconds))
                    row("Text ready after", "\(r.waitedMs) ms")
                    row("Memory used", "\(r.memoryMB) MB, at most \(r.memoryPeakMB) MB")
                    row("Memory left", "\(r.memoryLeftMB) MB")
                    if let p = r.problem { row("Problem", p) }
                } header: { Text("Last dictation, \(r.at.formatted(date: .omitted, time: .standard))") } footer: { Text("Contains nothing you said. It is only kept here.") }
            } else {
                Text("Dictate something first.").foregroundStyle(Color.quiet)
            }
            Section { row("iOS", UIDevice.current.systemVersion) }
        }
        .paperList().navigationTitle("Diagnostics")
    }

    private func row(_ name: String, _ value: String) -> some View { LabeledContent(name, value: value) }
}

private struct LicensesView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text("Saylet and the speech engine TinyASR are under the Apache License 2.0, below. The voice activity model Silero VAD is under the MIT License. The speech models were trained mainly on YODAS v3 (CC BY 3.0). The fonts Figtree and EB Garamond are under the SIL Open Font License. Saylet is an independent project, not made or endorsed by Telegram.")
                ForEach(["LICENSE", "Figtree-OFL", "EBGaramond-OFL"], id: \.self) { name in
                    if let u = Bundle.main.url(forResource: name, withExtension: "txt"), let t = try? String(contentsOf: u, encoding: .utf8) {
                        Text(t).font(.system(size: 11, design: .monospaced)).foregroundStyle(Color.quiet)
                    }
                }
            }
            .padding(20)
        }
        .background(Color.paper).navigationTitle("Licenses")
    }
}
