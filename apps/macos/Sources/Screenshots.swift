import SwiftUI

/// `Saylet --screenshots <folder>`: draws every page with made-up content, for checking the look on a build machine.
@MainActor
enum Screenshots {
    static func run(_ folder: String) {
        let settings = Settings()
        settings.words = [Phrase(from: "Saylet", to: ""), Phrase(from: "say let", to: "Saylet")]
        settings.snippets = [Phrase(from: "my address", to: "12 Example Street\nSpringfield")]
        let dictation = Dictation(settings: settings, sample: true)
        let updater = Updater(settings: settings, sample: true)
        for dark in [false, true] {
            for page in Page.allCases {
                let view = NSHostingView(rootView: MainView(dictation: dictation, settings: settings, updater: updater, page: page))
                let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1000, height: 660), styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
                window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                window.contentView = view
                window.setFrameOrigin(NSPoint(x: 50, y: 50))
                window.orderFrontRegardless()
                RunLoop.main.run(until: Date().addingTimeInterval(0.8))
                guard let image = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { continue }
                view.cacheDisplay(in: view.bounds, to: image)
                let name = "\(page.rawValue.lowercased())\(dark ? "-dark" : "").png"
                try? image.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: folder).appendingPathComponent(name))
                window.orderOut(nil)
            }
        }
    }
}
