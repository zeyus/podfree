# Changelog

Each release (a `v<version>` tag) needs a section here: it becomes the release notes.

## 0.6.2

- Android: Automatic updates, can be disabled.
- Android: Fix issue with player / notification service.
- With the "Delete played episodes" option, there was a bug that prevented some episodes from getting deleted, that's now fixed.

## 0.6.1

- When an episode won't play or download via a tracker, Podfree now tries to reach the host directly. In the web version this also lets more episodes be downloaded. Configurable in settings.
- Choose which directory podcast search uses iTunes (default), fyyd, gpodder.net, or Podcast Index (key needed).

## 0.6.0

- Back up your podcasts, queue, listening progress, ad marks and settings to a file, and restore it after reinstalling or on another device (Settings → Backup). You choose what to take from a backup; it's added to what you have.
- Downloaded episodes aren't in the file, but they can be downloaded again when restoring.
- Your sync account is only in the file if you ask for it.

## 0.5.1

- Web: every episode after the first played the first one's audio. Each now plays its own.
- Web: runs as WebAssembly where the browser can, which starts faster and uses less CPU.
- Desktop: choosing episodes quickly after one another could leave the player loading forever.
- Desktop: losing the connection no longer counts as the end of the episode. It keeps its place, isn't marked played, and the queue doesn't move on.
- An episode that can't be played says so, with "Try again". Before, nothing told you.
- The episode you choose shows in the player at once, not only when it has loaded, and lists highlight the one in the player.
- Switching episodes while one loads can no longer save one episode's position to another.

## 0.5.0

First release: Android, Windows, macOS, Linux and the web.

- Finds ads in downloaded episodes on your device, and skips them: inserted ads and ads read
  by the hosts. You can undo a skip, correct what it found, and mark what it missed.
- Search, subscriptions, queue, automatic downloads, chapters, sleep timer, per-podcast
  settings, OPML import and export, and gpodder sync.
- Web version, with ad detection as an optional download.
- On tablets, desktops and other wide windows, the player stays open beside the lists.
- Ad detection now loads on 32-bit devices.
- Fixed: a streamed episode could lose its place if you started another one, or skipped
  back or forward, before playing it after a restart.
