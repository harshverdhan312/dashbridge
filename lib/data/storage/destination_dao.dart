import 'package:smart_connect/data/models/navigation_destination.dart';
import 'package:smart_connect/data/storage/database_helper.dart';
import 'package:sqflite/sqflite.dart';

class DestinationDao {
  DestinationDao({DatabaseHelper? dbHelper})
      : _dbHelper = dbHelper ?? DatabaseHelper.instance;

  final DatabaseHelper _dbHelper;

  Future<void> saveRecentDestination(NavigationDestination destination) async {
    final db = await _dbHelper.database;
    await db.insert(
      'recent_destinations',
      destination.toDbMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<NavigationDestination>> getRecentDestinations({int limit = 10}) async {
    final db = await _dbHelper.database;
    final rows = await db.query(
      'recent_destinations',
      orderBy: 'last_used_at_ms DESC',
      limit: limit,
    );
    return rows.map(NavigationDestination.fromDbMap).toList();
  }

  Future<void> cacheRouteJson({
    required String sessionId,
    required String routeJson,
  }) async {
    final db = await _dbHelper.database;
    await db.insert(
      'cached_routes',
      <String, dynamic>{
        'session_id': sessionId,
        'route_json': routeJson,
        'cached_at_ms': DateTime.now().millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<String?> getCachedRouteJson(String sessionId) async {
    final db = await _dbHelper.database;
    final rows = await db.query(
      'cached_routes',
      where: 'session_id = ?',
      whereArgs: [sessionId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return rows.first['route_json'] as String?;
  }
}
