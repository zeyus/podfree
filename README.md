# podfree

Ad-free podcast experience

<p align="center">
    <img src="src-res/App-logo-640h.png" alt="The podfree logo, a stylized bird in flight wearing headphones">
</p>

A podcast player that works wherever you are. It uses a machine learning model trained on a bunch of podcasts for ad detection and does a good job at finding and skipping them.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="src-res/screenshots/player-dark.png">
    <img src="src-res/screenshots/player-light.png" width="280" alt="The player on a phone, with the ads marked on the timeline">
  </picture>
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="src-res/screenshots/library-dark.png">
    <img src="src-res/screenshots/library-light.png" width="280" alt="The library on a phone">
  </picture>
</p>
<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="src-res/screenshots/desktop-dark.png">
    <img src="src-res/screenshots/desktop-light.png" width="800" alt="The desktop layout: a podcast with the player beside it">
  </picture>
</p>

<sub>The podcasts and episodes in the screenshots are not real - but the screenshots are real ;)</sub>

## Features

- Search and subscribe to your favorite podcasts
  - Also supports subscribing to podcasts via RSS feed
- Automatic ad and sponsored content skipping
- Offline playback and ad detection
- Automatic downloads, queue management
- Per-podcast settings
- Import / Export OPML for managing your subscriptions between apps
- Back up and restore everything (podcasts, queue, progress, settings), also on another device or in the web version
- Connect to your gpodder compatible service to synchronize your subscriptions and playback progress
- No trackers / analytics / ads (this applies to the application, the podcasts are fetched from external servers, and as such might contain ads or trackers)
- Automatic updates on Android (can be turned off, may not work after 2027, we will see)
- Cross-platform: Linux, Windows, macOS, Android. iOS is possible, but you would need to build it yourself for the moment


## Download

Get the latest version from the [releases page](https://github.com/zeyus/podfree/releases/latest), or [try it in your browser](https://zeyus.com/podfree/) first ([with some limitations](#web-version)).

| System | File | Good to know |
| --- | --- | --- |
| Android | `…-android-arm64-v8a.apk` | The right one for nearly every phone. Use `armeabi-v7a` for old 32-bit phones |
| Windows | `…-windows-x64.zip` | Unzip it and run `podfree.exe`. Windows may warn that it doesn't know the app |
| macOS | `…-macos.zip` | It isn't notarised: open it once, then allow it in System Settings → Privacy & Security |
| Linux | `…-linux-x64.tar.gz` | Needs libmpv (`libmpv2` on Debian and Ubuntu, `mpv` on Arch) |
| Your own web server | `…-web.zip` | For the root of a site, over https |


## Some details about the ad detection

The ad detection is trained on data initially from [SponsorBlock](https://github.com/ajayyy/SponsorBlock) for labelling podcasts. Podcasts were also downloaded from feeds in different regions and compared to a reference version to find Dynamic Ad Insertion (DAI) advertising. In addition, after initial training, hundreds of ad sections were manually judged and clipped to the correct length for model improvement. I did this for podcasts in English, Danish and Spanish, and the model should generalise fairly well.

The model itself uses a small neural network in two parts, about 2.2 million parameters in total (just under 10 MB), which is small enough to run on a phone:

1. **An audio encoder** turns every half second of sound into a set of numbers describing it. It's a small transformer that was distilled from [Whisper](https://github.com/openai/whisper) (tiny), OpenAI's speech recognition model: it learned to imitate Whisper's internal representation of speech, at a fraction of the cost. It doesn't write a transcript, but it picks up enough of how things are said to help with ads read by the hosts themselves, which otherwise sound just like the rest of the show. Loudness, dynamics and the frequency spectrum are added alongside, as inserted ads are often mixed differently from the show around them.
2. **A sequence model** (a temporal convolutional network) then looks at the whole episode and decides, for every half second, whether it's content, an ad or self-promotion. It takes several minutes on either side into account, and compares the sound to the episode's own average, so it isn't thrown off by how a particular show is produced.

The result is then cleaned up: a skip has to start somewhere the model is very sure (95%), it's extended for as long as the model still leans towards an ad, very short ones are dropped, and the edges are moved to a nearby pause so that words aren't cut off. If the model suspects an ad but isn't sure enough, nothing is skipped. The player asks "Is this an ad?" instead.

### How well does it work?

Measured with the app's settings, on shows that were kept out of the training data:

| Language | Ad time found | Content skipped by mistake, per hour |
| --- | --- | --- |
| English | 76–93%, depending on the set of shows | 6–9 seconds |
| Spanish | 81% | about 2 seconds |
| Danish | 84% | about 30 seconds (mostly intros and outros with music) |

The Danish and Spanish numbers come from a small set of episodes, so take them as an indication. Inserted ads are the easy part (99% in English), ads read by the hosts are harder (73–91%). Other languages haven't been checked by ear, and early tests found far fewer of their host-read ads.

When it gets one wrong, you can undo the skip, mark something as "not an ad", adjust where an ad starts and ends, or mark one that was missed. Your marks stay on your device unless you export them.

### Privacy and performance

- Everything runs on your device. No audio is uploaded, and the app doesn't look anything up in SponsorBlock; that was only used for training.
- On Android, the app asks GitHub once a day whether there's a new version. You can turn that off in the settings.
- Episodes need to be downloaded for ads to be found, streamed episodes are played as they are.
- Each download is analysed once. A 43 minute episode takes about 8 seconds on a desktop computer (about 15 seconds in a browser), and it will take longer on a phone.

The engine that runs the model is written in Rust ([app/rust](app/rust)), and the training pipeline is in [ml](ml/README.md), if you want the full story.

## Web version

You can [try out the app](https://zeyus.com/podfree/) in a web-browser to see if you like it. There are some limitations, though:

- Some podcasts will not allow you to subscribe from the browser (about 75% work)
- Ad detection will not work for all podcasts in the browser (~40% work)

These restrictions only apply to the web version, the desktop and mobile apps will work as expected.


## Disclaimer

This project was mostly vibe-coded. I'm not proud of that. The idea (by that I mean, the pipeline, training, data sources, features), and the vector logo is all by me, as well as bits and pieces of code reused from my other flutter/dart projects, but most of the code was generated. I understand if you want nothing to do with it.


## License

### ML Model

The ML Model, and therefore anything including it, is licensed under the CC BY-NC-SA 4.0 (non-commercial) - see the [model's license](app/assets/models/LICENSE.md) file for details.

### App and pipeline code

This project is licensed under the MIT License - see the [LICENSE](LICENSE) file for details.

## Acknowledgements

- [SponsorBlock](https://sponsor.ajay.app): the crowd-sourced segments that the model learned from, used under [CC BY-NC-SA 4.0](https://github.com/ajayyy/SponsorBlock/wiki/Database-and-API-License)
- [Whisper](https://github.com/openai/whisper): the audio encoder was distilled from it
- [AntennaPod](https://github.com/AntennaPod/AntennaPod): My favorite podcast player app, and the UI choices are inspired by AntennaPod's UI
