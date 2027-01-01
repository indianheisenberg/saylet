# Saylet for iPhone

A keyboard with a button to talk, and an app for setup, history, dictionary, snippets, languages and settings.

- **`Keyboard/`** records and transcribes inside the keyboard. iOS gives keyboards no audio session, so
  `KeyboardMicrophone` uses a hidden, built-in web page (`getUserMedia`). Apple doesn't document this and may stop it.
- **When that fails**, the keyboard opens the app, the app records, and the keyboard types the text (`Shared/Bridge`).
  The app can keep the microphone ready for a few minutes, because iOS doesn't let a background app turn it on.
- **Memory:** iOS closes a keyboard that uses too much (reportedly about 177 MB), so it keeps one language in memory.
  Settings > Diagnostics shows what the last dictation used. The larger Hindi and English model doesn't fit.
- **Shared data** is in the App Group, left out of backups.

## On your own iPhone

You need a Mac with Xcode, Rust and XcodeGen. A free Apple ID is enough; the app then has to be installed again every
7 days.

1. Make `Local.xcconfig` next to `Config.xcconfig` with your team and a prefix of your own (see `Config.xcconfig`).
2. Run `apps/ios/setup.sh`, open `apps/ios/Saylet.xcodeproj`, choose your iPhone and press Run.
3. In the app, follow the two setup steps.
