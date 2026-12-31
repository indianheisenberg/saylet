import SwiftUI

/// Names to recognize, and corrections.
struct WordsView: View {
    @EnvironmentObject private var model: AppModel
    @State private var words: [String] = []
    @State private var corrections: [Replacement] = []
    @State private var word = ""
    @State private var editing: Replacement?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        TextField("Add a name or a term", text: $word).autocorrectionDisabled().onSubmit(addWord)
                        Button(action: addWord) { Image(systemName: "plus.circle.fill").font(.system(size: 22)) }
                            .disabled(clean(word).isEmpty).accessibilityLabel("Add")
                    }
                    ForEach(words, id: \.self) { Text($0) }.onDelete { words.remove(atOffsets: $0); save() }
                } header: { Text("Words Saylet should know") }
                Section {
                    ForEach(corrections) { c in
                        Button { editing = c } label: { PairLabel(pair: c) }
                    }
                    .onDelete { corrections.remove(atOffsets: $0); save() }
                    Button("Add a correction", systemImage: "plus") { editing = Replacement(heard: "", written: "") }
                } header: { Text("Corrections") } footer: { Text("When Saylet keeps hearing a word wrong, tell it what to write.") }
            }
            .paperList().navigationTitle("Dictionary")
            .sheet(item: $editing) { c in
                PairEditor(title: "Correction", heard: "Saylet hears", written: "Write", pair: c) { put($0, in: &corrections); save() }
            }
        }
        .onAppear { words = model.preferences.words; corrections = model.preferences.corrections }
    }

    private func addWord() {
        let w = clean(word)
        word = ""
        guard !w.isEmpty, !words.contains(w) else { return }
        words.insert(w, at: 0)
        save()
    }

    private func save() {
        model.preferences.words = words
        model.preferences.corrections = corrections
    }
}

/// A phrase that stands for a longer text.
struct SnippetsView: View {
    @EnvironmentObject private var model: AppModel
    @State private var snippets: [Replacement] = []
    @State private var editing: Replacement?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(snippets) { s in
                        Button { editing = s } label: { PairLabel(pair: s) }
                    }
                    .onDelete { snippets.remove(atOffsets: $0); model.preferences.snippets = snippets }
                    Button("Add a snippet", systemImage: "plus") { editing = Replacement(heard: "", written: "") }
                } footer: { Text("Say a short phrase, and Saylet writes the whole text. For example “my address”.") }
            }
            .paperList().navigationTitle("Snippets")
            .sheet(item: $editing) { s in
                PairEditor(title: "Snippet", heard: "When I say", written: "Write", pair: s) { put($0, in: &snippets); model.preferences.snippets = snippets }
            }
        }
        .onAppear { snippets = model.preferences.snippets }
    }
}

private func put(_ r: Replacement, in list: inout [Replacement]) {
    if let i = list.firstIndex(where: { $0.id == r.id }) { list[i] = r } else { list.insert(r, at: 0) }
}

/// One line, without the sign that separates a phrase from its text in the core's list.
private func clean(_ s: String) -> String {
    s.replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "=>", with: " ").trimmingCharacters(in: .whitespaces)
}

private struct PairLabel: View {
    let pair: Replacement
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(pair.heard).font(.text(16, .medium)).foregroundStyle(Color.ink)
            Text(pair.written).font(.text(14)).foregroundStyle(Color.quiet).lineLimit(2)
        }
    }
}

private struct PairEditor: View {
    let title: String, heard: String, written: String
    @State var pair: Replacement
    let save: (Replacement) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section(heard) { TextField(heard, text: $pair.heard).autocorrectionDisabled().textInputAutocapitalization(.never) }
                Section(written) { TextField(written, text: $pair.written, axis: .vertical).lineLimit(3...10) }
            }
            .paperList().navigationTitle(title).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        pair.heard = clean(pair.heard)
                        save(pair)
                        dismiss()
                    }
                    .disabled(clean(pair.heard).isEmpty || pair.written.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
