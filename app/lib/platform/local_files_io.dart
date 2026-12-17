import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

FutureOr<bool> localFileExists(String path) => File(path).existsSync();

/// Throws a [FileSystemException] if it's gone, as [readLocalFile] does.
Future<int> localFileSize(String path) => File(path).length();

/// Up to [length] bytes from [start].
Future<Uint8List> readLocalFile(String path, int start, int length) async {
  final f = await File(path).open();
  try {
    await f.setPosition(start);
    return await f.read(length);
  } finally {
    await f.close();
  }
}

/// Where the player loads it from.
FutureOr<Uri> localFileUri(String path) => Uri.file(path);
