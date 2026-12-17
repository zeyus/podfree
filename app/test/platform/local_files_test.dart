import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:podfree/platform/browser.dart';
import 'package:podfree/platform/local_files.dart';
import 'package:podfree/ui/widgets.dart' show fileBytes;

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('podfree_files'));
  tearDown(() => dir.deleteSync(recursive: true));

  test('reads parts of a file; a missing one counts as nothing', () async {
    final path = '${dir.path}/a b.mp3';
    File(path).writeAsBytesSync([1, 2, 3, 4, 5]);
    final gone = '${dir.path}/gone.mp3';
    expect(await localFileExists(path), isTrue);
    expect(await localFileExists(gone), isFalse);
    expect(await readLocalFile(path, 1, 3), [2, 3, 4]);
    expect(await readLocalFile(path, 3, 10), [4, 5]);
    expect((await localFileUri(path)).toFilePath(), path);
    expect(await fileBytes([path, gone]), 5);
  });

  test('the apps load addresses as they are', () {
    final uri = Uri.parse('http://example.com/feed');
    expect(loadable(uri), uri);
  });
}
