import SwiftUI

@main
struct SayletApp: App {
    @StateObject private var model: AppModel
    @Environment(\.scenePhase) private var phase

    init() {
        #if DEBUG
        TestSetup.apply()
        #endif
        _model = StateObject(wrappedValue: AppModel())
        let title = UIFont.saylet(17, .semibold)
        UINavigationBar.appearance().titleTextAttributes = [.font: title]
        UINavigationBar.appearance().largeTitleTextAttributes = [.font: UIFont.saylet(30, .semibold)]
    }

    var body: some Scene {
        WindowGroup {
            RootView().environmentObject(model).tint(.ink).font(.text(16))
        }
        .onChange(of: phase) { _, now in if now == .active { model.becameActive() } }
    }
}

struct RootView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        TabView {
            HomeView().tabItem { Label("Home", systemImage: "square.grid.2x2") }
            WordsView().tabItem { Label("Dictionary", systemImage: "character.book.closed") }
            SnippetsView().tabItem { Label("Snippets", systemImage: "scissors") }
            SettingsView().tabItem { Label("Settings", systemImage: "gearshape") }
        }
        .overlay { if model.forKeyboard, model.phase != .idle { ForKeyboardView().transition(.opacity) } }
        .alert("Saylet", isPresented: Binding(get: { model.problem != nil }, set: { if !$0 { model.problem = nil } })) {
            Button("OK") {}
        } message: { Text(model.problem ?? "") }
    }
}

#if DEBUG
/// The UI tests start the app with `-testAudio <path>` once; the keyboard then finds it too.
enum TestSetup {
    static func apply() {
        let d = UserDefaults.standard
        guard let path = d.string(forKey: "testAudio"), let bridge = Bridge() else { return }
        let p = Preferences(group: bridge.group)
        p.store.set(path, forKey: "testAudio")
        p.store.set(d.bool(forKey: "testNoKeyboardMicrophone"), forKey: "testNoKeyboardMicrophone")
        p.store.set(d.integer(forKey: "testLayout"), forKey: "testLayout")
        p.microphoneAllowed = true
        p.languages = (d.string(forKey: "testLanguages") ?? "en").components(separatedBy: ",")
        p.spoken = nil
    }
}
#endif
