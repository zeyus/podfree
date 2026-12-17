import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:podfree/about/licenses.dart';

void main() {
  test("the app's license is the repository's LICENSE", () {
    expect(appLicense, File('../LICENSE').readAsStringSync().trimRight());
  });

  test('the Rust crate licenses are bundled', () {
    final list = jsonDecode(
      File('assets/licenses/rust.json').readAsStringSync(),
    ) as List;
    final crates = {for (final e in list) ...(e as Map)['packages'] as List};
    expect(crates, containsAll(['symphonia', 'rubato', 'tract-onnx']));
    expect(crates, isNot(contains('podfree_core')));
  });
}
