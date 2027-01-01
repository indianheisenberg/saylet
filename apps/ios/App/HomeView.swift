import SwiftUI

struct HomeView: View {
    @EnvironmentObject private var model: AppModel
    @State private var searching = false

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 20) {
                    header
                    if !model.isSetUp { SetupCard() }
                    if model.stats.words > 0 { stats }
                    if searching { searchField }
                    history
                }
                .padding(.horizontal, 18).padding(.bottom, 110)
            }
            .background(Color.paper)
            .scrollDismissesKeyboard(.interactively)
            .overlay(alignment: .bottom) { TalkPanel() }
            .toolbar(.hidden, for: .navigationBar)
            .refreshable { model.refresh() }
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("Saylet").font(.text(30, .semibold)).accessibilityAddTraits(.isHeader)
            Spacer()
            Button { withAnimation { searching.toggle(); if !searching { model.search = "" } } } label: {
                Image(systemName: searching ? "xmark" : "magnifyingglass").font(.system(size: 18)).frame(width: 44, height: 44)
            }
            .accessibilityLabel(searching ? "Close search" : "Search dictations")
        }
        .padding(.top, 8)
    }

    private var searchField: some View {
        TextField("Search dictations", text: $model.search)
            .autocorrectionDisabled().padding(12).card()
    }

    private var stats: some View {
        HStack(alignment: .firstTextBaseline) {
            number(model.stats.words, "words")
            Spacer()
            number(model.stats.wpm, "words a minute")
            Spacer()
            number(model.stats.streak, model.stats.streak == 1 ? "day in a row" : "days in a row")
        }
        .padding(16).card()
    }

    private func number(_ n: Int, _ what: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(n.formatted(.number.notation(.compactName))).font(.serif(30))
            Text(what).font(.text(13)).foregroundStyle(Color.quiet)
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var history: some View {
        let days = Dictionary(grouping: model.entries) { Calendar.current.startOfDay(for: $0.date) }.sorted { $0.key > $1.key }
        if days.isEmpty {
            Text(model.search.isEmpty ? "Your dictations will be listed here. They stay on this iPhone." : "Nothing found")
                .foregroundStyle(Color.quiet).frame(maxWidth: .infinity).multilineTextAlignment(.center).padding(.vertical, 40)
        }
        ForEach(days, id: \.key) { day, entries in
            VStack(alignment: .leading, spacing: 10) {
                Text(title(day)).font(.text(13, .semibold)).kerning(0.6).foregroundStyle(Color.quiet).accessibilityAddTraits(.isHeader)
                VStack(spacing: 0) {
                    ForEach(entries) { e in
                        if e.id != entries.first?.id { Divider().overlay(Color.line) }
                        EntryRow(entry: e)
                    }
                }
                .card()
            }
        }
    }

    private func title(_ day: Date) -> String {
        if Calendar.current.isDateInToday(day) { return "TODAY" }
        if Calendar.current.isDateInYesterday(day) { return "YESTERDAY" }
        return day.formatted(date: .long, time: .omitted).uppercased()
    }
}

private struct EntryRow: View {
    @EnvironmentObject private var model: AppModel
    let entry: Entry
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(entry.date.formatted(date: .omitted, time: .shortened)).font(.text(13)).foregroundStyle(Color.quiet)
                Spacer()
                Button {
                    UIPasteboard.general.string = entry.text
                    copied = true
                    Task { try? await Task.sleep(for: .seconds(1.5)); copied = false }
                } label: { Image(systemName: copied ? "checkmark" : "square.on.square").frame(width: 40, height: 32) }
                    .accessibilityLabel(copied ? "Copied" : "Copy")
                Menu {
                    ShareLink(item: entry.text)
                    Button("Delete", systemImage: "trash", role: .destructive) { model.delete(entry) }
                } label: { Image(systemName: "ellipsis").frame(width: 40, height: 32) }
                    .accessibilityLabel("More")
            }
            .font(.system(size: 15))
            Text(entry.text).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.leading, 16).padding(.trailing, 6).padding(.top, 6).padding(.bottom, 14)
    }
}

/// Dictating in the app itself: the text goes to the history.
private struct TalkPanel: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        HStack(spacing: 12) {
            switch model.phase {
            case .idle:
                Button { model.start() } label: { Label("Talk", systemImage: "mic.fill") }
                    .buttonStyle(MainButton(wide: false)).accessibilityIdentifier("talk-in-app")
                if model.ready {
                    Button("Turn microphone off") { model.close() }.font(.text(14, .medium)).foregroundStyle(Color.violet)
                }
            case .recording:
                Button { model.cancel() } label: { Image(systemName: "xmark").frame(width: 44, height: 44) }.accessibilityLabel("Cancel")
                VoiceBars(levels: model.levels).foregroundStyle(Color.violet)
                Button("Done") { model.finish() }.buttonStyle(MainButton(wide: false))
            case .working: ProgressView().padding(12)
            }
        }
        .padding(10).background(Color.card, in: Capsule()).overlay(Capsule().strokeBorder(Color.line))
        .shadow(color: .black.opacity(0.08), radius: 12, y: 4).padding(.bottom, 14)
    }
}

private struct SetupCard: View {
    @EnvironmentObject private var model: AppModel
    @State private var trial = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 4) {
                (Text("Speak ").font(.serif(28)) + Text("instead of typing").font(.serifItalic(28)))
                Text("In every app on this iPhone. Your voice never leaves it.").foregroundStyle(Color.quiet)
            }
            step(1, "Allow the microphone", "To hear you while you dictate.", model.microphone == .granted) {
                Button("Allow", action: model.askForMicrophone)
            }
            step(2, "Add the Saylet keyboard", "In Settings, open Keyboards, then turn on Saylet and Allow Full Access. iOS asks for full access before a keyboard may use the microphone. Saylet doesn't save or send what you type.", model.keyboardAdded && model.fullAccess) {
                Button("Open Settings", action: model.openSettings)
            }
            if model.keyboardAdded, !model.fullAccess {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Then try it: tap below, hold 🌐 and choose Saylet.").font(.text(14)).foregroundStyle(Color.quiet)
                    TextField("Tap here", text: $trial, axis: .vertical).lineLimit(2...4).padding(12).card(.paper)
                }
            }
        }
        .padding(18).card()
    }

    private func step(_ n: Int, _ title: String, _ why: String, _ done: Bool, @ViewBuilder _ button: () -> some View) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: done ? "checkmark.circle.fill" : "\(n).circle").font(.system(size: 22))
                .foregroundStyle(done ? Color.violet : Color.quiet).accessibilityLabel(done ? "Done" : "Step \(n)")
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(.text(16, .semibold))
                if !done {
                    Text(why).font(.text(14)).foregroundStyle(Color.quiet)
                    button().buttonStyle(MainButton(wide: false)).padding(.top, 4)
                }
            }
        }
    }
}

/// Over everything while the keyboard's dictation is recorded here.
struct ForKeyboardView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(spacing: 24) {
            Spacer()
            if model.phase == .recording {
                VoiceBars(levels: model.levels).foregroundStyle(Color.violet)
                Text("Listening").font(.serif(40))
                Text("Go back to your app and keep talking: swipe right along the bottom edge of the screen. When you're done, tap the Saylet keyboard.")
                    .multilineTextAlignment(.center).foregroundStyle(Color.quiet)
            } else {
                ProgressView()
                Text("Writing").font(.serif(40))
            }
            Spacer()
            if model.phase == .recording {
                Button("Done") { model.finish() }.buttonStyle(MainButton())
                Button("Cancel") { model.cancel() }.padding(8)
            }
        }
        .padding(28).frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.paper)
    }
}
