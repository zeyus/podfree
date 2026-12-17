import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../about/licenses.dart';
import '../state/providers.dart';

/// "1.2.3 (build 4)", from the platform's package info.
final appVersionProvider = FutureProvider<String>((ref) async {
  final p = await PackageInfo.fromPlatform();
  return p.buildNumber.isEmpty
      ? p.version
      : '${p.version} (build ${p.buildNumber})';
});

/// The app's own icon (tool/make_icons.sh).
class AppIcon extends StatelessWidget {
  const AppIcon({required this.size, super.key});
  final double size;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(size * 0.22),
    child: Image.asset(
      'assets/icon/app.png',
      width: size,
      height: size,
      filterQuality: FilterQuality.medium,
      excludeFromSemantics: true,
    ),
  );
}

/// Version, license, where ad detection comes from, and the open-source
/// licenses of everything the app is built from.
class AboutScreen extends ConsumerWidget {
  const AboutScreen({super.key});

  static Route<void> route() =>
      MaterialPageRoute(builder: (_) => const AboutScreen());

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final version = ref.watch(appVersionProvider).value;
    final model = ref.read(analysisServiceProvider).modelId;
    final t = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('About')),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          ListTile(
            leading: const AppIcon(size: 56),
            title: Text(appName, style: t.titleLarge),
            subtitle: Text(version == null ? '' : 'Version $version'),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: Text(
              'A podcast player that skips ads. A small model finds them in '
              'the downloaded audio, on this device.',
            ),
          ),
          const Divider(),
          ListTile(
            leading: const Icon(Icons.gavel_outlined),
            title: const Text('License'),
            subtitle: const Text(
              'MIT License · the ad detection model has its own, below',
            ),
            onTap: () => showDialog<void>(
              context: context,
              builder: (context) => AlertDialog(
                title: const Text('MIT License'),
                content: const SingleChildScrollView(child: Text(appLicense)),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Close'),
                  ),
                ],
              ),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.graphic_eq),
            title: const Text('Ad detection'),
            subtitle: Text(
              '${model == null ? '' : 'Model $model. '}$modelNotice',
            ),
          ),
          ListTile(
            leading: const Icon(Icons.description_outlined),
            title: const Text('Open-source licenses'),
            subtitle: const Text(
              'The libraries podfree is built from, and their licenses',
            ),
            onTap: () => showLicensePage(
              context: context,
              applicationName: appName,
              applicationIcon: const Padding(
                padding: EdgeInsets.all(8),
                child: AppIcon(size: 64),
              ),
              applicationVersion: version,
              applicationLegalese: legalese,
            ),
          ),
        ],
      ),
    );
  }
}
