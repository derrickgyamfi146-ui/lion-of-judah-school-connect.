import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import 'local_database.dart';

/// Account- and school-scoped cache of server-authorized marks-entry choices.
/// A cache is a convenience for offline work, never an authorization boundary.
class ResultEntryOptionsCacheRepository {
  ResultEntryOptionsCacheRepository({LocalDatabase? localDatabase})
      : _localDatabase = localDatabase ?? LocalDatabase.instance;

  final LocalDatabase _localDatabase;
  static const _allClassesKey = '__all_classes__';
  static const _keys = ['classes', 'students', 'subjects', 'terms'];

  Future<void> save({
    required String userId,
    required String schoolId,
    required Map<String, List<Map<String, Object?>>> options,
    String? classId,
  }) async {
    _validateScope(userId, schoolId);
    if (classId != null && classId.trim().isEmpty) {
      throw ArgumentError.value(classId, 'classId');
    }
    for (final key in _keys) {
      if (!options.containsKey(key)) {
        throw ArgumentError('Missing authorized result option list: $key');
      }
    }
    final db = await _localDatabase.database;
    await db.insert(
      'cached_result_entry_options',
      {
        'user_id': userId,
        'school_id': schoolId,
        'class_key': classId ?? _allClassesKey,
        'payload_json': jsonEncode(options),
        'fetched_at': DateTime.now().toUtc().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<Map<String, List<Map<String, Object?>>>?> load({
    required String userId,
    required String schoolId,
    String? classId,
  }) async {
    _validateScope(userId, schoolId);
    final db = await _localDatabase.database;
    final rows = await db.query(
      'cached_result_entry_options',
      where: 'user_id = ? AND school_id = ? AND class_key = ?',
      whereArgs: [userId, schoolId, classId ?? _allClassesKey],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    try {
      final decoded = jsonDecode(rows.single['payload_json'] as String);
      if (decoded is! Map) return null;
      final result = <String, List<Map<String, Object?>>>{};
      for (final key in _keys) {
        final value = decoded[key];
        if (value is! List) return null;
        result[key] = value.map((item) {
          if (item is! Map) throw const FormatException();
          return item.map((k, v) => MapEntry(k.toString(), v));
        }).toList(growable: false);
      }
      return result;
    } catch (_) {
      return null;
    }
  }

  static void _validateScope(String userId, String schoolId) {
    if (userId.trim().isEmpty || schoolId.trim().isEmpty) {
      throw ArgumentError('A signed-in user and school are required.');
    }
  }
}
