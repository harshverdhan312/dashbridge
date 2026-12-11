import 'package:smart_connect/core/enums/dashboard_mode.dart';
import 'package:smart_connect/core/enums/device_role.dart';

class DeviceStatus {
  const DeviceStatus({
    required this.role,
    this.batteryPercent = 100,
    this.isCharging = false,
    this.temperatureC = 30.0,
    this.isGpsEnabled = false,
    this.isWifiConnected = false,
    this.hasValidatedInternet = false,
    this.ignoringBatteryOptimizations = false,
    this.activeDashboardMode,
    required this.reportedAtMs,
  });

  final DeviceRole role;
  final int batteryPercent;
  final bool isCharging;
  final double temperatureC;
  final bool isGpsEnabled;
  final bool isWifiConnected;
  final bool hasValidatedInternet;
  final bool ignoringBatteryOptimizations;
  final DashboardMode? activeDashboardMode;
  final int reportedAtMs;

  Map<String, dynamic> toProtocolPayload() {
    return <String, dynamic>{
      'role': role.wireValue,
      'batteryPercent': batteryPercent,
      'isCharging': isCharging,
      'temperatureC': temperatureC,
      'isGpsEnabled': isGpsEnabled,
      'isWifiConnected': isWifiConnected,
      'hasValidatedInternet': hasValidatedInternet,
      if (activeDashboardMode != null)
        'activeDashboardMode': activeDashboardMode!.wireValue,
      'reportedAtMs': reportedAtMs,
    };
  }

  static DeviceStatus fromMap(Map<String, dynamic> map) {
    return DeviceStatus(
      role: DeviceRole.fromWire(map['role'] as String?),
      batteryPercent: (map['batteryPercent'] as num?)?.toInt() ?? 100,
      isCharging: map['isCharging'] == true,
      temperatureC: (map['temperatureC'] as num?)?.toDouble() ?? 30.0,
      isGpsEnabled: map['isGpsEnabled'] == true,
      isWifiConnected: map['isWifiConnected'] == true,
      hasValidatedInternet: map['hasValidatedInternet'] == true,
      ignoringBatteryOptimizations:
          map['ignoringBatteryOptimizations'] == true,
      activeDashboardMode: map['activeDashboardMode'] != null
          ? DashboardMode.fromWire(map['activeDashboardMode'] as String?)
          : null,
      reportedAtMs: (map['reportedAtMs'] as num?)?.toInt() ??
          DateTime.now().millisecondsSinceEpoch,
    );
  }
}
