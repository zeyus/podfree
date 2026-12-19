import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:http/http.dart' as http;

import '../settings/app_settings.dart';
import 'app_update.dart';

enum UpdatePhase {
  /// Nothing newer is known.
  none,
  checking,

  /// [UpdateStatus.update] can be downloaded.
  available,
  downloading,

  /// Downloaded and checked: can be installed.
  ready,
}

class UpdateStatus {
  const UpdateStatus(this.phase, {this.update, this.progress = 0, this.error});

  final UpdatePhase phase;
  final AppUpdate? update;

  /// Of the download, 0 to 1.
  final double progress;

  /// Why the last thing asked for didn't work.
  final String? error;
}

/// Updates the app from its GitHub releases, where it was installed from a file
/// (Android). Looks for a new version about once a day, if the listener lets
/// it. Downloading and installing only happen when asked, and Android installs
/// it only if it's signed with the same key as this app.
class Updater {
  Updater({
    required this.settings,
    required this.client,
    required this.installed,
    required this.abi,
    required this.folder,
    required this.download,
    required this.open,
    this.now = DateTime.now,
  });

  final AppSettings settings;
  final http.Client client;

  /// This app's version, "1.2.3".
  final String installed;

  /// Which APK fits: "arm64-v8a".
  final String abi;

  /// Where downloaded updates are kept; nothing else is in it.
  final Directory folder;

  /// Fetches [AppUpdate.url] to a file. Throws if it can't.
  final Future<void> Function(
    AppUpdate update,
    File to,
    void Function(double) progress,
  )
  download;

  /// Hands a downloaded update to the system's installer.
  final Future<bool> Function(File) open;

  final DateTime Function() now;

  /// Elsewhere only for trying out updates, see docs/HANDOFF.md.
  static const releaseUrl = String.fromEnvironment(
    'PODFREE_RELEASE_URL',
    defaultValue: 'https://api.github.com/repos/zeyus/podfree/releases/latest',
  );

  static const interval = Duration(days: 1);

  final status = ValueNotifier(const UpdateStatus(UpdatePhase.none));
  AppLifecycleListener? _lifecycle;
  Future<void>? _checking;

  File _file(AppUpdate u) => File('${folder.path}/podfree-${u.version}.apk');

  /// Shows what an earlier run found, and keeps looking. Call once at startup.
  Future<void> start() async {
    _lifecycle = AppLifecycleListener(onResume: checkIfDue);
    final known = AppUpdate.decode(settings.foundUpdate);
    if (known != null && known.isNewerThan(installed)) {
      _show(known);
    } else {
      // Nothing, or it's what runs now.
      if (known != null) await settings.setFoundUpdate('');
      await _clean();
    }
    await checkIfDue();
  }

  /// Looks for an update if the listener wants that and it's been a day.
  Future<void> checkIfDue() async {
    if (!settings.checkUpdates) return;
    final last = settings.updateCheckedAt;
    final ago = last == null ? null : now().difference(last);
    // A time in the future: the clock was wrong.
    if (ago != null && !ago.isNegative && ago < interval) return;
    await _check(quiet: true);
  }

  /// Looks for an update now.
  Future<void> check() => _check(quiet: false);

  Future<void> _check({required bool quiet}) {
    final phase = status.value.phase;
    if (phase == UpdatePhase.downloading) return Future.value();
    return _checking ??= _look(quiet).whenComplete(() => _checking = null);
  }

  Future<void> _look(bool quiet) async {
    final before = status.value.update;
    status.value = UpdateStatus(UpdatePhase.checking, update: before);
    String? error;
    var found = before;
    try {
      final r = await client
          .get(
            Uri.parse(releaseUrl),
            headers: const {
              'Accept': 'application/vnd.github+json',
              'User-Agent': 'Podfree',
            },
          )
          .timeout(const Duration(seconds: 20));
      if (r.statusCode != 200) {
        throw HttpException('GitHub answered ${r.statusCode}');
      }
      final release = jsonDecode(utf8.decode(r.bodyBytes));
      if (release is! Map<String, Object?>) {
        throw const FormatException('Not a release');
      }
      final latest = AppUpdate.fromRelease(release, abi);
      found = latest != null && latest.isNewerThan(installed) ? latest : null;
      await settings.setFoundUpdate(found?.encode() ?? '');
      await settings.setUpdateCheckedAt(now());
    } on Object catch (e) {
      debugPrint('Could not check for updates ($e)');
      if (!quiet) error = "Couldn't check for updates. Try again later.";
    }
    _show(found, error: error);
  }

  void _show(AppUpdate? u, {String? error}) => status.value = UpdateStatus(
    u == null
        ? UpdatePhase.none
        : _file(u).existsSync()
        ? UpdatePhase.ready
        : UpdatePhase.available,
    update: u,
    error: error,
  );

  /// Downloads the update, checks the file, and opens the installer.
  Future<void> getAndInstall() async {
    await _checking;
    final UpdateStatus(:phase, :update) = status.value;
    if (update == null || phase == UpdatePhase.downloading) return;
    final file = _file(update);
    if (!file.existsSync()) {
      status.value = UpdateStatus(UpdatePhase.downloading, update: update);
      final part = File('${file.path}.part');
      try {
        await _clean();
        await folder.create(recursive: true);
        await download(
          update,
          part,
          (p) => status.value = UpdateStatus(
            UpdatePhase.downloading,
            update: update,
            progress: p.clamp(0, 1),
          ),
        );
        if (await compute(_sha256, part.path) != update.sha256) {
          throw const FormatException('Not the file that was released');
        }
        // From here on, the name says that it was checked.
        await part.rename(file.path);
      } on Object catch (e) {
        debugPrint('Could not download the update ($e)');
        if (part.existsSync()) await part.delete();
        _show(update, error: "Couldn't download it. Try again.");
        return;
      }
    }
    final opened = await open(file);
    _show(update, error: opened ? null : "Couldn't open Android's installer.");
  }

  Future<void> _clean() async {
    try {
      if (folder.existsSync()) await folder.delete(recursive: true);
    } on FileSystemException catch (e) {
      debugPrint('Could not delete old updates ($e)');
    }
  }

  void dispose() {
    _lifecycle?.dispose();
    status.dispose();
  }
}

Future<String> _sha256(String path) async =>
    (await sha256.bind(File(path).openRead()).first).toString();
