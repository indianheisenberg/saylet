# Saylet

Free, open source voice dictation that works in every app. Hold a key, speak, let go: the text appears where your
cursor is. Speech is recognized on your own device by [TinyASR](https://github.com/dkaraush/tinyasr), in English,
Hindi and 21 other major languages. No account, no subscription, and your voice never leaves your device. See [what every app does](FEATURES.md).

| Platform | How it works there | Status |
| --- | --- | --- |
| macOS 13+ | app and menu bar icon, hold Fn | in testing |
| Windows | tray app, hold a key | in development |
| Android | floating microphone button | in development |
| iOS 17+ | keyboard that records in place | coming soon; build it yourself for now |

## How it is built

- `engine/tinyasr`: the speech engine, a copy of TinyASR's Rust source
- `core`: what all apps share, in Rust with a C API (`core/include/saylet_core.h`): model catalog and installation,
  language detection, transcription, text cleanup, dictionary
- `apps/<platform>`: a thin native app for each platform: key or keyboard, microphone, typing, settings

Models are not in this repository. They come from TinyASR's repository at a pinned commit and are checked against
known hashes.

## Building

    scripts/fetch_models.sh en,hi     # models for the tests
    cargo test -p saylet-core
    apps/macos/build.sh               # on a Mac: build/Saylet.app
    apps/ios/setup.sh                 # on a Mac: apps/ios/Saylet.xcodeproj

You need [Rust](https://rustup.rs), and for the Mac app the Xcode command line tools.

## Publishing a version

Once, on the owner's Mac: `scripts/make_keys.sh`. Then for each version, with what's new as the message:

    git tag -a v0.2.0 -m "Saylet 0.2.0" -m "What's new in it"
    git push origin v0.2.0

GitHub builds and signs it, and installed apps offer it within a day.

## Limits

- One language at a time: a sentence that mixes two languages is written in one of them. An optional larger model
  handles mixed Hindi and English, but it is slower: add it on the Languages page.
- Names and technical terms are often misheard. Add them to the dictionary in Settings.

## License

Apache 2.0. TinyASR is Apache 2.0, its voice activity model Silero VAD is MIT, and its models were trained mainly on
YODAS v3 (CC BY 3.0). The optional larger model is Oriserve's Whisper-Hindi2Hinglish-Apex (Apache 2.0), run by
whisper.cpp (MIT). Saylet is an independent project, not made or endorsed by Telegram.
