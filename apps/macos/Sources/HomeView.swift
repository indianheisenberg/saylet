import SwiftUI

struct HomeView: View {
    @ObservedObject var dictation: Dictation
    @ObservedObject var settings: Settings
    @State private var searching = false
    @FocusState private var searchFocused: Bool

    var body: some View {
        PageView(title: greeting) {
            HStack(alignment: .top, spacing: 20) {
                VStack(alignment: .leading, spacing: 24) {
                    if !dictation.isReady { SetupCard(dictation: dictation, settings: settings) }
                    OtherAppCard(others: dictation.others, dictation: dictation, settings: settings)
                    if !settings.bannerClosed { banner }
                    history
                }
                counts.frame(width: 190)
            }
        }
    }

    private var greeting: String {
        let name = NSFullUserName().split(separator: " ").first.map(String.init) ?? ""
        return name.isEmpty ? "Welcome" : "Welcome, \(name)"
    }

    private var banner: some View {
        HStack {
            VStack(alignment: .leading, spacing: 8) {
                (Text("Say it, and it's ") + Text("written").italic()).font(Theme.serif(30))
                Text("Hold \(settings.hotKey.label) in any app, speak, and let go.\nDouble-tap it to keep listening.").font(Theme.font(14)).opacity(0.85)
            }
            Spacer()
            Mark(height: 72, bars: .white).opacity(0.9).padding(.trailing, 20)
        }
        .foregroundStyle(.white)
        .padding(24)
        .background(RoundedRectangle(cornerRadius: 16).fill(.black))
        .overlay(alignment: .topTrailing) {
            Button { settings.bannerClosed = true } label: { Image(systemName: "xmark").foregroundStyle(.white).frame(width: 28, height: 28).contentShape(Rectangle()) }
                .buttonStyle(.plain).padding(8).accessibilityLabel("Close")
        }
    }

    private var counts: some View {
        VStack(alignment: .leading, spacing: 12) {
            count(dictation.stats.words, "total words")
            count(dictation.stats.wpm, "wpm")
            count(dictation.stats.streak, "day streak")
        }
        .padding(20).frame(maxWidth: .infinity, alignment: .leading).card()
    }

    private func count(_ n: Int, _ what: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(n < 10_000 ? "\(n)" : n.formatted(.number.notation(.compactName).precision(.significantDigits(3)))).font(Theme.serif(28))
            Text(what).font(Theme.font(14))
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: History

    private var days: [(day: Date, entries: [Entry])] {
        Dictionary(grouping: dictation.entries) { Calendar.current.startOfDay(for: $0.date) }
            .map { ($0.key, $0.value) }.sorted { $0.0 > $1.0 }
    }

    @ViewBuilder private var history: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                heading(days.first.map { name($0.day) } ?? "History")
                Spacer()
                if searching {
                    TextField("Search", text: $dictation.query).textFieldStyle(.roundedBorder).frame(width: 180).focused($searchFocused)
                }
                Button {
                    searching.toggle()
                    searchFocused = searching
                    if !searching { dictation.query = "" }
                } label: { Image(systemName: searching ? "xmark" : "magnifyingglass").foregroundStyle(Theme.faint).frame(width: 28, height: 28).contentShape(Rectangle()) }
                    .buttonStyle(.plain).accessibilityLabel(searching ? "Close search" : "Search history")
            }
            if days.isEmpty {
                Text(empty).foregroundStyle(Theme.faint).padding(20).frame(maxWidth: .infinity, alignment: .leading).card(Theme.panel)
            }
            ForEach(Array(days.enumerated()), id: \.element.day) { i, d in
                if i > 0 { heading(name(d.day)).padding(.top, 14) }
                LazyVStack(spacing: 0) {
                    ForEach(d.entries) { e in
                        if e != d.entries.first { Rectangle().fill(Theme.line).frame(height: 1) }
                        EntryRow(entry: e) { dictation.delete(e) }
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 14)).card(.clear)
            }
            if dictation.hasMore { Button("Show more") { dictation.showMore() }.buttonStyle(QuietButton()) }
        }
    }

    private var empty: String {
        if !dictation.query.isEmpty { return "Nothing found." }
        return settings.saveHistory ? "What you dictate appears here. It stays on this Mac." : "Saving history is turned off in Settings."
    }

    private func heading(_ s: String) -> some View {
        Text(s.uppercased()).font(Theme.font(12, .semibold)).kerning(0.6).foregroundStyle(Theme.faint).accessibilityAddTraits(.isHeader)
    }

    private func name(_ day: Date) -> String {
        if Calendar.current.isDateInToday(day) { return "Today" }
        if Calendar.current.isDateInYesterday(day) { return "Yesterday" }
        return day.formatted(date: .long, time: .omitted)
    }
}

private struct EntryRow: View {
    let entry: Entry
    let delete: () -> Void
    @State private var hover = false
    @State private var copied = false

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            Text(entry.date.formatted(date: .omitted, time: .shortened)).font(Theme.font(12)).foregroundStyle(Theme.faint)
                .frame(width: 62, alignment: .leading).padding(.top, 2)
            Text(entry.text).lineSpacing(3).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 2) {
                Button(action: copy) { icon(copied ? "checkmark" : "doc.on.doc") }.buttonStyle(.plain).help("Copy").accessibilityLabel("Copy")
                Menu {
                    if !entry.app.isEmpty { Text("Typed in \(entry.app)") }
                    Button("Delete", role: .destructive, action: delete)
                } label: { icon("ellipsis") }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).frame(width: 28).accessibilityLabel("More")
            }
            .opacity(hover ? 1 : 0)
        }
        .padding(.horizontal, 16).padding(.vertical, 13)
        .background(hover ? Theme.card : .clear)
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .contextMenu {
            Button("Copy", action: copy)
            Button("Delete", role: .destructive, action: delete)
        }
    }

    private func icon(_ name: String) -> some View { Image(systemName: name).frame(width: 28, height: 24).contentShape(Rectangle()) }

    private func copy() {
        Inserter.copy(entry.text)
        copied = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copied = false }
    }
}

/// What is left to do before the first dictation.
struct SetupCard: View {
    @ObservedObject var dictation: Dictation
    @ObservedObject var settings: Settings

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Set up Saylet").font(Theme.font(16, .semibold))
            step(dictation.micAllowed, "Microphone", "To hear you. Your voice never leaves this Mac.", dictation.askForMicrophone)
            step(dictation.accessibilityAllowed, "Accessibility", "To notice the key and type into other apps.", dictation.askForAccessibility)
            ModelStatus(dictation: dictation)
        }
        .padding(20).frame(maxWidth: .infinity, alignment: .leading).card(Theme.raised)
    }

    private func step(_ done: Bool, _ title: String, _ why: String, _ action: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            Image(systemName: done ? "checkmark.circle.fill" : "circle").font(.system(size: 18)).accessibilityLabel(done ? "Done" : "To do")
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(Theme.font(14, .medium))
                Text(why).font(Theme.font(13)).foregroundStyle(Theme.faint)
            }
            Spacer()
            if !done { Button("Allow", action: action).buttonStyle(AmberButton()) }
        }
    }
}

/// Shown while the models aren't ready.
struct ModelStatus: View {
    @ObservedObject var dictation: Dictation
    var body: some View {
        switch dictation.models {
        case .ready: EmptyView()
        case .loading:
            HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text("Getting your languages ready…")
            }
        case .downloading(let p):
            VStack(alignment: .leading, spacing: 6) {
                Text("Adding the language")
                ProgressView(value: min(1, p)).tint(Theme.amber)
            }
        case .failed(let why):
            HStack {
                Text(why)
                Spacer()
                Button("Try again") { dictation.loadModels() }.buttonStyle(AmberButton())
            }
        }
    }
}

/// Two dictation apps on one key both type.
private struct OtherAppCard: View {
    @ObservedObject var others: OtherApps
    @ObservedObject var dictation: Dictation
    @ObservedObject var settings: Settings

    var body: some View {
        if let name = others.name {
            VStack(alignment: .leading, spacing: 10) {
                Text("\(name) \(others.several ? "are" : "is") running too").font(Theme.font(16, .semibold)).accessibilityAddTraits(.isHeader)
                Text("If another app listens to the same key as Saylet, everything you say is typed twice. Quit \(name), or give Saylet another key. Closing a window isn't enough: such apps go on in the menu bar.")
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 10) {
                    Button("Quit \(name)") { others.quit() }.buttonStyle(AmberButton())
                    Picker("Saylet's key", selection: $settings.hotKey) { ForEach(HotKey.allCases) { Text($0.label).tag($0) } }
                        .fixedSize()
                        .onChange(of: settings.hotKey) { _ in dictation.hotKeyChanged() }
                }
            }
            .padding(16).frame(maxWidth: .infinity, alignment: .leading).card(Theme.raised)
        }
    }
}
