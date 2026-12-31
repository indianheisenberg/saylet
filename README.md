# Saylet

Free, open source voice dictation that works in every app. Hold a key, speak, let go: the text appears where your
cursor is. Speech is recognized on your own device by [TinyASR](https://github.com/dkaraush/tinyasr), in more than 70
languages. No account, no subscription, and your voice never leaves your device.

| Platform | How it works there | Status |
| --- | --- | --- |
| macOS 13+ | menu bar app, hold Fn | in development |
| Windows | tray app, hold a key | planned |
| Android | voice keyboard | planned |
| iOS | keyboard plus app | planned |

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

You need [Rust](https://rustup.rs), and for the Mac app the Xcode command line tools.

## Limits

- One language at a time: a sentence that mixes two languages is written in one of them.
- Names and technical terms are often misheard. Add them to the dictionary in Settings.

## License

Apache 2.0. TinyASR is Apache 2.0, its voice activity model Silero VAD is MIT, and its models were trained mainly on
YODAS v3 (CC BY 3.0). Saylet is an independent project, not made or endorsed by Telegram.
