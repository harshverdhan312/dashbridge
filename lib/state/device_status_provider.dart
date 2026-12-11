import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:smart_connect/core/constants/protocol_constants.dart';
import 'package:smart_connect/core/enums/device_role.dart';
import 'package:smart_connect/data/models/communication_message.dart';
import 'package:smart_connect/data/models/device_status.dart';
import 'package:smart_connect/state/ble_providers.dart';
import 'package:smart_connect/state/navigation_provider.dart';
import 'package:smart_connect/state/settings_provider.dart';

class DualDeviceStatus {
  const DualDeviceStatus({
    this.localStatus,
    this.remoteStatus,
  });

  final DeviceStatus? localStatus;
  final DeviceStatus? remoteStatus;

  DualDeviceStatus copyWith({
    DeviceStatus? localStatus,
    DeviceStatus? remoteStatus,
  }) {
    return DualDeviceStatus(
      localStatus: localStatus ?? this.localStatus,
      remoteStatus: remoteStatus ?? this.remoteStatus,
    );
  }
}

class DeviceStatusNotifier extends Notifier<DualDeviceStatus> {
  Timer? _pollTimer;
  StreamSubscription<CommunicationMessage>? _bleSub;

  @override
  DualDeviceStatus build() {
    final roleState = ref.watch(roleProvider);

    _bleSub?.cancel();
    _bleSub = ref.read(bleMessageBusProvider).stream.listen(_onBleMessage);

    _pollTimer?.cancel();
    if (roleState.isLoaded && roleState.role != DeviceRole.unassigned) {
      Future.microtask(refreshLocalTelemetry);
      _pollTimer = Timer.periodic(
        const Duration(seconds: 20),
        (_) => refreshLocalTelemetry(broadcastIfConnected: true),
      );
    }

    ref.onDispose(() {
      _pollTimer?.cancel();
      _bleSub?.cancel();
    });

    return const DualDeviceStatus();
  }

  Future<void> refreshLocalTelemetry({bool broadcastIfConnected = false}) async {
    final role = ref.read(roleProvider).role;
    if (role == DeviceRole.unassigned) return;

    final map = await ref.read(navigationBridgeProvider).getDeviceTelemetry();
    final settings = ref.read(settingsProvider);
    final status = DeviceStatus(
      role: role,
      batteryPercent: (map['batteryPercent'] as num?)?.toInt() ?? 100,
      isCharging: map['isCharging'] == true,
      temperatureC: (map['temperatureC'] as num?)?.toDouble() ?? 30.0,
      isGpsEnabled: map['isGpsEnabled'] == true,
      isWifiConnected: map['isWifiConnected'] == true,
      hasValidatedInternet: map['hasValidatedInternet'] == true,
      ignoringBatteryOptimizations:
          map['ignoringBatteryOptimizations'] == true,
      activeDashboardMode:
          role == DeviceRole.secondary ? settings.dashboardMode : null,
      reportedAtMs: DateTime.now().millisecondsSinceEpoch,
    );

    state = state.copyWith(localStatus: status);

    if (broadcastIfConnected &&
        ref.read(bleConnectionProvider).isAuthenticated) {
      await ref.read(bleConnectionProvider.notifier).sendProtocolMessage(
        type: MessageType.deviceStatus,
        payload: status.toProtocolPayload(),
        ackRequired: false,
      );
    }
  }

  void _onBleMessage(CommunicationMessage msg) {
    if (msg.type == MessageType.deviceStatus) {
      final remote = DeviceStatus.fromMap(msg.payload);
      state = state.copyWith(remoteStatus: remote);
    }
  }
}

final deviceStatusProvider =
    NotifierProvider<DeviceStatusNotifier, DualDeviceStatus>(
  DeviceStatusNotifier.new,
);
