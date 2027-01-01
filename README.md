<div align="center">

<a href="https://saylet.app"><img src="assets/readme/hero.png" alt="Saylet. Say it. It's written. Free, open source voice dictation for every app, on your own device. Shown on an Android tablet and phone." width="100%"></a>

<h1>Saylet</h1>

**Hold a key, speak, let go. Your words appear where your cursor is, in any app.**

[![Release](https://img.shields.io/github/v/release/indianheisenberg/saylet?label=release&color=6A36A0)](https://github.com/indianheisenberg/saylet/releases/latest)
[![CI](https://github.com/indianheisenberg/saylet/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/indianheisenberg/saylet/actions/workflows/ci.yml)
[![License: Apache 2.0](https://img.shields.io/badge/license-Apache_2.0-6A36A0)](LICENSE)
![Platforms: macOS, Windows, Android](https://img.shields.io/badge/platforms-macOS_%7C_Windows_%7C_Android-1A1A1A)

[Website](https://saylet.app) ·
[Try it in your browser](https://saylet.app) ·
[Download](#download) ·
[Benchmarks](benchmark/README.md) ·
[Contributing](CONTRIBUTING.md)

</div>

Saylet is a voice dictation app that recognizes speech on your own device. It is built on
[TinyASR](https://github.com/dkaraush/tinyasr), an open source speech model published by Telegram whose English model is
just 33 MB. There is no account, no subscription and no server: it works in airplane mode, and your voice never leaves
your device.

## Download

| Platform | Requires | Download | To dictate |
| --- | --- | --- | --- |
| **macOS** | macOS 13 or later, Apple silicon or Intel | [Saylet-macos.dmg](https://github.com/indianheisenberg/saylet/releases/latest/download/Saylet-macos.dmg) | Hold <kbd>Fn</kbd> |
| **Windows** | Windows 10 or 11, 64-bit | [Saylet-windows-setup.exe](https://github.com/indianheisenberg/saylet/releases/latest/download/Saylet-windows-setup.exe) | Hold <kbd>Ctrl</kbd> + <kbd>Win</kbd> |
| **Android** | Android 10 or later, 64-bit | [Saylet-android.apk](https://github.com/indianheisenberg/saylet/releases/latest/download/Saylet-android.apk) | Hold the floating button |
| **iPhone** | iOS 17 or later | Coming soon, or [build it yourself](apps/ios/README.md) | Hold the button on the keyboard |

Double-tap instead of holding, and Saylet keeps listening until you tap again. On Mac and Windows you can change the key.

> [!NOTE]
> Saylet isn't registered with Apple or Microsoft yet, so your system shows a warning the first time you open it. The
> [download page](https://saylet.app/#download) has the steps for each platform.

## Features

- **Works everywhere you type.** Mail, chat, documents, the browser. It stays out of password fields.
- **Fast.** Saylet recognizes while you speak, so little is left to do when you stop.
- **Tidies as it goes.** Filler words are removed and punctuation is fixed. Your wording stays yours.
- **Spoken commands.** Say "new line", "new paragraph" or "scratch that".
- **Personal dictionary.** Teach it names and technical terms, and how to spell them.
- **Snippets.** Say "my address" and get the whole address.
- **Private history.** Search, copy or delete past dictations, or turn the history off.
- **23 languages.** English and Hindi are built in. The others are added on request.

<details>
<summary><b>All languages</b></summary>
<br>

Built in: English, Hindi.

Added with one click, about 35 MB each: Arabic, Bengali, Chinese, French, German, Gujarati, Indonesian, Italian, Japanese,
Kannada, Korean, Malayalam, Marathi, Portuguese, Punjabi, Spanish, Tamil, Telugu, Turkish, Urdu, Vietnamese.

Hindi is written in Latin letters by default, or in Devanagari if you prefer.

</details>

[FEATURES.md](FEATURES.md) describes what every app does, in detail.

## Privacy

- Audio is held in memory while it is recognized, and never saved or sent.
- History, dictionary and snippets are stored only on your device.
- There are no analytics, crash reports or ads.
- The network is used only to look for a new version, which you can turn off, and to download a version, language or model
  that you ask for.

Read the full [privacy policy](https://saylet.app/privacy.html).

## Performance

On a MacBook Air (M4), the median wait from the last sound to the finished text is **0.10 s in English** and **0.19 s in
Hindi**. That is the speech engine alone, without typing the text into an app.

The same recordings on the same 4-core cloud computer, without a graphics chip:

| Model | English errors | English wait | Hindi errors | Hindi wait |
| --- | ---: | ---: | ---: | ---: |
| **TinyASR, in Saylet** | 9.1% | **0.18 s** | **11.3%** | **0.26 s** |
| Parakeet V3 | 6.7% | 0.44 s | no Hindi | no Hindi |
| Whisper Small | 8.0% | 2.43 s | 59.7% | 10.2 s |
| Whisper Large V3 Turbo | **6.5%** | 1.90 s | 31.9% | 6.5 s |

Errors are word error rates, so lower is better. The [benchmark](benchmark/README.md) has the method, the margins of error,
a comparison with other dictation apps, and a script to repeat it.

## Known limits

- Each dictation is written in one language. On the Mac, an optional 574 MB model handles sentences that mix Hindi and
  English, but it is slower.
- Names and technical terms can be misheard. Adding them to the dictionary helps.

## How it works

One Rust core does the listening and the writing, and each platform has a thin native app on top.

```mermaid
flowchart LR
    apps["<b>Native apps</b><br>macOS · Windows · Android · iOS<br>key or button, microphone, typing"]
    core["<b>core</b><br>Rust, with a C API<br>sessions, cleanup, dictionary,<br>history, updates"]
    engine["<b>engine/tinyasr</b><br>speech recognition"]
    apps -- audio --> core
    core -- audio --> engine
    engine -- words --> core
    core -- text --> apps
```

| Folder | What's in it |
| --- | --- |
| [`core`](core) | Everything the apps share, with a C API in [`saylet_core.h`](core/include/saylet_core.h) |
| [`engine`](engine) | TinyASR's Rust source, and the optional larger model |
| [`apps`](apps) | The macOS, Windows, Android and iOS apps |
| [`website`](website) | [saylet.app](https://saylet.app), with the engine compiled to WebAssembly for the demo |
| [`benchmark`](benchmark) | Speed and accuracy tests, with their results |

## Build from source

You need [Rust](https://rustup.rs). To run the core's tests:

```sh
git clone https://github.com/indianheisenberg/saylet.git
cd saylet
scripts/fetch_models.sh en,hi
cargo test -p saylet-core
```

To build the Mac app, with the Xcode command line tools and CMake installed:

```sh
apps/macos/build.sh    # makes build/Saylet.app
```

[CONTRIBUTING.md](CONTRIBUTING.md) covers Windows, Android and iOS.

## Contributing

Bug reports, ideas and pull requests are welcome. Start with [CONTRIBUTING.md](CONTRIBUTING.md), or
[open an issue](https://github.com/indianheisenberg/saylet/issues/new) to report a problem or ask a question.

## License

Saylet is licensed under [Apache 2.0](LICENSE). It builds on the work of others:

- [TinyASR](https://github.com/dkaraush/tinyasr) (Apache 2.0), whose models were trained mainly on YODAS v3 (CC BY 3.0)
- [Silero VAD](https://github.com/snakers4/silero-vad) (MIT), which detects when someone is speaking
- [whisper.cpp](https://github.com/ggml-org/whisper.cpp) (MIT) and
  [Whisper-Hindi2Hinglish-Apex](https://huggingface.co/Oriserve/Whisper-Hindi2Hinglish-Apex) by Oriserve (Apache 2.0), for
  the optional larger model
- [Figtree](assets/fonts/Figtree-OFL.txt) and [EB Garamond](assets/fonts/EBGaramond-OFL.txt) (SIL Open Font License)

Saylet is an independent project, not made or endorsed by Telegram.
