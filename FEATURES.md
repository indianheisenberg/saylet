# What every Saylet app does

Agreed with the owner on 2026-12-31. A platform may do something its own way when the system requires it, but it must
not drop a rule from the first section.

## Rules: everything stays on the device

1. Speech is recognized on the device. Audio, text, history, dictionary and snippets are never sent anywhere.
2. The engine and the models for English and Hindi are inside the app: dictation works on first launch, in airplane mode.
3. No account, analytics, crash reporting or ads.
4. The network is used only for: looking for a new version (can be turned off), and fetching a version, a language or
   the larger model that the person asked for. These requests carry nothing about the person.
5. Audio is only ever in memory. The history is text only.
6. Settings says this in plain words.

## Dictating

- Hold to talk, or double-tap to keep listening until the next tap. On Mac and Windows the key can be changed.
- Esc, or a clear button on phones, cancels. A dictation lasts at most 10 minutes.
- It should feel instant: use a session (`saylet_session_begin`), so most is recognized while the person speaks.
- Whispering works. Don't add a noise gate or gain of your own; the core handles quiet speech.
- Text goes where the cursor is, with a space before it when needed. The clipboard is left as it was.
- Never in password fields: nothing is recorded in the history or typed there.
- Always visible: listening (with the sound level), working, and a plain message when something fails.
- Text that couldn't be typed is still in the history.

## Text

- Light cleanup: fillers out, punctuation fixed, the person's wording kept.
- Personal dictionary: names to recognize, and corrections.
- Snippets: a phrase that stands for a longer text.
- Spoken commands: "new line", "new paragraph", "scratch that". When the core answers `undo`, take back the last text
  Saylet typed, if the person did nothing in between.

The core does all of this. The app keeps dictionary and snippets, and passes both as its `dictionary` text.

## Languages

- English and Hindi are built in. Other widely spoken languages are fetched only when the person presses
  Add (about 35 MB each). `saylet_languages` gives the list to show; no app shows others, even where their files are
  there because a language in the list shares them.
- Hindi is written in Latin letters by default (`SAYLET_LATIN`), with a setting for its own script.
- A larger model for speech that mixes Hindi and English is an optional add-on. The app says clearly that it can slow
  the app down. In the core: `saylet_large_*` (see the header), in builds with the feature `large`, linked with the
  libraries that `engine/large` builds. Once on, it serves every dictation in English or Hindi. Dictionary words don't
  help it recognize, but their spelling, corrections and snippets work as usual.

## History

- Each dictation with time, language and app, on the device only. Search, copy, delete one, delete all, and a switch to
  stop saving. Kept until deleted.
- `saylet_history_*` stores it and counts total words, words per minute and day streak.

## Updates

- Looks for a new version by itself, shows "Update available", and installs only on a click. Can be turned off.
- A version is one GitHub release, tag `v1.2.3`, for all platforms: `Saylet-macos.zip`, `Saylet-macos.dmg`,
  `Saylet-windows-setup.exe`, `Saylet-android.apk`, each with a `.sig` beside it.
- Use `saylet_update_find` and `saylet_update_verify`, and install nothing that isn't signed. On Android the button opens the
  download in the browser, and Android checks the signature: Play Protect distrusts apps that can install apps.

## Look

Warm paper, thin lines, one amber button. Light colors; each app picks a matching dark set.

| | |
| --- | --- |
| Window, sidebar, cards | `#F5F4F1` |
| Content panel, large rounded corners | `#FCFCFB` |
| Raised card | `#FFFFFF` |
| Border, selected sidebar row | `#EEEBE4` |
| Text / secondary text | `#1A1A1A` / `#71716E` (on cards `#696966`) |
| Main button | `#F3AD5A` with a 1 px `#1A1A1A` border and dark text |
| Accent, sparingly | `#6A36A0` on `#F1E2FD` |

- Figtree for text, EB Garamond for large numbers and the banner headline (`assets/fonts`, both under the OFL).
- Computers: sidebar with line icons (Home, Dictionary, Snippets, Languages, Settings). Home has the history grouped by
  day, time on the left, copy and more on hover, and a card with the counts.
- Saylet's own name, icon and pictures only.
- Follow dark mode, screen readers, text size and reduced motion.

## Not in the first version

Rewriting in another style, translation, a tone per app, sync between devices.
