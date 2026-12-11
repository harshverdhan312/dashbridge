import 'package:smart_connect/core/constants/ble_constants.dart';
import 'package:smart_connect/core/enums/connection_state.dart';

class DeviceConnection {
  const DeviceConnection({
    this.state = BleConnectionState.disconnected,
    this.peerAddress,
    this.peerName,
    this.peerDeviceId,
    this.negotiatedMtu = BleConstants.defaultMtu,
    this.isAuthenticated = false,
    this.bluetoothSupported = true,
    this.bluetoothEnabled = true,
    this.canAdvertise = true,
    this.permissionsGranted = false,
    this.lastHeartbeatAtMs,
    this.reconnectAttempts = 0,
    this.lastError,
  });

  final BleConnectionState state;
  final String? peerAddress;
  final String? peerName;
  final String? peerDeviceId;
  final int negotiatedMtu;
  final bool isAuthenticated;
  final bool bluetoothSupported;
  final bool bluetoothEnabled;
  final bool canAdvertise;
  final bool permissionsGranted;
  final int? lastHeartbeatAtMs;
  final int reconnectAttempts;
  final String? lastError;

  DeviceConnection copyWith({
    BleConnectionState? state,
    String? peerAddress,
    String? peerName,
    String? peerDeviceId,
    int? negotiatedMtu,
    bool? isAuthenticated,
    bool? bluetoothSupported,
    bool? bluetoothEnabled,
    bool? canAdvertise,
    bool? permissionsGranted,
    int? lastHeartbeatAtMs,
    int? reconnectAttempts,
    String? lastError,
    bool clearPeer = false,
    bool clearError = false,
  }) {
    return DeviceConnection(
      state: state ?? this.state,
      peerAddress: clearPeer ? null : (peerAddress ?? this.peerAddress),
      peerName: clearPeer ? null : (peerName ?? this.peerName),
      peerDeviceId: clearPeer ? null : (peerDeviceId ?? this.peerDeviceId),
      negotiatedMtu: negotiatedMtu ?? this.negotiatedMtu,
      isAuthenticated: isAuthenticated ?? this.isAuthenticated,
      bluetoothSupported: bluetoothSupported ?? this.bluetoothSupported,
      bluetoothEnabled: bluetoothEnabled ?? this.bluetoothEnabled,
      canAdvertise: canAdvertise ?? this.canAdvertise,
      permissionsGranted: permissionsGranted ?? this.permissionsGranted,
      lastHeartbeatAtMs: lastHeartbeatAtMs ?? this.lastHeartbeatAtMs,
      reconnectAttempts: reconnectAttempts ?? this.reconnectAttempts,
      lastError: clearError ? null : (lastError ?? this.lastError),
    );
  }
}
