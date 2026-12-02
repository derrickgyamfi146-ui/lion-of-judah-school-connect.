import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import 'local_database.dart';

/// Account-partitioned cache for data returned by the guardian-only API routes.
class GuardianDataCacheRepository {
  GuardianDataCacheRepository({LocalDatabase? database})
      : _database = database ?? LocalDatabase.instance;

  final LocalDatabase _database;

  Future<void> save({
    required String userId,
    required String schoolId,
    required String resource,
    required List<Map<String, Object?>> items,
  }) async {
    _validate(userId, schoolId, resource);
    final db = await _database.database;
    await db.insert(
      'cached_guardian_data',
      {
        'user_id': userId,
        'school_id': schoolId,
        'resource': resource,
        'payload_json': jsonEncode(items),
        'fetched_at': DateTime.now().toUtc().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<Map<String, Object?>>> load({
    required String userId,
    required String schoolId,
    required String resource,
  }) async {
    _validate(userId, schoolId, resource);
    final db = await _database.database;
    final rows = await db.query(
      'cached_guardian_data',
      columns: ['payload_json'],
      where: 'user_id = ? AND school_id = ? AND resource = ?',
      whereArgs: [userId, schoolId, resource],
      limit: 1,
    );
    if (rows.isEmpty) return const [];
    try {
      final decoded = jsonDecode(rows.single['payload_json'] as String);
      if (decoded is! List) return const [];
      return decoded.map((item) {
        if (item is! Map) throw const FormatException();
        return item.map((key, value) => MapEntry(key.toString(), value));
      }).toList(growable: false);
    } catch (_) {
      return const [];
    }
  }

  Future<DateTime?> lastFetchedAt({
    required String userId,
    required String schoolId,
    required String resource,
  }) async {
    _validate(userId, schoolId, resource);
    final db = await _database.database;
    final rows = await db.query(
      'cached_guardian_data',
      columns: ['fetched_at'],
      where: 'user_id = ? AND school_id = ? AND resource = ?',
      whereArgs: [userId, schoolId, resource],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return DateTime.tryParse(rows.single['fetched_at'] as String);
  }

  static void _validate(String userId, String schoolId, String resource) {
    if (userId.trim().isEmpty) throw ArgumentError.value(userId, 'userId');
    if (schoolId.trim().isEmpty) throw ArgumentError.value(schoolId, 'schoolId');
    if (resource != 'children' && resource != 'invoices' && resource != 'attendance' && resource != 'results') {
      throw ArgumentError.value(resource, 'resource');
    }
  }
}
