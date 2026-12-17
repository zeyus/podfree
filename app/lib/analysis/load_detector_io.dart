import 'package:flutter/services.dart' show rootBundle;

import '../src/rust/frb_generated.dart';
import 'ad_analyzer.dart';
import 'detector_download.dart';

/// Loads the bundled model in the Rust core.
({Future<AdAnalyzer?> analyzer, DetectorDownload? download}) loadDetector() =>
    (analyzer: _load(), download: null);

Future<AdAnalyzer?> _load() async {
  await RustLib.init();
  return NativeAdAnalyzer.load(rootBundle);
}
