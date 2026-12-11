import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:smart_connect/core/constants/ble_constants.dart';
import 'package:smart_connect/core/constants/protocol_constants.dart';
import 'package:smart_connect/state/ble_providers.dart';
import 'package:smart_connect/state/device_status_provider.dart';

class AboutDiagnosticsScreen extends ConsumerWidget {
  const AboutDiagnosticsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final roleState = ref.watch(roleProvider);
    final conn = ref.watch(bleConnectionProvider);
    final status = ref.watch(deviceStatusProvider);
    final logs = ref.watch(messageLogProvider);
    final local = status.localStatus;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFF0A0D14),
        title: const Text('About & Diagnostics'),
        actions: [
          IconButton(
            tooltip: 'Refresh Telemetry',
            icon: const Icon(Icons.refresh),
            onPressed: () => ref
                .read(deviceStatusProvider.notifier)
                .refreshLocalTelemetry(),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _DiagCard(
            title: 'SYSTEM & PROTOCOL',
            rows: [
              'App Version: 1.0.0 (Phase 6 Integrated)',
              'Protocol Version: v${ProtocolConstants.protocolVersion}',
              'Service UUID: ${BleConstants.serviceUuid}',
              'Local Role: ${roleState.role.wireValue.toUpperCase()} (${roleState.deviceName})',
              'Local ID: ${roleState.localDeviceId}',
            ],
          ),
          const SizedBox(height: 12),
          _DiagCard(
            title: 'BLE & LINK TELEMETRY',
            rows: [
              'Link State: ${conn.state.wireValue.toUpperCase()}',
              'Negotiated MTU: ${conn.negotiatedMtu} bytes',
              'Authenticated: ${conn.isAuthenticated}',
              'Peer: ${conn.peerName ?? "None"} (${conn.peerAddress ?? "--"})',
              'Reconnect Attempts: ${conn.reconnectAttempts}',
              if (local != null) ...[
                'Battery: ${local.batteryPercent}% (${local.isCharging ? "Charging" : "Discharging"}) • ${local.temperatureC.toStringAsFixed(1)} °C',
                'GPS Enabled: ${local.isGpsEnabled}  •  Internet Validated: ${local.hasValidatedInternet}',
                'Battery Opt Exempt: ${local.ignoringBatteryOptimizations}',
              ],
            ],
          ),
          const SizedBox(height: 12),
          if (conn.isAuthenticated)
            Row(
              children: [
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: () => ref
                        .read(bleConnectionProvider.notifier)
                        .sendEchoTest('Diagnostic Ping'),
                    icon: const Icon(Icons.send),
                    label: const Text('Send Echo Ping'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => ref
                        .read(bleConnectionProvider.notifier)
                        .sendChunkedStressTest(sizeBytes: 1500),
                    icon: const Icon(Icons.layers),
                    label: const Text('1.5KB Chunk Test'),
                  ),
                ),
              ],
            ),
          const SizedBox(height: 16),
          Row(
            children: [
              const Text(
                'LIVE PACKET LOG',
                style: TextStyle(
                  color: Color(0xFFB0BEC5),
                  fontWeight: FontWeight.w800,
                  fontSize: 12,
                ),
              ),
              const Spacer(),
              TextButton(
                onPressed: () => ref.read(messageLogProvider.notifier).clear(),
                child: const Text('Clear'),
              ),
            ],
          ),
          for (final entry in logs.take(30))
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Text(
                '[${entry.direction}] ${entry.summary}',
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 11,
                  color: entry.isError
                      ? const Color(0xFFFF5252)
                      : entry.direction == 'RX'
                          ? const Color(0xFF00E676)
                          : entry.direction == 'TX'
                              ? const Color(0xFF40C4FF)
                              : const Color(0xFFB0BEC5),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _DiagCard extends StatelessWidget {
  const _DiagCard({required this.title, required this.rows});

  final String title;
  final List<String> rows;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF12161F),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              color: Color(0xFF40C4FF),
              fontSize: 12,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
          for (final row in rows)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                row,
                style: const TextStyle(
                  color: Colors.white,
                  fontFamily: 'monospace',
                  fontSize: 12,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
