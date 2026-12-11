import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:smart_connect/data/models/device_connection.dart';
import 'package:smart_connect/state/ble_providers.dart';

class ConnectionErrorBanner extends ConsumerWidget {
  const ConnectionErrorBanner({super.key, required this.conn});

  final DeviceConnection conn;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF2B1215),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFFF5252), width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.bluetooth_disabled,
                  color: Color(0xFFFF5252), size: 28),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  !conn.bluetoothEnabled
                      ? 'Bluetooth is Turned Off'
                      : 'Connection Lost (${conn.state.wireValue.toUpperCase()})',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          if (conn.lastError != null) ...[
            const SizedBox(height: 6),
            Text(
              conn.lastError!,
              style: const TextStyle(color: Color(0xFFFFCDD2), fontSize: 13),
            ),
          ],
          const SizedBox(height: 12),
          Wrap(
            spacing: 10,
            runSpacing: 8,
            children: [
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF40C4FF),
                  foregroundColor: Colors.black,
                  minimumSize: const Size(120, 48),
                ),
                onPressed: () => ref
                    .read(bleConnectionProvider.notifier)
                    .reconnectSavedDevice(),
                icon: const Icon(Icons.refresh),
                label: const Text('Retry Saved'),
              ),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(120, 48),
                ),
                onPressed: () =>
                    ref.read(bleConnectionProvider.notifier).startSecondaryScan(),
                icon: const Icon(Icons.radar),
                label: const Text('Scan & Re-Pair'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
