import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:smart_connect/state/notification_provider.dart';
import 'package:smart_connect/state/settings_provider.dart';

class NotificationAppsScreen extends ConsumerStatefulWidget {
  const NotificationAppsScreen({super.key});

  @override
  ConsumerState<NotificationAppsScreen> createState() =>
      _NotificationAppsScreenState();
}

class _NotificationAppsScreenState extends ConsumerState<NotificationAppsScreen>
    with WidgetsBindingObserver {
  String _filterQuery = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Future.microtask(() async {
      await ref.read(notificationProvider.notifier).refreshPrimaryPreferences();
      await ref.read(notificationProvider.notifier).loadInstalledApps();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.read(notificationProvider.notifier).refreshPrimaryPreferences();
    }
  }

  @override
  Widget build(BuildContext context) {
    final notifState = ref.watch(notificationProvider);
    final settings = ref.watch(settingsProvider);

    final filteredApps = notifState.installedApps.where((app) {
      if (_filterQuery.isEmpty) return true;
      final q = _filterQuery.toLowerCase();
      return app.appName.toLowerCase().contains(q) ||
          app.packageName.toLowerCase().contains(q);
    }).toList();

    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFF0A0D14),
        title: const Text('Notification Mirroring'),
        actions: [
          IconButton(
            tooltip: 'Send Test WhatsApp Notification',
            icon: const Icon(Icons.science),
            onPressed: () async {
              await ref
                  .read(notificationProvider.notifier)
                  .sendTestWhatsAppNotification();
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Simulated WhatsApp notification emitted.'),
                  ),
                );
              }
            },
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: notifState.isListenerAccessGranted
                  ? const Color(0xFF0E1D17)
                  : const Color(0xFF2B1C0B),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: notifState.isListenerAccessGranted
                    ? const Color(0xFF00E676)
                    : const Color(0xFFFFAB00),
              ),
            ),
            child: Row(
              children: [
                Icon(
                  notifState.isListenerAccessGranted
                      ? Icons.check_circle
                      : Icons.notifications_off,
                  color: notifState.isListenerAccessGranted
                      ? const Color(0xFF00E676)
                      : const Color(0xFFFFAB00),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    notifState.isListenerAccessGranted
                        ? 'Notification Listener Access is ENABLED.'
                        : 'Enable "Smart Connect Notification Bridge" in Android settings.',
                    style: const TextStyle(color: Colors.white, fontSize: 13),
                  ),
                ),
                ElevatedButton(
                  onPressed: () => ref
                      .read(notificationProvider.notifier)
                      .openNotificationAccessSettings(),
                  child: Text(
                    notifState.isListenerAccessGranted ? 'Settings' : 'Enable',
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          SwitchListTile(
            title: const Text('Enable Notification Mirroring'),
            subtitle: const Text('Forward allowlisted notifications over BLE'),
            value: settings.mirroringEnabled,
            onChanged: (v) => ref
                .read(notificationProvider.notifier)
                .setMirroringEnabled(v),
          ),
          const SizedBox(height: 8),
          TextField(
            onChanged: (v) => setState(() => _filterQuery = v.trim()),
            style: const TextStyle(color: Colors.white),
            decoration: InputDecoration(
              hintText: 'Search installed apps (e.g., WhatsApp, Telegram)',
              prefixIcon: const Icon(Icons.search),
              filled: true,
              fillColor: const Color(0xFF12161F),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
          const SizedBox(height: 12),
          if (filteredApps.isEmpty)
            const Padding(
              padding: EdgeInsets.all(20),
              child: Center(
                child: Text(
                  'No matching apps found.',
                  style: TextStyle(color: Color(0xFF78909C)),
                ),
              ),
            )
          else
            for (final app in filteredApps)
              CheckboxListTile(
                title: Text(app.appName,
                    style: const TextStyle(color: Colors.white)),
                subtitle: Text(
                  app.packageName,
                  style: const TextStyle(color: Color(0xFF78909C), fontSize: 12),
                ),
                value: notifState.allowedPackages.contains(app.packageName),
                onChanged: (checked) {
                  if (checked != null) {
                    ref
                        .read(notificationProvider.notifier)
                        .togglePackageAllowed(app.packageName, checked);
                  }
                },
              ),
        ],
      ),
    );
  }
}
