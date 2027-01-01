# Website

The landing page: plain HTML, CSS and JavaScript in `public/`. Only the demo and the animations need building. `.github/workflows/website.yml`
publishes it to GitHub Pages on every push to `main` that changes it, or the speech engine.

Repository settings > Pages > Source must be GitHub Actions. Before each release, check that the page and `privacy.html` are
true of it: features, history, updates, the Mac install steps.

To see it locally: `website/build.sh`, then `python3 -m http.server -d website/public`. Browsers allow the microphone on
`localhost` and on https only.

Publishing adds `?v=<commit>` to the stylesheet and script addresses (`stamp.mjs`), so a returning visitor's browser can't mix
old and new files. List new ones there.

## The animations

`motion/` is the 3D and the movement, made with three.js and GSAP (under GSAP's own no-charge license), and bundled into
`public/motion/motion.js` by `build.sh`. The page loads it last and works without it: no WebGL, no script, or a visitor who
asked for less motion still gets every word. After a change: `npm run build` in `motion/`.

## The demo

It is real dictation: `demo/` compiles the apps' speech engine to WebAssembly, and `public/engine.js` runs it in a worker.
`build.sh` puts the engine and the English and Hindi models into `public/demo`, which isn't in git. The
browser fetches them (36 MB, once) when a visitor first reaches for the button, and records meanwhile. GitHub Pages has a soft limit of 100 GB a month, so about 2,700 such visitors: with more,
move `public/demo` to another host. When the models change, change `CACHE` in `engine.js`.

## How downloads appear

Nothing here needs editing for a release. The page asks GitHub for this repository's releases, and for each platform
offers the newest one that has a matching file. Full releases come before prereleases, which are shown as test versions.

| Platform | File in the release |
| --- | --- |
| macOS | `*.dmg`, or `*mac*.zip` |
| Windows | `*.msi`, `*.exe`, or `*-win*.zip` |
| Android | `*.apk` |
| iOS | none: the page says "Coming soon" |

Until there is one, the platform says "Coming soon". With one, its install steps appear (`#macos-steps` and so on in
`index.html`), and open when someone clicks its download. Keep them true of what each system shows.

## Keeping it true

- After `BUILT_IN` or `MORE` in `core/src/lib.rs` changes: `node website/languages.mjs`
- `privacy.html` says what the apps send and fetch. Change it when they do.
- The address is saylet.app: DNS at Hostinger (A records at `@`, `www` to `indianheisenberg.github.io`), and the custom domain
  in the repository's Pages settings. GitHub redirects the old `indianheisenberg.github.io/saylet/` links, which 0.1.0's
  release notes and Google Play use, so keep every page's name.

The fonts, Figtree and EB Garamond, are under the SIL Open Font License (`public/fonts`).
