import 'package:smart_connect/core/enums/device_role.dart';

class DeviceInformation {
  const DeviceInformation({
    required this.deviceId,
    required this.displayName,
    required this.bluetoothAddress,
    required this.role,
    required this.pairedAtMs,
    this.authToken,
  });

  final String deviceId;
  final String displayName;
  final String bluetoothAddress;
  final DeviceRole role;
  final String? authToken;
  final int pairedAtMs;

  Map<String, dynamic> toDbMap() {
    return <String, dynamic>{
      'device_id': deviceId,
      'display_name': displayName,
      'bluetooth_address': bluetoothAddress,
      'role': role.wireValue,
      'auth_token': authToken,
      'paired_at_ms': pairedAtMs,
    };
  }

  static DeviceInformation fromDbMap(Map<String, dynamic> map) {
    return DeviceInformation(
      deviceId: map['device_id'] as String,
      displayName: map['display_name'] as String,
      bluetoothAddress: map['bluetooth_address'] as String,
      role: DeviceRole.fromWire(map['role'] as String?),
      authToken: map['auth_token'] as String?,
      pairedAtMs: map['paired_at_ms'] as int,
    );
  }
}
