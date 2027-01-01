# Website

The landing page: plain HTML, CSS and JavaScript in `public/`. Only the demo needs building. `.github/workflows/website.yml`
publishes it to GitHub Pages on every push to `main` that changes it, once the site is switched on.

## Switching it on

It waits for the first Mac release. Then:

1. Check that the page is true of that release: features, history, updates, the Mac install steps, `privacy.html`.
2. In the repository settings, set Pages > Source to GitHub Actions.
3. Add the repository variable `WEBSITE_LIVE` with the value `true`, and run the Website workflow.

To see it locally: `website/build.sh`, then `python3 -m http.server -d website/public`. Browsers allow the microphone on
`localhost` and on https only.

## The demo

It is real dictation: `demo/` compiles the apps' speech engine to WebAssembly, and `public/engine.js` runs it in a worker.
`build.sh` puts the engine and the English and Hindi models into `public/demo`, which isn't in git. A visitor who starts the
demo downloads about 36 MB once. GitHub Pages has a soft limit of 100 GB a month, so about 2,700 such visitors: with more,
move `public/demo` to another host. When the models change, change `CACHE` in `engine.js`.

## How downloads appear

Nothing here needs editing for a release. The page asks GitHub for this repository's releases, and for each platform
offers the newest one that has a matching file. Full releases come before prereleases, which are shown as test versions.

| Platform | File in the release |
| --- | --- |
| macOS | `*.dmg`, or `*mac*.zip` |
| Windows | `*.msi`, `*.exe`, or `*-win*.zip` |
| Android | `*.apk` |
| iOS | none: put the App Store or TestFlight link in `data-store` on `<li id="ios">` |

Until there is one, the platform says "Not ready yet".

## Keeping it true

- After `BUILT_IN` or `MORE` in `core/src/lib.rs` changes: `node website/languages.mjs`
- `privacy.html` says what the apps send and fetch. Change it when they do.
- On a custom domain, change the `indianheisenberg.github.io/saylet` addresses at the top of `index.html` and `privacy.html`.

The fonts, Figtree and EB Garamond, are under the SIL Open Font License (`public/fonts`).
