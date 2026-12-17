// Runs the real Rust core through flutter_rust_bridge with the model bundled in
// assets/models. `flutter test` builds the native library via the build hook into
// build/native_assets; apps find it next to the executable, tests need the path.
import 'dart:io';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart'
    show ExternalLibrary;
import 'package:flutter_test/flutter_test.dart';
import 'package:podfree/analysis/ad_analyzer.dart';
import 'package:podfree/src/rust/frb_generated.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  if (!Platform.isLinux) return; // the library path below is Linux's
  late NativeAdAnalyzer analyzer;

  setUpAll(() async {
    await RustLib.init(
      externalLibrary: ExternalLibrary.open(
        'build/native_assets/linux/libpodfree_core.so',
      ),
    );
    analyzer = await NativeAdAnalyzer.load(rootBundle);
  });

  test('analyses an audio file end to end', () async {
    final updates = await analyzer
        .analyze('rust/tests/fixtures/clip.wav')
        .toList();
    expect(updates, isNotEmpty);
    expect(updates.last.progress, 1.0);
    expect(updates.last.segments, isNotNull);
    final progress = updates.map((u) => u.progress).toList();
    expect(progress, orderedEquals([...progress]..sort()));
    expect(analyzer.modelId, hasLength(12));
  });

  test('unreadable files end the stream with an error', () async {
    await expectLater(
      analyzer.analyze('rust/tests/fixtures/does-not-exist.mp3').toList(),
      throwsA(predicate((e) => '$e'.contains('No such file'))),
    );
  });
}
