import 'dart:convert';

import 'package:flutter/foundation.dart'
    show LicenseEntryWithLineBreaks, LicenseRegistry;
import 'package:flutter/services.dart' show rootBundle;

const appName = 'podfree';
const legalese = '© 2026 zeyus · MIT License (the model: CC BY-NC-SA 4.0)';

/// The app's own license (the repository's `LICENSE`; a test keeps them the
/// same).
const appLicense = r'''MIT License

Copyright (c) 2026 zeyus

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.''';

/// Where the ad detection model's knowledge comes from, and its license (see
/// assets/models/LICENSE.md).
const modelNotice =
    'The ad detection model runs on this device. It is licensed under '
    'CC BY-NC-SA 4.0 (non-commercial), unlike the app. It was trained with '
    'community labels from SponsorBlock (https://sponsor.ajay.app), used '
    'under CC BY-NC-SA 4.0, and with labels from comparing downloads of the '
    'same episode. The app makes no SponsorBlock lookups. Its '
    'audio encoder was distilled from OpenAI Whisper (tiny), MIT License, '
    'Copyright (c) 2022 OpenAI.';

/// Adds the app's, the model's and the Rust core's licenses to Flutter's
/// license page. Lazy: nothing is read until the page is opened.
void registerLicenses() {
  LicenseRegistry.addLicense(() async* {
    yield const LicenseEntryWithLineBreaks([appName], appLicense);
    yield const LicenseEntryWithLineBreaks([
      '$appName ad detection model',
    ], modelNotice);
    final raw = await rootBundle.loadString('assets/licenses/rust.json');
    for (final e in jsonDecode(raw) as List) {
      final m = e as Map<String, Object?>;
      yield LicenseEntryWithLineBreaks(
        (m['packages']! as List).cast<String>(),
        m['text']! as String,
      );
    }
  });
}
