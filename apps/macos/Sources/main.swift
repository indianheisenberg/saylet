import AppKit
import Combine
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var item: NSStatusItem!
    private var window: NSWindow?
    private var dictation: Dictation!
    private var updater: Updater!
    private var watch: AnyCancellable?

    func applicationDidFinishLaunching(_ n: Notification) {
        let settings = Settings()
        dictation = Dictation(settings: settings)
        updater = Updater(settings: settings)
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        watch = dictation.$isRecording.sink { [weak self] on in
            self?.item.button?.image = NSImage(systemSymbolName: on ? "waveform.circle.fill" : "waveform", accessibilityDescription: on ? "Saylet, listening" : "Saylet")
        }
        NSApp.mainMenu = Self.editMenu()
        if !dictation.micAllowed || !dictation.accessibilityAllowed || !UserDefaults.standard.bool(forKey: "opened") {
            UserDefaults.standard.set(true, forKey: "opened")
            openSettings()
        }
    }

    // opening the app again shows its window, since there is no Dock icon
    func applicationShouldHandleReopen(_ a: NSApplication, hasVisibleWindows: Bool) -> Bool {
        openSettings()
        return true
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let status = dictation.isReady ? "Hold \(dictation.settings.hotKey.label) and speak" : "Setup isn't finished"
        menu.addItem(withTitle: status, action: nil, keyEquivalent: "")
        menu.addItem(.separator())
        if !dictation.entries.isEmpty, dictation.query.isEmpty {
            menu.addItem(withTitle: "Copy a recent dictation", action: nil, keyEquivalent: "")
            for text in dictation.entries.prefix(5).map(\.text) {
                let line = text.replacingOccurrences(of: "\n", with: " ")
                let i = NSMenuItem(title: line.count > 50 ? line.prefix(50) + "…" : line, action: #selector(copyRecent), keyEquivalent: "")
                i.representedObject = text
                i.target = self
                i.indentationLevel = 1
                menu.addItem(i)
            }
            menu.addItem(.separator())
        }
        if let u = updater.available {
            menu.addItem(withTitle: "Update available: \(u.version)", action: #selector(openSettings), keyEquivalent: "").target = self
        }
        let s = menu.addItem(withTitle: "Open Saylet", action: #selector(openSettings), keyEquivalent: ",")
        s.target = self
        menu.addItem(withTitle: "Quit Saylet", action: #selector(NSApplication.terminate), keyEquivalent: "q")
    }

    @objc private func copyRecent(_ i: NSMenuItem) {
        if let text = i.representedObject as? String { Inserter.copy(text) }
    }

    @objc private func openSettings() {
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1000, height: 660), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
            w.contentView = NSHostingView(rootView: MainView(dictation: dictation, settings: dictation.settings, updater: updater))
            w.title = "Saylet"
            w.titleVisibility = .hidden
            w.titlebarAppearsTransparent = true
            w.isReleasedWhenClosed = false
            w.center()
            w.setFrameAutosaveName("main")
            window = w
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    /// Without a menu bar of its own the app would not react to Cmd+V, not even Saylet's.
    private static func editMenu() -> NSMenu {
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll), keyEquivalent: "a")
        edit.addItem(withTitle: "Close", action: #selector(NSWindow.performClose), keyEquivalent: "w")
        let main = NSMenu()
        main.addItem(NSMenuItem())
        let i = NSMenuItem()
        i.submenu = edit
        main.addItem(i)
        return main
    }
}

let app = NSApplication.shared
if let i = CommandLine.arguments.firstIndex(of: "--screenshots"), i + 1 < CommandLine.arguments.count {
    app.setActivationPolicy(.accessory)
    MainActor.assumeIsolated { Screenshots.run(CommandLine.arguments[i + 1]) }
    exit(0)
}
// two of them would both type
if let other = NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "").first(where: { $0 != .current && !$0.isTerminated }) {
    other.activate(options: [])
    exit(0)
}
let delegate = MainActor.assumeIsolated { AppDelegate() }
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
