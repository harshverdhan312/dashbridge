import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:smart_connect/core/enums/dashboard_mode.dart';
import 'package:smart_connect/presentation/secondary/about_diagnostics_screen.dart';
import 'package:smart_connect/state/ble_providers.dart';
import 'package:smart_connect/state/navigation_provider.dart';
import 'package:smart_connect/state/settings_provider.dart';

class SecondarySettingsScreen extends ConsumerWidget {
  const SecondarySettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final paired = ref.watch(pairedDeviceProvider);

    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFF0A0D14),
        title: const Text('Display Settings'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'VEHICLE MODE',
            style: TextStyle(
              color: Color(0xFF40C4FF),
              fontSize: 12,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
          SegmentedButton<DashboardMode>(
            segments: const [
              ButtonSegment<DashboardMode>(
                value: DashboardMode.motorcycle,
                icon: Icon(Icons.two_wheeler),
                label: Text('Motorcycle'),
              ),
              ButtonSegment<DashboardMode>(
                value: DashboardMode.car,
                icon: Icon(Icons.directions_car),
                label: Text('Car'),
              ),
            ],
            selected: <DashboardMode>{settings.dashboardMode},
            onSelectionChanged: (sel) {
              ref.read(settingsProvider.notifier).setDashboardMode(sel.first);
            },
          ),
          const SizedBox(height: 20),
          SwitchListTile(
            title: const Text('Hide notification body while riding'),
            subtitle: const Text('Show app and sender only on toast banners'),
            value: settings.hideNotificationBodyWhileRiding,
            onChanged: (v) =>
                ref.read(settingsProvider.notifier).setHideNotificationBody(v),
          ),
          ListTile(
            title: const Text('Notification Banner Duration'),
            subtitle: Text('${settings.notificationBannerSeconds} seconds'),
            trailing: DropdownButton<int>(
              value: settings.notificationBannerSeconds,
              items: const [4, 6, 8, 10]
                  .map((s) => DropdownMenuItem(value: s, child: Text('${s}s')))
                  .toList(),
              onChanged: (v) {
                if (v != null) {
                  ref
                      .read(settingsProvider.notifier)
                      .setBannerDurationSeconds(v);
                }
              },
            ),
          ),
          SwitchListTile(
            title: const Text('Auto-Reconnect on BLE Drop'),
            subtitle: const Text('Exponential backoff reconnection to Primary'),
            value: settings.autoReconnectEnabled,
            onChanged: (v) =>
                ref.read(settingsProvider.notifier).setAutoReconnect(v),
          ),
          SwitchListTile(
            title: const Text('OLED Burn-In Protection'),
            subtitle: const Text('Subtle periodic pixel-shift on dashboard HUD'),
            value: settings.oledBurnInProtection,
            onChanged: (v) =>
                ref.read(settingsProvider.notifier).setOledBurnInProtection(v),
          ),
          const Divider(height: 28),
          ListTile(
            leading: const Icon(Icons.wifi, color: Color(0xFF40C4FF)),
            title: const Text('Connect to Primary Hotspot Wi-Fi'),
            onTap: () => ref.read(navigationBridgeProvider).openWifiSettings(),
          ),
          ListTile(
            leading: const Icon(Icons.battery_saver, color: Color(0xFF00E676)),
            title: const Text('Disable Battery Optimization'),
            subtitle: const Text('Prevents Android Doze from pausing GPS/BLE'),
            onTap: () => ref
                .read(navigationBridgeProvider)
                .requestIgnoreBatteryOptimizations(),
          ),
          ListTile(
            leading: const Icon(Icons.info_outline, color: Color(0xFFB0BEC5)),
            title: const Text('About & BLE Diagnostics'),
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
