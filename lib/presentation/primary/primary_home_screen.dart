import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:smart_connect/core/enums/connection_state.dart';
import 'package:smart_connect/presentation/primary/call_permissions_screen.dart';
import 'package:smart_connect/presentation/primary/destination_search_screen.dart';
import 'package:smart_connect/presentation/primary/notification_apps_screen.dart';
import 'package:smart_connect/presentation/primary/primary_settings_screen.dart';
import 'package:smart_connect/presentation/primary/qr_scanner_screen.dart';
import 'package:smart_connect/presentation/secondary/about_diagnostics_screen.dart';
import 'package:smart_connect/state/ble_providers.dart';
import 'package:smart_connect/state/call_provider.dart';
import 'package:smart_connect/state/device_status_provider.dart';
import 'package:smart_connect/state/navigation_provider.dart';
import 'package:smart_connect/state/notification_provider.dart';

class PrimaryHomeScreen extends ConsumerWidget {
  const PrimaryHomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final roleState = ref.watch(roleProvider);
    final conn = ref.watch(bleConnectionProvider);
    final pin = ref.watch(pairingPinProvider);
    final pendingQr = ref.watch(pendingQrPairProvider);
    final paired = ref.watch(pairedDeviceProvider);
    final navState = ref.watch(navigationProvider);
    final notifState = ref.watch(notificationProvider);
    final callState = ref.watch(callProvider);
    final dualStatus = ref.watch(deviceStatusProvider);

    final isServerRunning = conn.state != BleConnectionState.disconnected;
    final activeNav = navState.session;
    final remote = dualStatus.remoteStatus;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFF0A0D14),
        title: const Text(
          'Primary Controller',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        actions: [
          IconButton(
            tooltip: 'Diagnostics & Logs',
            icon: const Icon(Icons.monitor_heart_outlined),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const AboutDiagnosticsScreen(),
              ),
            ),
          ),
          IconButton(
            tooltip: 'Settings',
            icon: const Icon(Icons.settings),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const PrimarySettingsScreen(),
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (!conn.permissionsGranted || !conn.bluetoothEnabled)
              Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFF2B1C0B),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xFFFFAB00)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.warning_amber, color: Color(0xFFFFAB00)),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        !conn.bluetoothEnabled
                            ? 'Bluetooth is OFF. Enable Bluetooth to advertise.'
                            : 'Grant BLE Advertising & Notification permissions.',
                        style: const TextStyle(color: Colors.white, fontSize: 13),
                      ),
                    ),
                    if (!conn.permissionsGranted)
                      ElevatedButton(
                        onPressed: () => ref
                            .read(bleConnectionProvider.notifier)
                            .requestPermissions(),
                        child: const Text('Grant'),
                      ),
                  ],
                ),
              ),

            // BLE Server & Pairing Card
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: const Color(0xFF12161F),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: conn.isAuthenticated
                      ? const Color(0xFF00E676)
                      : const Color(0xFF263238),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        conn.isAuthenticated
                            ? 'CONNECTED TO ${conn.peerName ?? "SECONDARY"}'
                            : 'BLE CONTROLLER (${conn.state.wireValue.toUpperCase()})',
                        style: TextStyle(
                          color: conn.isAuthenticated
                              ? const Color(0xFF00E676)
                              : const Color(0xFF40C4FF),
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        'MTU ${conn.negotiatedMtu}B',
                        style: const TextStyle(
                          color: Color(0xFF78909C),
                          fontFamily: 'monospace',
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    roleState.deviceName,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                      fontSize: 15,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    conn.isAuthenticated
                        ? 'Auto-connected cleanly over BLE.'
                        : pendingQr != null
                            ? 'QR scanned — waiting for ${pendingQr.secondaryName} to connect...'
                            : paired != null
                                ? 'Paired with ${paired.displayName} (auto-connects when both BT are ON)'
                                : 'Scan the QR code on your Secondary display to pair.',
                    style: const TextStyle(color: Color(0xFFB0BEC5), fontSize: 13),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: SizedBox(
                          height: 48,
                          child: ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF00E676),
                              foregroundColor: Colors.black,
                            ),
                            onPressed: () => Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => const QrScannerScreen(),
                              ),
                            ),
                            icon: const Icon(Icons.qr_code_scanner),
                            label: Text(
                              paired == null ? 'Scan Secondary QR' : 'Pair New QR',
                              style: const TextStyle(fontWeight: FontWeight.w800),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      SizedBox(
                        height: 48,
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: isServerRunning
                                ? const Color(0xFFFF5252)
                                : const Color(0xFF40C4FF),
                          ),
                          onPressed: () {
                            if (isServerRunning) {
                              ref.read(bleConnectionProvider.notifier).disconnect();
                            } else {
                              ref
                                  .read(bleConnectionProvider.notifier)
                                  .startPrimaryAdvertising();
                            }
                          },
                          icon: Icon(
                            isServerRunning ? Icons.stop : Icons.bluetooth_searching,
                          ),
                          label: Text(isServerRunning ? 'Stop' : 'Advertise'),
                        ),
                      ),
                    ],
                  ),
                  if (!conn.isAuthenticated)
                    Theme(
                      data: Theme.of(context).copyWith(
                        dividerColor: Colors.transparent,
                      ),
                      child: ExpansionTile(
                        tilePadding: EdgeInsets.zero,
                        title: const Text(
                          'Manual 6-digit PIN fallback',
                          style: TextStyle(color: Color(0xFF78909C), fontSize: 12),
                        ),
                        children: [
                          Row(
                            children: [
                              Text(
                                'PIN: $pin',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontFamily: 'monospace',
                                  fontSize: 22,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: 4,
                                ),
                              ),
                              const Spacer(),
                              IconButton(
                                tooltip: 'New PIN',
                                icon: const Icon(Icons.casino_outlined,
                                    color: Color(0xFFB0BEC5)),
                                onPressed: () =>
                                    ref.read(pairingPinProvider.notifier).regenerate(),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),

            if (remote != null) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFF12161F),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    _MiniMetric(
                      icon: Icons.battery_std,
                      label: 'Display ${remote.batteryPercent}%',
                      color: const Color(0xFF00E676),
                    ),
                    _MiniMetric(
                      icon: remote.isGpsEnabled ? Icons.gps_fixed : Icons.gps_off,
                      label: remote.isGpsEnabled ? 'GPS OK' : 'GPS OFF',
                      color: remote.isGpsEnabled
                          ? const Color(0xFF00E676)
                          : const Color(0xFFFF5252),
                    ),
                    _MiniMetric(
                      icon: remote.hasValidatedInternet
                          ? Icons.wifi
                          : Icons.wifi_off,
                      label: remote.hasValidatedInternet ? 'Online' : 'Offline',
                      color: remote.hasValidatedInternet
                          ? const Color(0xFF40C4FF)
                          : const Color(0xFFFFAB00),
                    ),
                  ],
                ),
              ),
            ],

            const SizedBox(height: 14),
            // Navigation Action Card
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: const Color(0xFF12161F),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'NAVIGATION',
                    style: TextStyle(
                      color: Color(0xFF00E676),
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (activeNav != null && activeNav.status.isActive) ...[
                    Text(
                      'Active Trip: ${activeNav.destination.name} (${activeNav.status.wireValue.toUpperCase()})',
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                      ),
                    ),
                    if (activeNav.currentManeuver != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          activeNav.currentManeuver!,
                          style: const TextStyle(
                              color: Color(0xFFB0BEC5), fontSize: 13),
                        ),
                      ),
                    const SizedBox(height: 10),
                  ],
                  Row(
                    children: [
                      Expanded(
                        child: SizedBox(
                          height: 48,
                          child: ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF00E676),
                              foregroundColor: Colors.black,
                            ),
                            onPressed: () => Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => const DestinationSearchScreen(),
                              ),
                            ),
                            icon: const Icon(Icons.search),
                            label: const Text(
                              'Search Destination',
                              style: TextStyle(fontWeight: FontWeight.w800),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      SizedBox(
                        height: 48,
                        child: OutlinedButton.icon(
                          onPressed: () => ref
                              .read(navigationBridgeProvider)
                              .openHotspotSettings(),
                          icon: const Icon(Icons.wifi_tethering),
                          label: const Text('Hotspot'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            const SizedBox(height: 14),
            // Feature Hub Cards
            _FeatureTile(
              icon: Icons.notifications_active,
              title: 'Notification Mirroring',
              subtitle: notifState.isListenerAccessGranted
                  ? 'Listener active • ${notifState.allowedPackages.length} apps allowed'
                  : 'Notification Access required — tap to configure',
              accent: notifState.isListenerAccessGranted
                  ? const Color(0xFF40C4FF)
                  : const Color(0xFFFFAB00),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const NotificationAppsScreen(),
                ),
              ),
            ),
            const SizedBox(height: 10),
            _FeatureTile(
              icon: Icons.call,
              title: 'Call Management & HFP',
              subtitle: callState.permissions.allRequiredGranted
                  ? (callState.permissions.isDefaultDialer
                      ? 'Permissions ready • Tier 2 Default Dialer active'
                      : 'Permissions ready • Tier 1 TelecomManager active')
                  : 'Phone/Call permissions required — tap to configure',
              accent: callState.permissions.allRequiredGranted
                  ? const Color(0xFF00E676)
                  : const Color(0xFFFFAB00),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const CallPermissionsScreen(),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MiniMetric extends StatelessWidget {
  const _MiniMetric({
    required this.icon,
    required this.label,
    required this.color,
  });

  final IconData icon;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 18, color: color),
        const SizedBox(width: 6),
        Text(
          label,
          style: TextStyle(
            color: color,
            fontSize: 13,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}

class _FeatureTile extends StatelessWidget {
  const _FeatureTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.accent,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: const Color(0xFF12161F),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: accent.withValues(alpha: 0.4)),
        ),
        child: Row(
          children: [
            Icon(icon, color: accent, size: 30),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      color: Color(0xFFB0BEC5),
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right, color: accent),
          ],
        ),
      ),
    );
  }
}
