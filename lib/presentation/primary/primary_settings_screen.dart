import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:smart_connect/presentation/secondary/about_diagnostics_screen.dart';
import 'package:smart_connect/state/ble_providers.dart';
import 'package:smart_connect/state/navigation_provider.dart';

class PrimarySettingsScreen extends ConsumerWidget {
  const PrimarySettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final paired = ref.watch(pairedDeviceProvider);

    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFF0A0D14),
        title: const Text('Controller Settings'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          ListTile(
            leading: const Icon(Icons.wifi_tethering, color: Color(0xFF00E676)),
            title: const Text('Mobile Hotspot Settings'),
            subtitle: const Text('Share cellular internet with Secondary display'),
            onTap: () =>
                ref.read(navigationBridgeProvider).openHotspotSettings(),
          ),
          ListTile(
            leading: const Icon(Icons.battery_saver, color: Color(0xFF40C4FF)),
            title: const Text('Disable Battery Optimization'),
            subtitle: const Text(
              'Keeps BLE server & NotificationListener alive while pocketed',
            ),
            onTap: () => ref
                .read(navigationBridgeProvider)
                .requestIgnoreBatteryOptimizations(),
          ),
          ListTile(
            leading: const Icon(Icons.monitor_heart, color: Color(0xFFB0BEC5)),
            title: const Text('About & BLE Packet Diagnostics'),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const AboutDiagnosticsScreen(),
              ),
            ),
          ),
          const Divider(height: 28),
          if (paired != null)
            ListTile(
              leading: const Icon(Icons.link_off, color: Color(0xFFFF5252)),
              title: Text('Unpair ${paired.displayName}'),
              onTap: () async {
                await ref.read(pairedDeviceProvider.notifier).unpair();
                if (context.mounted) Navigator.of(context).pop();
              },
            ),
          ListTile(
            leading: const Icon(Icons.swap_horiz, color: Color(0xFFFFAB00)),
            title: const Text('Switch Device Role'),
            onTap: () async {
              await ref.read(roleProvider.notifier).resetRole();
              if (context.mounted) {
                Navigator.of(context).popUntil((r) => r.isFirst);
              }
            },
          ),
        ],
      ),
    );
  }
}
