# Contributing to Saylet

Thank you for helping. Bug reports, ideas and pull requests are all welcome.

## Reporting a problem

[Open an issue](https://github.com/indianheisenberg/saylet/issues/new) with your system and its version, the version of
Saylet, what you did, and what happened instead of what you expected. Issues are public, so leave out anything private
that you dictated.

## Before you write code

- For anything larger than a fix, open an issue first, so we can agree on it before you spend time on it.
- Read [FEATURES.md](FEATURES.md). It is the shared description of every app. Its first section is firm: speech is
  recognized on the device, and nothing a person says or writes is sent anywhere.
- What all platforms need belongs in `core`. What only one system needs belongs in its folder in `apps`.

## Building

You need [Rust](https://rustup.rs). The speech models aren't in this repository: the scripts download them from TinyASR's
repository at a fixed commit and check them against known hashes.

| What | Also needed | Command |
| --- | --- | --- |
| Core tests | | `scripts/fetch_models.sh en,hi`, then `cargo test -p saylet-core` |
| macOS | Xcode command line tools, CMake | `apps/macos/build.sh` |
| Windows | Visual Studio's C++ tools, .NET SDK, Git for Windows, Inno Setup 6 | `apps\windows\build.ps1` |
| Android | JDK 17 or later, Android SDK | see [its README](apps/android/README.md) |
| iOS | a Mac with Xcode, XcodeGen | see [its README](apps/ios/README.md) |
| Website | | see [its README](website/README.md) |

## Pull requests

1. Work on a branch or fork, and keep each pull request to one change.
2. Add a test when you change how the core behaves, and run `cargo test -p saylet-core`.
3. Say what changed for the person using the app, and on which systems you tried it. Add a picture if it changes how an app
   looks.

`main` changes only through pull requests, which are squashed or rebased once the checks pass. Contributions are licensed
under [Apache 2.0](LICENSE), like the rest of Saylet.

## Publishing a version

For the maintainer. Once, on the owner's Mac, `scripts/make_keys.sh` makes the signing keys. Then, for each version, with
what's new as the message:

    git tag -a v0.2.0 -m "Saylet 0.2.0" -m "What's new in it"
    git push origin v0.2.0

GitHub builds and signs it, and installed apps offer it within a day.
