import Foundation

/// The one folder the engine reads. Languages added later are saved in it. The built-in ones stay inside the app and
/// are linked from it, so they don't take up space twice.
enum ModelFolder {
    static func prepare(in shared: URL) -> URL {
        let fm = FileManager.default
        let folder = onlyHere(shared.appendingPathComponent("models", isDirectory: true))
        for file in (try? fm.contentsOfDirectory(at: builtIn, includingPropertiesForKeys: nil)) ?? [] {
            let link = folder.appendingPathComponent(file.lastPathComponent)
            // the app's own place changes with every update
            if (try? fm.destinationOfSymbolicLink(atPath: link.path)) == file.path { continue }
            try? fm.removeItem(at: link)
            try? fm.createSymbolicLink(at: link, withDestinationURL: file)
        }
        return folder
    }

    /// Makes a folder that is left out of iCloud and computer backups.
    static func onlyHere(_ folder: URL) -> URL {
        var f = folder
        try? FileManager.default.createDirectory(at: f, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? f.setResourceValues(values)
        return folder
    }

    /// Inside the app, also when asked by the keyboard, which is at Saylet.app/PlugIns/SayletKeyboard.appex.
    static var builtIn: URL {
        var app = Bundle.main.bundleURL
        if app.pathExtension == "appex" { app = app.deletingLastPathComponent().deletingLastPathComponent() }
        return app.appendingPathComponent("SpeechModels", isDirectory: true)
    }

    /// Where a downloadable file ("ja.tzf.gz") is once unpacked.
    static func file(_ gz: String) -> (name: String, builtIn: URL) {
        let name = gz.hasSuffix(".gz") ? String(gz.dropLast(3)) : gz
        return (name, builtIn.appendingPathComponent(name))
    }
}
