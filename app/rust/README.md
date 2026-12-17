# podfree_core

On-device ad detection for the Podfree app, written in Rust and called from Dart through
[flutter_rust_bridge](https://github.com/fzyzcjy/flutter_rust_bridge). The library is built by
the app's Native Assets build hook (`app/hook/build.dart`), so `flutter run`, `flutter build`
and `flutter test` compile it automatically. No CMake or Gradle changes are needed.

```
audio file ──symphonia──▶ PCM ──downmix, rubato FFT──▶ 16 kHz mono
   ──encoder.onnx (tract), 60 s chunks + 2 s context (CNN) or whole 30 s windows
     + 0.5 s lookahead (student)──▶ per-0.5 s embeddings + frame energy
   ──sequence.onnx, whole episode──▶ P(content / sponsor / selfpromo) per 0.5 s
   ──postprocess (hysteresis, merge, min length, snap to pauses)──▶ skip segments
```

| Module | Role |
| --- | --- |
| `audio` | Decodes MP3, AAC/M4A, Ogg Vorbis, FLAC, WAV and ALAC. Downmixes stereo like ffmpeg's `-ac 1`, the way the training features were made. Resamples to 16 kHz and streams the result. |
| `model` | Reads `model.json` and runs both ONNX graphs with tract (pure Rust; no C++ runtime to ship). |
| `analyzer` | Implements the streaming contract, which matches `export.run_streaming` in Python. Memory stays bounded, at about one minute of audio. Windowed encoders (`window_steps` > 1 in `model.json`, the distilled whisper student) take no context: chunks start at whole windows, the last one is zero-padded to a window, and each chunk is followed by `lookahead_steps` of the next audio for its last log-mel frames. tract gets the encoder's input length as `K × window + lookahead`, so it can split it into windows. |
| `postprocess` | Line-for-line port of `ml/podfree_ml/postprocess.py`. |
| `api` | The surface Dart sees: `AdDetector.load / analyze` (a progress stream), plus `CancelToken`. Behind the default feature `bridge`. |
| `web/` | A separate crate: the core for browsers, as WebAssembly without the bridge (`melos run app:web:detector`). |

Opus is not supported: symphonia has no Opus decoder. Such episodes fail with an error that the
app shows, and SponsorBlock data still applies to them.

## Tests

```sh
melos run rust:test     # unit tests + golden tests against the Python reference
melos run rust:golden   # regenerate tests/fixtures after changing model/post-processing code
melos run rust:gen      # regenerate the Dart bindings after changing src/api
```

The golden tests check four things:
- Streaming inference matches a single PyTorch pass (max |Δp| < 1e-4).
- Post-processing gives the same segments as Python.
- MP3/AAC decoding matches ffmpeg in level and timing (within 30 ms).
- Cancellation and bad input are handled as errors, not panics.

The fixtures come from a tiny seeded model, which keeps them small (about 2 MB).

## Benchmark

```sh
melos run rust:bench -- /path/to/episode.mp3
```

Reference: a 63-minute, 128 kbps stereo MP3 on a desktop Ryzen takes 7.3 s in total (3.6 s
decode/resample and 3.7 s inference, on one thread). That is about 520× real time, with a peak
RSS of 54 MiB.

On an Android device (`adb devices` must list it), using the NDK's clang as the linker:

```sh
NDK=$ANDROID_HOME/ndk/<version>
export CARGO_TARGET_AARCH64_LINUX_ANDROID_LINKER=$NDK/toolchains/llvm/prebuilt/linux-x86_64/bin/aarch64-linux-android24-clang
cargo build --release --example bench --target aarch64-linux-android
adb push target/aarch64-linux-android/release/examples/bench ../assets/models /data/local/tmp/
adb push episode.mp3 /data/local/tmp/
adb shell 'cd /data/local/tmp && ./bench models episode.mp3'
```
