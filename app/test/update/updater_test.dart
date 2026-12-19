import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:podfree/settings/app_settings.dart';
import 'package:podfree/update/app_update.dart';
import 'package:podfree/update/updater.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _apk = utf8.encode('the new app');

/// As GitHub's API answers (the parts that are used).
Map<String, Object?> release(String version, {List<int>? apk}) => {
  'tag_name': 'v$version',
  'body':
      '\n- One thing.\n- Another.\n\n\n'
      'How to install each file: https://github.com/zeyus/podfree#download\n',
  'assets': [
    for (final name in [
      'android-arm64-v8a.apk',
      'android-armeabi-v7a.apk',
      'linux-x64.tar.gz',
    ])
      {
        'name': 'podfree-$version-$name',
        'browser_download_url': 'https://example.com/$version/$name',
        'size': 11,
        'digest': 'sha256:${sha256.convert(apk ?? _apk)}',
      },
  ],
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('a release', () {
    test('has the file for this device, and its notes', () {
      final u = AppUpdate.fromRelease(release('0.7.0'), 'armeabi-v7a')!;
      expect(u.version, '0.7.0');
      expect(u.url, 'https://example.com/0.7.0/android-armeabi-v7a.apk');
      expect(u.sha256, '${sha256.convert(_apk)}');
      expect(u.notes, '• One thing.\n• Another.');
      final again = AppUpdate.decode(u.encode())!;
      expect(again.encode(), u.encode());
    });

    test('without one is no update', () {
      expect(AppUpdate.fromRelease(release('0.7.0'), 'x86_64'), isNull);
      expect(
        AppUpdate.fromRelease({
          ...release('0.7.0'),
          'tag_name': 'v0.7.0-beta.1',
        }, 'arm64-v8a'),
        isNull,
      );
      expect(AppUpdate.fromRelease({'message': 'Not Found'}, 'x86_64'), isNull);
      expect(AppUpdate.decode('{"version":1}'), isNull);
      expect(AppUpdate.decode('nonsense'), isNull);
    });

    test('is compared by number', () {
      bool newer(String a, String b) =>
          AppUpdate(version: a, url: '', size: 0, sha256: '').isNewerThan(b);
      expect(newer('0.6.10', '0.6.9'), isTrue);
      expect(newer('1.0.0', '0.9.9'), isTrue);
      expect(newer('0.6.2', '0.6.2'), isFalse);
      expect(newer('0.6.1', '0.6.2'), isFalse);
    });
  });

  group('the updater', () {
    late Directory tmp;
    late AppSettings settings;
    late DateTime now;
    late int asked, downloads;
    late List<String> opened;
    late http.Response Function() answer;
    late List<int> served;

    Updater make({String installed = '0.6.2'}) {
      final u = Updater(
        settings: settings,
        client: MockClient((_) async {
          asked++;
          return answer();
        }),
        installed: installed,
        abi: 'arm64-v8a',
        folder: Directory('${tmp.path}/updates'),
        download: (u, to, progress) async {
          downloads++;
          progress(0.5);
          await to.writeAsBytes(served);
        },
        open: (f) async {
          opened.add(await f.readAsString());
          return true;
        },
        now: () => now,
      );
      addTearDown(u.dispose);
      return u;
    }

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      settings = await AppSettings.load(testing: true);
      addTearDown(settings.dispose);
      tmp = await Directory.systemTemp.createTemp('podfree-update');
      addTearDown(() => tmp.delete(recursive: true));
      now = DateTime(2027);
      asked = downloads = 0;
      opened = [];
      served = _apk;
      answer = () => http.Response(jsonEncode(release('0.7.0')), 200);
    });

    test('looks once a day, and remembers what it found', () async {
      await make().start();
      expect(asked, 1);
      now = now.add(const Duration(hours: 23));
      final u = make();
      await u.start();
      expect(asked, 1);
      expect(u.status.value.phase, UpdatePhase.available);
      expect(u.status.value.update!.version, '0.7.0');
      now = now.add(const Duration(hours: 2));
      await u.checkIfDue();
      expect(asked, 2);
    });

    test(
      "doesn't look by itself when that's off, but does when asked",
      () async {
        await settings.setCheckUpdates(false);
        final u = make();
        await u.start();
        expect(asked, 0);
        await u.check();
        expect(u.status.value.update, isNotNull);
      },
    );

    test('a failed look is quiet, unless asked for, and is repeated', () async {
      answer = () => http.Response('{"message":"rate limit"}', 403);
      final u = make();
      await u.start();
      expect(u.status.value.phase, UpdatePhase.none);
      expect(u.status.value.error, isNull);
      await u.check();
      expect(u.status.value.error, isNotNull);
      answer = () => http.Response(jsonEncode(release('0.7.0')), 200);
      await u.checkIfDue();
      expect(u.status.value.phase, UpdatePhase.available);
      expect(u.status.value.error, isNull);
    });

    test('the installed version is no update', () async {
      answer = () => http.Response(jsonEncode(release('0.6.2')), 200);
      final u = make();
      await u.start();
      expect(u.status.value.phase, UpdatePhase.none);
      expect(settings.foundUpdate, isEmpty);
    });

    test('downloads, checks and opens it, once', () async {
      final u = make();
      await u.start();
      final phases = <UpdatePhase>{};
      u.status.addListener(() => phases.add(u.status.value.phase));
      await u.getAndInstall();
      expect(phases, {UpdatePhase.downloading, UpdatePhase.ready});
      expect(opened, ['the new app']);
      // Cancelled in the installer, and the app restarted: still here.
      final again = make();
      await again.start();
      expect(again.status.value.phase, UpdatePhase.ready);
      await again.getAndInstall();
      expect(downloads, 1);
      expect(opened, hasLength(2));
    });

    test('a file that is not the released one is never opened', () async {
      served = utf8.encode('something else');
      final u = make();
      await u.start();
      await u.getAndInstall();
      expect(u.status.value.phase, UpdatePhase.available);
      expect(u.status.value.error, isNotNull);
      expect(opened, isEmpty);
      expect(u.folder.listSync(), isEmpty);
      served = _apk;
      await u.getAndInstall();
      expect(opened, ['the new app']);
    });

    test('once installed, its file is deleted', () async {
      final u = make();
      await u.start();
      await u.getAndInstall();
      expect(u.folder.listSync(), hasLength(1));
      final after = make(installed: '0.7.0');
      await after.start();
      expect(after.status.value.phase, UpdatePhase.none);
      expect(after.folder.existsSync(), isFalse);
      expect(settings.foundUpdate, isEmpty);
    });

    test('only the choice is backed up, not the state', () async {
      await make().start();
      expect(settings.toBackup().keys.where((k) => k.contains('pdate')), [
        'app.checkUpdates',
      ]);
    });
  });
}
