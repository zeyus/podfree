import 'dart:ffi' show Abi;
import 'dart:io';

import 'package:background_downloader/background_downloader.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../settings/app_settings.dart';
import 'updater.dart';

/// Null where the app doesn't update itself.
Future<Updater?> loadUpdater(AppSettings settings, http.Client client) async {
  if (!Platform.isAndroid) return null;
  // As build.yml names the APKs.
  final abi = switch (Abi.current()) {
    Abi.androidArm64 => 'arm64-v8a',
    Abi.androidArm => 'armeabi-v7a',
    Abi.androidX64 => 'x86_64',
    _ => null,
  };
  if (abi == null) return null;
  const directory = 'updates';
  return Updater(
    settings: settings,
    client: client,
    installed: (await PackageInfo.fromPlatform()).version,
    abi: abi,
    folder: Directory(p.join((await getTemporaryDirectory()).path, directory)),
    // Through the system, so it continues when the app isn't in front.
    download: (update, to, progress) async {
      final r = await FileDownloader().download(
        DownloadTask(
          url: update.url,
          filename: p.basename(to.path),
          directory: directory,
          baseDirectory: BaseDirectory.temporary,
          updates: Updates.statusAndProgress,
          retries: 2,
          allowPause: true,
        ),
        onProgress: progress,
      );
      if (r.status != TaskStatus.complete) {
        throw HttpException(
          '${r.status.name}: ${r.exception?.description ?? ''}',
        );
      }
    },
    open: (file) => FileDownloader().openFile(
      filePath: file.path,
      mimeType: 'application/vnd.android.package-archive',
    ),
  );
}
