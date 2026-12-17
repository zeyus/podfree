import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../settings/app_settings.dart';
import '../state/providers.dart';
import '../sync/gpodder_client.dart';
import 'widgets.dart';

/// Sign in to a gpodder.net-compatible server (API v2), sync now, sign out.
class SyncScreen extends ConsumerStatefulWidget {
  const SyncScreen({super.key});

  static Route<void> route() =>
      MaterialPageRoute(builder: (_) => const SyncScreen());

  @override
  ConsumerState<SyncScreen> createState() => _SyncScreenState();
}

class _SyncScreenState extends ConsumerState<SyncScreen> {
  final _server = TextEditingController();
  final _user = TextEditingController();
  final _password = TextEditingController();
  var _busy = false;
  var _hidePassword = true;
  String? _error;

  @override
  void dispose() {
    _server.dispose();
    _user.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() job) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await job();
    } on GpodderException catch (e) {
      _error = e.message;
    } on FormatException catch (e) {
      _error = e.message;
    } on Object catch (e) {
      _error = '$e';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _connect() => _run(() async {
    final account = SyncAccount(
      _server.text.trim(),
      _user.text.trim(),
      _password.text,
    );
    GpodderClient.normalizeServer(account.server); // throws if malformed
    final sync = ref.read(syncServiceProvider);
    await sync.verify(account);
    await ref.read(settingsProvider).setSyncAccount(account);
    _password.clear();
    sync.start();
  });

  Future<void> _disconnect() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Stop syncing?'),
        content: const Text(
          'Nothing is deleted here or on the server; this device just stops '
          'sending and receiving changes.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Stop syncing'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await ref.read(settingsProvider).setSyncAccount(null);
    ref.read(syncServiceProvider).start(); // stops the timer
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.read(settingsProvider);
    final account = settings.syncAccount;
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Sync')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            'Keep subscriptions, positions and played episodes in step with '
            'other apps (AntennaPod, gPodder, …) through a gpodder.net-compatible '
            'server, such as one you host yourself.',
            style: t.bodyMedium,
          ),
          const SizedBox(height: 24),
          if (account == null) ...[
            TextField(
              controller: _server,
              decoration: const InputDecoration(
                labelText: 'Server',
                hintText: 'https://gpodder.example.com',
                border: OutlineInputBorder(),
              ),
              keyboardType: TextInputType.url,
              autocorrect: false,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _user,
              decoration: const InputDecoration(
                labelText: 'Username',
                border: OutlineInputBorder(),
              ),
              autocorrect: false,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _password,
              obscureText: _hidePassword,
              decoration: InputDecoration(
                labelText: 'Password',
                helperText: 'An app password, if your server has them',
                border: const OutlineInputBorder(),
                suffixIcon: IconButton(
                  tooltip: _hidePassword ? 'Show' : 'Hide',
                  icon: Icon(
                    _hidePassword ? Icons.visibility : Icons.visibility_off,
                  ),
                  onPressed: () =>
                      setState(() => _hidePassword = !_hidePassword),
                ),
              ),
              onSubmitted: (_) => _connect(),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              icon: _busy
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.login),
              label: const Text('Connect'),
              onPressed: _busy ? null : _connect,
            ),
          ] else ...[
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.cloud_done_outlined),
              title: Text(account.username),
              subtitle: Text(account.server),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                settings.lastSyncError.isEmpty
                    ? Icons.sync
                    : Icons.sync_problem,
                color: settings.lastSyncError.isEmpty ? null : scheme.error,
              ),
              title: Text(switch (settings.lastSync) {
                null => 'Not synced yet',
                final at =>
                  'Last sync ${formatDate(at)} '
                      '${TimeOfDay.fromDateTime(at).format(context)}',
              }),
              subtitle: settings.lastSyncError.isEmpty
                  ? (settings.lastSyncSummary.isEmpty
                        ? null
                        : Text(settings.lastSyncSummary))
                  : Text(
                      settings.lastSyncError,
                      style: TextStyle(color: scheme.error),
                    ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                FilledButton.icon(
                  icon: _busy
                      ? const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.sync),
                  label: const Text('Sync now'),
                  onPressed: _busy
                      ? null
                      : () => _run(ref.read(syncServiceProvider).sync),
                ),
                const SizedBox(width: 12),
                TextButton(
                  onPressed: _busy ? null : _disconnect,
                  child: const Text('Stop syncing'),
                ),
              ],
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 16),
            Text(_error!, style: TextStyle(color: scheme.error)),
          ],
          const SizedBox(height: 24),
          Text(
            'Syncs at startup, with each feed check, and a minute after you '
            'pause. The password is kept in this app\'s private storage.',
            style: t.bodySmall,
          ),
        ],
      ),
    );
  }
}
