import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:smart_connect/presentation/secondary/mappls_map_widget.dart';
import 'package:smart_connect/core/enums/connection_state.dart';
import 'package:smart_connect/core/enums/dashboard_mode.dart';
import 'package:smart_connect/data/models/device_connection.dart';
import 'package:smart_connect/data/models/device_status.dart';
import 'package:smart_connect/data/models/notification_data.dart';
import 'package:smart_connect/domain/bluetooth/qr_pairing_payload.dart';
import 'package:smart_connect/presentation/secondary/about_diagnostics_screen.dart';
import 'package:smart_connect/presentation/secondary/connection_error_screen.dart';
import 'package:smart_connect/presentation/secondary/notification_history_screen.dart';
import 'package:smart_connect/presentation/secondary/secondary_settings_screen.dart';
import 'package:smart_connect/presentation/secondary/vehicle_overlays.dart';
import 'package:smart_connect/state/ble_providers.dart';
import 'package:smart_connect/state/device_status_provider.dart';
import 'package:smart_connect/state/navigation_provider.dart';
import 'package:smart_connect/state/notification_provider.dart';
import 'package:smart_connect/state/settings_provider.dart';

class SecondaryDashboardScreen extends ConsumerStatefulWidget {
  const SecondaryDashboardScreen({super.key});

  @override
  ConsumerState<SecondaryDashboardScreen> createState() =>
      _SecondaryDashboardScreenState();
}

class _SecondaryDashboardScreenState
    extends ConsumerState<SecondaryDashboardScreen> {
  final TextEditingController _pinController = TextEditingController();
  Timer? _clockAndShiftTimer;
  DateTime _now = DateTime.now();
  int _shiftStep = 0;

  @override
  void initState() {
    super.initState();
    _clockAndShiftTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (mounted) {
        setState(() {
          _now = DateTime.now();
          _shiftStep = (_shiftStep + 1) % 4;
        });
      }
    });
  }

  @override
  void dispose() {
    _clockAndShiftTimer?.cancel();
    _pinController.dispose();
    super.dispose();
  }

  Offset _burnInOffset(bool enabled) {
    if (!enabled) return Offset.zero;
    switch (_shiftStep) {
      case 0:
        return Offset.zero;
      case 1:
        return const Offset(2, 0);
      case 2:
        return const Offset(2, 2);
      default:
        return const Offset(0, 2);
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final conn = ref.watch(bleConnectionProvider);
    final navState = ref.watch(navigationProvider);
    final notifState = ref.watch(notificationProvider);
    final dualStatus = ref.watch(deviceStatusProvider);

    final shift = _burnInOffset(settings.oledBurnInProtection);
    final isMotorcycle = settings.dashboardMode == DashboardMode.motorcycle;

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          Transform.translate(
            offset: shift,
            child: SafeArea(
              child: Column(
                children: [
                  _CockpitStatusHeader(
                    now: _now,
                    conn: conn,
                    localStatus: dualStatus.localStatus,
                    remoteStatus: dualStatus.remoteStatus,
                    mode: settings.dashboardMode,
                    onToggleMode: () {
                      final next = isMotorcycle
                          ? DashboardMode.car
                          : DashboardMode.motorcycle;
                      ref
                          .read(settingsProvider.notifier)
                          .setDashboardMode(next);
                    },
                    onOpenSettings: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const SecondarySettingsScreen(),
                      ),
                    ),
                  ),
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        if (isMotorcycle) {
                          return _MotorcycleLayout(
                            conn: conn,
                            navState: navState,
                            notifState: notifState,
                            pinController: _pinController,
                          );
                        }
                        return _CarLayout(
                          constraints: constraints,
                          conn: conn,
                          navState: navState,
                          notifState: notifState,
                          pinController: _pinController,
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
          const VehicleGlobalOverlays(),
        ],
      ),
    );
  }
}

class _CockpitStatusHeader extends StatelessWidget {
  const _CockpitStatusHeader({
    required this.now,
    required this.conn,
    required this.localStatus,
    required this.remoteStatus,
    required this.mode,
    required this.onToggleMode,
    required this.onOpenSettings,
  });

  final DateTime now;
  final DeviceConnection conn;
  final DeviceStatus? localStatus;
  final DeviceStatus? remoteStatus;
  final DashboardMode mode;
  final VoidCallback onToggleMode;
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final hh = now.hour.toString().padLeft(2, '0');
    final mm = now.minute.toString().padLeft(2, '0');
    final bleColor = conn.isAuthenticated
        ? const Color(0xFF00E676)
        : conn.state == BleConnectionState.reconnecting ||
                conn.state == BleConnectionState.connecting
            ? const Color(0xFFFFAB00)
            : const Color(0xFFFF5252);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: const BoxDecoration(
        color: Color(0xFF0A0D14),
        border: Border(
          bottom: BorderSide(color: Color(0xFF1F2735)),
        ),
      ),
      child: Row(
        children: [
          Text(
            '$hh:$mm',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 22,
              fontWeight: FontWeight.w900,
              fontFamily: 'monospace',
            ),
          ),
          const SizedBox(width: 12),
          _StatusIconPill(
            icon: conn.isAuthenticated
                ? Icons.bluetooth_connected
                : Icons.bluetooth_disabled,
            label: conn.isAuthenticated
                ? 'BLE'
                : conn.state.wireValue.toUpperCase(),
            color: bleColor,
          ),
          const SizedBox(width: 6),
          _StatusIconPill(
            icon: (localStatus?.hasValidatedInternet ?? false)
                ? Icons.wifi
                : Icons.wifi_off,
            label: (localStatus?.hasValidatedInternet ?? false)
                ? 'NET'
                : 'OFFLINE',
            color: (localStatus?.hasValidatedInternet ?? false)
                ? const Color(0xFF40C4FF)
                : const Color(0xFFFFAB00),
          ),
          const SizedBox(width: 6),
          _StatusIconPill(
            icon: (localStatus?.isGpsEnabled ?? false)
                ? Icons.gps_fixed
                : Icons.gps_off,
            label: 'GPS',
            color: (localStatus?.isGpsEnabled ?? false)
                ? const Color(0xFF00E676)
                : const Color(0xFFFF5252),
          ),
          const Spacer(),
          if (localStatus != null)
            Text(
              'D:${localStatus!.batteryPercent}%',
              style: const TextStyle(
                color: Color(0xFFB0BEC5),
                fontFamily: 'monospace',
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          if (remoteStatus != null) ...[
            const SizedBox(width: 8),
            Text(
              'P:${remoteStatus!.batteryPercent}%',
              style: TextStyle(
                color: remoteStatus!.batteryPercent <= 15
                    ? const Color(0xFFFF5252)
                    : const Color(0xFF00E676),
                fontFamily: 'monospace',
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
          const SizedBox(width: 8),
          IconButton(
            tooltip: 'Switch Moto/Car Mode',
            icon: Icon(
              mode == DashboardMode.motorcycle
                  ? Icons.two_wheeler
                  : Icons.directions_car,
              color: const Color(0xFF40C4FF),
            ),
            onPressed: onToggleMode,
          ),
          IconButton(
            tooltip: 'Settings',
            icon: const Icon(Icons.settings, color: Colors.white),
            onPressed: onOpenSettings,
          ),
        ],
      ),
    );
  }
}

class _StatusIconPill extends StatelessWidget {
  const _StatusIconPill({
    required this.icon,
    required this.label,
    required this.color,
  });

  final IconData icon;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.7)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              color: color,
              fontSize: 11,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}

class _MotorcycleLayout extends ConsumerWidget {
  const _MotorcycleLayout({
    required this.conn,
    required this.navState,
    required this.notifState,
    required this.pinController,
  });

  final DeviceConnection conn;
  final NavigationState navState;
  final NotificationState notifState;
  final TextEditingController pinController;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final latestNotif =
        notifState.history.isNotEmpty ? notifState.history.first : null;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (!conn.permissionsGranted || !conn.bluetoothEnabled)
          _SecondaryPermissionAlert(conn: conn),
        if (!conn.isAuthenticated) ...[
          if (conn.lastError != null || !conn.bluetoothEnabled) ...[
            ConnectionErrorBanner(conn: conn),
            const SizedBox(height: 12),
          ],
          _SecondaryPairingCard(
            conn: conn,
            pinController: pinController,
          ),
          const SizedBox(height: 14),
        ],
        // Giant Motorcycle Navigation Hero Card
        Container(
          padding: const EdgeInsets.all(22),
          decoration: BoxDecoration(
            color: const Color(0xFF0E141D),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: conn.isAuthenticated
                  ? const Color(0xFF00E676)
                  : const Color(0xFF263238),
              width: 2,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.navigation,
                    color: Color(0xFF00E676),
                    size: 40,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Text(
                      conn.isAuthenticated
                          ? 'READY FOR NAVIGATION'
                          : 'AWAITING PRIMARY LINK',
                      style: const TextStyle(
                        color: Color(0xFF00E676),
                        fontSize: 15,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 0.8,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Text(
                conn.isAuthenticated
                    ? 'Search destination on ${conn.peerName ?? "Primary Phone"} to begin turn-by-turn guidance.'
                    : 'Connect to Primary phone above or tap Retry Saved to restore your ride link.',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  height: 1.3,
                ),
              ),
              if (!navState.hasLocationPermission) ...[
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  height: 58,
                  child: ElevatedButton.icon(
                    onPressed: () => ref
                        .read(navigationProvider.notifier)
                        .requestLocationPermission(),
                    icon: const Icon(Icons.my_location, size: 24),
                    label: const Text(
                      'GRANT GPS PERMISSION',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),
        // Latest Notification Glance Card
        if (latestNotif != null)
          _GlanceNotificationCard(
            notification: latestNotif,
            unreadCount: notifState.unreadCount,
            onTap: () {
              ref.read(notificationProvider.notifier).markAllRead();
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const NotificationHistoryScreen(),
                ),
              );
            },
          ),
        const SizedBox(height: 14),
        // Large Gloved Touch Targets Row
        Row(
          children: [
            Expanded(
              child: SizedBox(
                height: 64,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF12161F),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                      side: const BorderSide(color: Color(0xFF2C3647)),
                    ),
                  ),
                  onPressed: () {
                    ref.read(notificationProvider.notifier).markAllRead();
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const NotificationHistoryScreen(),
                      ),
                    );
                  },
                  icon: const Icon(Icons.notifications, color: Color(0xFF40C4FF)),
                  label: Text(
                    'Alerts (${notifState.history.length})',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: SizedBox(
                height: 64,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF12161F),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                      side: const BorderSide(color: Color(0xFF2C3647)),
                    ),
                  ),
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const AboutDiagnosticsScreen(),
                    ),
                  ),
                  icon: const Icon(Icons.monitor_heart, color: Color(0xFF00E676)),
                  label: const Text(
                    'Diagnostics',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _CarLayout extends ConsumerWidget {
  const _CarLayout({
    required this.constraints,
    required this.conn,
    required this.navState,
    required this.notifState,
    required this.pinController,
  });

  final BoxConstraints constraints;
  final DeviceConnection conn;
  final NavigationState navState;
  final NotificationState notifState;
  final TextEditingController pinController;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isWide = constraints.maxWidth >= 680;
    final mapCenter = navState.lastLocation != null
        ? LatLng(
            navState.lastLocation!.latitude,
            navState.lastLocation!.longitude,
          )
        : const LatLng(26.449923, 80.192481);

    final mapPanel = ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: Stack(
        children: [
          MapplsNativeMapView(
            initialCenter: mapCenter,
            initialZoom: 14.5,
            userLocation: navState.lastLocation != null ? mapCenter : null,
            followUser: true,
          ),
          Positioned(
            left: 12,
            bottom: 12,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: const Color(0xE00A0D14),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFF40C4FF)),
              ),
              child: Text(
                conn.isAuthenticated
                    ? 'CAR COCKPIT  •  Start route from Primary'
                    : 'CAR COCKPIT  •  Awaiting Primary BLE link',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ],
      ),
    );

    final sidePanel = ListView(
      padding: EdgeInsets.zero,
      children: [
        if (!conn.permissionsGranted || !conn.bluetoothEnabled)
          _SecondaryPermissionAlert(conn: conn),
        if (!conn.isAuthenticated) ...[
          _SecondaryPairingCard(conn: conn, pinController: pinController),
          const SizedBox(height: 12),
        ],
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: const Color(0xFF12161F),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Text(
                    'RECENT ALERTS',
                    style: TextStyle(
                      color: Color(0xFF40C4FF),
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: () {
                      ref.read(notificationProvider.notifier).markAllRead();
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const NotificationHistoryScreen(),
                        ),
                      );
                    },
                    child: const Text('History'),
                  ),
                ],
              ),
              if (notifState.history.isEmpty)
                const Text(
                  'No notifications received yet.',
                  style: TextStyle(color: Color(0xFF78909C), fontSize: 13),
                )
              else
                for (final n in notifState.history.take(3))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      '${n.appName}: ${n.title} — ${n.body}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white, fontSize: 13),
                    ),
                  ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () =>
                    ref.read(navigationBridgeProvider).openWifiSettings(),
                icon: const Icon(Icons.wifi),
                label: const Text('Hotspot Wi-Fi'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const AboutDiagnosticsScreen(),
                  ),
                ),
                icon: const Icon(Icons.monitor_heart),
                label: const Text('Diagnostics'),
              ),
            ),
          ],
        ),
      ],
    );

    return Padding(
      padding: const EdgeInsets.all(12),
      child: isWide
          ? Row(
              children: [
                Expanded(flex: 65, child: mapPanel),
                const SizedBox(width: 12),
                Expanded(flex: 35, child: sidePanel),
              ],
            )
          : Column(
              children: [
                Expanded(flex: 52, child: mapPanel),
                const SizedBox(height: 12),
                Expanded(flex: 48, child: sidePanel),
              ],
            ),
    );
  }
}

class _SecondaryPermissionAlert extends ConsumerWidget {
  const _SecondaryPermissionAlert({required this.conn});

  final DeviceConnection conn;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Container(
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
                  ? 'Turn on Bluetooth to connect to Primary.'
                  : 'Grant Nearby Devices & Notifications permissions.',
              style: const TextStyle(color: Colors.white, fontSize: 13),
            ),
          ),
          if (!conn.permissionsGranted)
            ElevatedButton(
              onPressed: () =>
                  ref.read(bleConnectionProvider.notifier).requestPermissions(),
              child: const Text('Grant'),
            ),
        ],
      ),
    );
  }
}

class _SecondaryPairingCard extends ConsumerWidget {
  const _SecondaryPairingCard({
    required this.conn,
    required this.pinController,
  });

  final DeviceConnection conn;
  final TextEditingController pinController;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final devices = ref.watch(discoveredDevicesProvider);
    final saved = ref.watch(pairedDeviceProvider);
    final roleState = ref.watch(roleProvider);
    final qrSecret = ref.watch(secondaryQrSecretProvider);
    final isScanning = conn.state == BleConnectionState.scanning;

    final qrPayload = QrPairingPayload(
      secondaryDeviceId: roleState.localDeviceId,
      secondaryName: roleState.deviceName,
      pairingSecret: qrSecret,
    );

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF12161F),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            saved != null
                ? 'AUTO-CONNECTING TO ${saved.displayName.toUpperCase()}'
                : 'SCAN THIS QR FROM PRIMARY PHONE',
            style: const TextStyle(
              color: Color(0xFF40C4FF),
              fontSize: 12,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 12),
          if (saved != null) ...[
            Text(
              conn.state == BleConnectionState.reconnecting
                  ? 'Reconnecting (attempt #${conn.reconnectAttempts})...'
                  : 'Whenever both phones have Bluetooth ON, Smart Connect connects automatically.',
              style: const TextStyle(color: Color(0xFFB0BEC5), fontSize: 13),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 50,
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF00E676),
                        foregroundColor: Colors.black,
                      ),
                      onPressed: () => ref
                          .read(bleConnectionProvider.notifier)
                          .reconnectSavedDevice(),
                      icon: const Icon(Icons.bluetooth_connected),
                      label: const Text(
                        'Reconnect Now',
                        style: TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                OutlinedButton(
                  onPressed: () =>
                      ref.read(pairedDeviceProvider.notifier).unpair(),
                  child: const Text('New Pair'),
                ),
              ],
            ),
          ] else ...[
            Center(
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: QrImageView(
                  data: qrPayload.toUriString(),
                  version: QrVersions.auto,
                  size: 190,
                  backgroundColor: Colors.white,
                ),
              ),
            ),
            const SizedBox(height: 12),
            Center(
              child: Text(
                isScanning
                    ? 'Listening for Primary after QR scan...'
                    : 'Tap Scan below if not listening',
                style: const TextStyle(color: Color(0xFFB0BEC5), fontSize: 13),
              ),
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              height: 46,
              child: OutlinedButton.icon(
                onPressed: () {
                  if (isScanning) {
                    ref.read(bleConnectionProvider.notifier).stopSecondaryScan();
                  } else {
                    ref
                        .read(bleConnectionProvider.notifier)
                        .startSecondaryScan(armQrAutoConnect: true);
                  }
                },
                icon: Icon(isScanning ? Icons.stop : Icons.radar),
                label: Text(isScanning ? 'Stop Scanning' : 'Listen for Primary'),
              ),
            ),
            Theme(
              data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
              child: ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: const Text(
                  'Manual 6-digit PIN fallback',
                  style: TextStyle(color: Color(0xFF78909C), fontSize: 12),
                ),
                children: [
                  TextField(
                    controller: pinController,
                    keyboardType: TextInputType.number,
                    maxLength: 6,
                    style: const TextStyle(
                      color: Colors.white,
                      fontFamily: 'monospace',
                      fontSize: 18,
                      letterSpacing: 4,
                    ),
                    decoration: InputDecoration(
                      labelText: '6-Digit PIN from Primary',
                      counterText: '',
                      filled: true,
                      fillColor: const Color(0xFF0A0D14),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  for (final d in devices)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(d.name, style: const TextStyle(color: Colors.white)),
                      subtitle: Text(
                        '${d.address}  •  RSSI ${d.rssi} dBm',
                        style: const TextStyle(color: Color(0xFFB0BEC5), fontSize: 12),
                      ),
                      trailing: ElevatedButton(
                        onPressed: () {
                          final pin = pinController.text.trim();
                          if (pin.length != 6) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('Enter the 6-digit PIN shown on Primary.'),
                              ),
                            );
                            return;
                          }
                          ref
                              .read(bleConnectionProvider.notifier)
                              .connectToPrimary(device: d, pin: pin);
                        },
                        child: const Text('Pair'),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _GlanceNotificationCard extends StatelessWidget {
  const _GlanceNotificationCard({
    required this.notification,
    required this.unreadCount,
    required this.onTap,
  });

  final NotificationData notification;
  final int unreadCount;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: const Color(0xFF12161F),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFF40C4FF).withValues(alpha: 0.5)),
        ),
        child: Row(
          children: [
            const Icon(Icons.chat_bubble_outline,
                color: Color(0xFF40C4FF), size: 28),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${notification.appName.toUpperCase()} • ${notification.title}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Color(0xFF40C4FF),
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    notification.body,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontSize: 16),
                  ),
                ],
              ),
            ),
            if (unreadCount > 0)
              CircleAvatar(
                radius: 13,
                backgroundColor: const Color(0xFF40C4FF),
                child: Text(
                  '$unreadCount',
                  style: const TextStyle(
                    color: Colors.black,
                    fontSize: 12,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
