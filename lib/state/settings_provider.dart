import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:smart_connect/core/enums/dashboard_mode.dart';
import 'package:smart_connect/data/models/application_settings.dart';
import 'package:smart_connect/state/ble_providers.dart';

class SettingsNotifier extends Notifier<ApplicationSettings> {
  @override
  ApplicationSettings build() {
    Future.microtask(_hydrate);
    return const ApplicationSettings();
  }

  Future<void> _hydrate() async {
    final loaded =
        await ref.read(settingsDaoProvider).loadApplicationSettings();
    state = loaded;
  }

  Future<void> setDashboardMode(DashboardMode mode) async {
    final updated = state.copyWith(dashboardMode: mode);
    state = updated;
    await ref.read(settingsDaoProvider).saveApplicationSettings(updated);
  }

  Future<void> setHideNotificationBody(bool hide) async {
    final updated = state.copyWith(hideNotificationBodyWhileRiding: hide);
    state = updated;
    await ref.read(settingsDaoProvider).saveApplicationSettings(updated);
  }

  Future<void> setBannerDurationSeconds(int seconds) async {
    final updated = state.copyWith(notificationBannerSeconds: seconds);
    state = updated;
    await ref.read(settingsDaoProvider).saveApplicationSettings(updated);
  }

  Future<void> setAutoReconnect(bool enabled) async {
    final updated = state.copyWith(autoReconnectEnabled: enabled);
    state = updated;
    await ref.read(settingsDaoProvider).saveApplicationSettings(updated);
  }

  Future<void> setOledBurnInProtection(bool enabled) async {
    final updated = state.copyWith(oledBurnInProtection: enabled);
    state = updated;
    await ref.read(settingsDaoProvider).saveApplicationSettings(updated);
  }

  Future<void> setMirroringEnabled(bool enabled) async {
    final updated = state.copyWith(mirroringEnabled: enabled);
    state = updated;
    await ref.read(settingsDaoProvider).saveApplicationSettings(updated);
  }
}

final settingsProvider =
    NotifierProvider<SettingsNotifier, ApplicationSettings>(
  SettingsNotifier.new,
);
