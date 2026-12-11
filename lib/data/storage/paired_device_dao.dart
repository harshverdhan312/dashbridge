import 'package:smart_connect/data/models/device_information.dart';
import 'package:smart_connect/data/storage/database_helper.dart';
import 'package:sqflite/sqflite.dart';

class PairedDeviceDao {
  PairedDeviceDao({DatabaseHelper? dbHelper})
      : _dbHelper = dbHelper ?? DatabaseHelper.instance;

  final DatabaseHelper _dbHelper;

  Future<void> savePairedDevice(DeviceInformation device) async {
    final db = await _dbHelper.database;
    await db.insert(
      'paired_devices',
      device.toDbMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<DeviceInformation?> getLatestPairedDevice() async {
    final db = await _dbHelper.database;
    final rows = await db.query(
      'paired_devices',
      orderBy: 'paired_at_ms DESC',
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return DeviceInformation.fromDbMap(rows.first);
  }

  Future<void> clearAll() async {
    final db = await _dbHelper.database;
    await db.delete('paired_devices');
  }
}
