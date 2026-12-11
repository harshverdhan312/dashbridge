import 'package:smart_connect/core/enums/dashboard_mode.dart';
import 'package:smart_connect/core/enums/device_role.dart';
import 'package:smart_connect/data/models/application_settings.dart';
import 'package:smart_connect/data/storage/database_helper.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

class SettingsDao {
  SettingsDao({DatabaseHelper? dbHelper})
      : _dbHelper = dbHelper ?? DatabaseHelper.instance;

  final DatabaseHelper _dbHelper;
  static const _uuid = Uuid();

  static const _keyRole = 'device_role';
  static const _keyDeviceId = 'local_device_id';
  static const _keyDeviceName = 'local_device_name';
  static const _keyDashboardMode = 'dashboard_mode';
  static const _keyHideBody = 'hide_notif_body';
  static const _keyBannerSecs = 'notif_banner_secs';
  static const _keyAutoReconnect = 'auto_reconnect';
  static const _keyOledBurnIn = 'oled_burn_in';
  static const _keyMirroringEnabled = 'mirroring_enabled';

  Future<DeviceRole> getRole() async {
    final value = await _getString(_keyRole);
    return DeviceRole.fromWire(value);
  }

  Future<void> saveRole(DeviceRole role) async {
    await _setString(_keyRole, role.wireValue);
  }

  Future<String> getOrCreateLocalDeviceId() async {
    final existing = await _getString(_keyDeviceId);
    if (existing != null && existing.isNotEmpty) return existing;
    final created = _uuid.v4();
    await _setString(_keyDeviceId, created);
    return created;
  }

  Future<String> getDeviceName() async {
    final existing = await _getString(_keyDeviceName);
    if (existing != null && existing.isNotEmpty) return existing;
    return 'SmartConnect Phone';
  }

  Future<void> saveDeviceName(String name) async {
    await _setString(_keyDeviceName, name.trim());
  }

  Future<ApplicationSettings> loadApplicationSettings() async {
    final mode = DashboardMode.fromWire(await _getString(_keyDashboardMode));
    final hideBody = (await _getString(_keyHideBody)) == '1';
    final bannerSecs =
        int.tryParse((await _getString(_keyBannerSecs)) ?? '') ?? 6;
    final autoReconnect = (await _getString(_keyAutoReconnect)) != '0';
    final oledBurnIn = (await _getString(_keyOledBurnIn)) != '0';
    final mirroring = (await _getString(_keyMirroringEnabled)) != '0';

    return ApplicationSettings(
      dashboardMode: mode,
      hideNotificationBodyWhileRiding: hideBody,
      notificationBannerSeconds: bannerSecs,
      autoReconnectEnabled: autoReconnect,
      oledBurnInProtection: oledBurnIn,
      mirroringEnabled: mirroring,
    );
  }

  Future<void> saveApplicationSettings(ApplicationSettings settings) async {
    await _setString(_keyDashboardMode, settings.dashboardMode.wireValue);
    await _setString(
      _keyHideBody,
      settings.hideNotificationBodyWhileRiding ? '1' : '0',
    );
    await _setString(
      _keyBannerSecs,
      settings.notificationBannerSeconds.toString(),
    );
    await _setString(
      _keyAutoReconnect,
      settings.autoReconnectEnabled ? '1' : '0',
    );
    await _setString(
      _keyOledBurnIn,
      settings.oledBurnInProtection ? '1' : '0',
    );
    await _setString(
      _keyMirroringEnabled,
      settings.mirroringEnabled ? '1' : '0',
    );
  }

  Future<String?> _getString(String key) async {
    final db = await _dbHelper.database;
    final rows = await db.query(
      'app_settings',
      where: 'key = ?',
      whereArgs: [key],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return rows.first['value'] as String?;
  }

  Future<void> _setString(String key, String value) async {
    final db = await _dbHelper.database;
    await db.insert(
      'app_settings',
      {'key': key, 'value': value},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }
}
