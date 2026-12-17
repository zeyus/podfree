# The web version

`melos run app:web:build` builds it into `app/build/web`; `melos run app:web:serve` serves
that at <http://localhost:8787>. Releases put it on GitHub Pages
(`.github/workflows/pages.yml`). Any other static host works too. It must be **https** (or localhost):
browsers only give secure pages the storage that downloads and the ad detector need. Under a
path such as `/podfree/`, pass `--base-href /podfree/` to `flutter build web`.

| File | What it is |
| --- | --- |
| `index.html`, `flutter_bootstrap.js` | The page, its loading screen and starting the app |
| `sqlite3.wasm`, `drift_worker.js` | The database, from the [drift release](https://github.com/simolus3/drift/releases) matching `drift` in `pubspec.lock` (2.36.0). **Replace both when upgrading drift** |
| `detector/worker.js` | Runs ad detection off the page's thread |
| `detector/core.bin`, `detector/manifest.json` | Built by `app/tool/web_detector.py` from `app/rust/web`; not in git |

## How it differs from the apps

- **Podcast hosts must allow it.** A page can only read files from other sites that send
  `Access-Control-Allow-Origin`. Of 161 shows tried on 2026-12-17, 121 feeds and 94 audio files
  did, both for 70. Without it a feed can't be followed, and an episode can be played but not
  downloaded, so its ads aren't found. No proxy server: a decision, not an oversight.
- **Ad detection is a separate download** (14 MB), when the listener asks. After that it's kept
  in browser storage, and a new version is fetched by itself.
- Downloads are kept in browser storage and only run while the page is open. The browser may
  clear them when space runs out; the app notices at the next start.
- No refresh while closed, and artwork is cached by the browser.

The page isn't cross-origin isolated on purpose: `Cross-Origin-Embedder-Policy` would stop
episodes from playing whose host doesn't opt in. That's why the detector doesn't use
flutter_rust_bridge's web support, which needs shared memory.
