# Saylet for Android

A floating button that appears when you can type, in any app. Hold it and speak, or double-tap it to keep it
listening until the next tap. Android 10 or later, 64-bit.

- `BubbleService`: the accessibility service. It notices text fields, shows the button, and types.
- `BubbleView`: the button and its touches. `Dictation`: one dictation from touch to text. `Recorder`: the microphone.
- `Core` and `cpp/saylet_jni.c`: the shared Rust core. `Models`: English and Hindi from inside the app, others by download.
- `MainActivity`: setup, history, dictionary, snippets, languages, settings.

Accessibility is needed because only accessibility services may see that a text field is active and put text into other
apps. On Android 13 and later the words go through the system's input connection; before that, the text of the field is
set. The clipboard isn't used. No "display over other apps" permission is needed.

## Building

You need [Rust](https://rustup.rs), JDK 17 or later and the Android SDK (`ANDROID_HOME`).

    rustup target add aarch64-linux-android x86_64-linux-android
    cd apps/android && ./gradlew assembleRelease

`./gradlew -Pplay bundleRelease` makes the copy for Google Play: the same app, without looking for new versions itself.

The first build downloads the English and Hindi models. `emulator-test.sh` runs the tests on an emulator.

## Signing

Android installs an update only when it is signed with the same key as the version before. Without a key the build uses
the debug key of the machine it runs on: fine for trying it out, not for a release. The release key is made once with
`make_key.sh`, which also stores it as secrets for the release workflow. To sign on your own machine, set
`SAYLET_KEYSTORE` (the `.p12` file) and `SAYLET_KEYSTORE_PASSWORD`.
