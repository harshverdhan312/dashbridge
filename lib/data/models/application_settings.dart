import 'package:smart_connect/core/enums/dashboard_mode.dart';

class ApplicationSettings {
  const ApplicationSettings({
    this.dashboardMode = DashboardMode.motorcycle,
    this.hideNotificationBodyWhileRiding = false,
    this.notificationBannerSeconds = 6,
    this.autoReconnectEnabled = true,
    this.oledBurnInProtection = true,
    this.mirroringEnabled = true,
  });

  final DashboardMode dashboardMode;
  final bool hideNotificationBodyWhileRiding;
  final int notificationBannerSeconds;
  final bool autoReconnectEnabled;
  final bool oledBurnInProtection;
  final bool mirroringEnabled;

  ApplicationSettings copyWith({
    DashboardMode? dashboardMode,
    bool? hideNotificationBodyWhileRiding,
    int? notificationBannerSeconds,
    bool? autoReconnectEnabled,
    bool? oledBurnInProtection,
    bool? mirroringEnabled,
  }) {
    return ApplicationSettings(
      dashboardMode: dashboardMode ?? this.dashboardMode,
      hideNotificationBodyWhileRiding:
          hideNotificationBodyWhileRiding ??
              this.hideNotificationBodyWhileRiding,
      notificationBannerSeconds:
          notificationBannerSeconds ?? this.notificationBannerSeconds,
      autoReconnectEnabled: autoReconnectEnabled ?? this.autoReconnectEnabled,
      oledBurnInProtection: oledBurnInProtection ?? this.oledBurnInProtection,
      mirroringEnabled: mirroringEnabled ?? this.mirroringEnabled,
    );
  }
}
