import 'package:smart_connect/data/models/notification_data.dart';
import 'package:smart_connect/data/storage/database_helper.dart';
import 'package:sqflite/sqflite.dart';

class NotificationDao {
  NotificationDao({DatabaseHelper? dbHelper})
      : _dbHelper = dbHelper ?? DatabaseHelper.instance;

  final DatabaseHelper _dbHelper;
  static const int maxHistoryRows = 100;

  Future<void> upsert(NotificationData data) async {
    final db = await _dbHelper.database;
    await db.insert(
      'notifications',
      data.toDbMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    await _trimExcessRows(db);
  }

  Future<void> markDismissed(String notificationKey) async {
    final db = await _dbHelper.database;
    await db.update(
      'notifications',
      <String, dynamic>{'is_dismissed': 1},
      where: 'notification_key = ?',
      whereArgs: [notificationKey],
    );
  }

  Future<List<NotificationData>> getHistory({int limit = 50}) async {
    final db = await _dbHelper.database;
    final rows = await db.query(
      'notifications',
      orderBy: 'posted_at_ms DESC',
      limit: limit,
    );
    return rows.map(NotificationData.fromDbMap).toList();
  }

  Future<void> clearAll() async {
    final db = await _dbHelper.database;
    await db.delete('notifications');
  }

  Future<void> _trimExcessRows(Database db) async {
    await db.rawDelete('''
      DELETE FROM notifications
      WHERE notification_key NOT IN (
        SELECT notification_key FROM notifications
        ORDER BY posted_at_ms DESC
        LIMIT $maxHistoryRows
      )
    ''');
  }
}
