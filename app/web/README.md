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

- **Podcast hosts must allow access.** A page can only read files from other sites that send
  `Access-Control-Allow-Origin`. Links through listener-counting services attempt to try again
  if it can find the original link.
- **Ad detection is a separate download** (14 MB), when the listener asks. After that it's kept
  in browser storage, and a new version is fetched automatically if needed.
- Downloads are kept in browser storage and only run while the page is open. The browser may
  clear them when space runs out.
- No refresh while the browser is closed, and artwork is cached by the browser.
