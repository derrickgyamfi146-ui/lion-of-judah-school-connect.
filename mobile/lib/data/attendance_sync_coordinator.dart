import 'dart:convert';

import 'package:http/http.dart' as http;
import 'local_database.dart';

typedef AccessTokenProvider = Future<String> Function();

class AttendanceSyncCoordinator {
  AttendanceSyncCoordinator({
    required this.apiBaseUri,
    required this.accessTokenProvider,
    http.Client? httpClient,
    LocalDatabase? localDatabase,
  })  : _httpClient = httpClient ?? http.Client(),
        _localDatabase = localDatabase ?? LocalDatabase.instance;

  final Uri apiBaseUri;
  final AccessTokenProvider accessTokenProvider;
  final http.Client _httpClient;
  final LocalDatabase _localDatabase;

  Future<AttendanceSyncSummary> syncPending({
    required String schoolId,
    required String actorUserId,
    int limit = 200,
  }) async {
    if (schoolId.trim().isEmpty || actorUserId.trim().isEmpty) {
      throw ArgumentError('School and signed-in account are required.');
    }
    if (limit < 1 || limit > 200) {
      throw ArgumentError.value(limit, 'limit', 'Must be between 1 and 200.');
    }
    if (apiBaseUri.scheme != 'https') {
      throw const AttendanceSyncException(
        'https_required',
        'The school sync server must use HTTPS.',
      );
    }

    final db = await _localDatabase.database;
    final rows = await db.query(
      'sync_outbox',
      where: "school_id = ? AND actor_user_id = ? AND entity_type = 'attendance' AND operation_type = 'create' AND sync_state = 'pending'",
      whereArgs: [schoolId, actorUserId],
      orderBy: 'created_at_device ASC',
      limit: limit,
    );
    if (rows.isEmpty) return const AttendanceSyncSummary.empty();

    final operations = rows.map(attendanceOperationFromOutboxRow).toList();
    final token = (await accessTokenProvider()).trim();
    if (token.isEmpty) {
      throw const AttendanceSyncException(
        'authentication_required',
        'Sign in again before synchronizing attendance.',
      );
    }

    final endpoint = apiBaseUri.resolve(
      '/v1/schools/${Uri.encodeComponent(schoolId)}/attendance/sync',
    );
    final response = await _httpClient
        .post(
          endpoint,
          headers: {
            'authorization': 'Bearer $token',
            'content-type': 'application/json',
            'accept': 'application/json',
          },
          body: jsonEncode({'operations': operations}),
        )
        .timeout(const Duration(seconds: 30));

    if (response.statusCode != 200) {
      var code = 'sync_server_error';
      try {
        final body = jsonDecode(response.body);
        if (body is Map && body['code'] is String) {
          code = body['code'] as String;
        }
      } catch (_) {
        // Keep a safe generic code; never surface server internals.
      }
      throw AttendanceSyncException(
        code,
        'The server did not accept the synchronization request.',
        statusCode: response.statusCode,
      );
    }

    final List<Map<String, Object?>> results;
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is! Map || decoded['results'] is! List) {
        throw const FormatException('Missing results list.');
      }
      results = (decoded['results'] as List).map((item) {
        if (item is! Map) throw const FormatException('Invalid operation result.');
        return item.map((key, value) => MapEntry(key.toString(), value));
      }).toList(growable: false);
    } catch (_) {
      throw const AttendanceSyncException(
        'invalid_server_response',
        'The server response could not be understood. Pending attendance was kept on this device.',
      );
    }

    final requestedIds = operations
        .map((operation) => operation['operationId']! as String)
        .toSet();
    final resultIds = <String>{};
    for (final result in results) {
      final id = result['operationId'];
      final status = result['status'];
      if (id is! String || !requestedIds.contains(id) || !resultIds.add(id)) {
        throw const AttendanceSyncException(
          'invalid_server_response',
          'The server returned unexpected attendance results. Pending attendance was kept on this device.',
        );
      }
      if (!const {'accepted', 'already_applied', 'rejected', 'conflict'}
          .contains(status)) {
        throw const AttendanceSyncException(
          'invalid_server_response',
          'The server returned an unknown attendance result. Pending attendance was kept on this device.',
        );
      }
      if ((status == 'accepted' || status == 'already_applied') &&
          result['serverRecordId'] is! String) {
        throw const AttendanceSyncException(
          'invalid_server_response',
          'The server omitted a saved attendance record ID. Pending attendance was kept on this device.',
        );
      }
    }
    if (resultIds.length != requestedIds.length) {
      throw const AttendanceSyncException(
        'incomplete_server_response',
        'The server did not return a result for every attendance item. Pending attendance was kept on this device.',
      );
    }

    final now = DateTime.now().toUtc().toIso8601String();
    await db.transaction((txn) async {
      for (final result in results) {
        final operationId = result['operationId']! as String;
        final status = result['status']! as String;
        final localState = switch (status) {
          'accepted' || 'already_applied' => 'synced',
          'rejected' => 'failed',
          'conflict' => 'conflict',
          _ => 'pending',
        };
        final serverRecordId = result['serverRecordId'] as String?;
        final errorCode = result['errorCode'] as String?;

        await txn.update(
          'sync_outbox',
          {
            'sync_state': localState,
            'last_error': localState == 'synced' ? null : (errorCode ?? status),
          },
          where: "operation_id = ? AND school_id = ? AND actor_user_id = ? AND sync_state = 'pending'",
          whereArgs: [operationId, schoolId, actorUserId],
        );
        await txn.update(
          'attendance_drafts',
          {
            'sync_state': localState,
            'server_record_id': serverRecordId,
            'updated_at': now,
          },
          where: "operation_id = ? AND school_id = ? AND sync_state = 'pending'",
          whereArgs: [operationId, schoolId],
        );
      }
    });

    var synced = 0;
    var rejected = 0;
    var conflicted = 0;
    for (final result in results) {
      switch (result['status']) {
        case 'accepted':
        case 'already_applied':
          synced++;
          break;
        case 'rejected':
          rejected++;
          break;
        case 'conflict':
          conflicted++;
          break;
      }
    }
    return AttendanceSyncSummary(
      submitted: operations.length,
      synced: synced,
      rejected: rejected,
      conflicted: conflicted,
    );
  }

  void close() => _httpClient.close();
}

Map<String, Object?> attendanceOperationFromOutboxRow(
  Map<String, Object?> row,
) {
  final operationId = row['operation_id'];
  final rawPayload = row['payload_json'];
  if (operationId is! String || rawPayload is! String) {
    throw const AttendanceSyncException(
      'invalid_local_outbox',
      'A saved attendance item on this device is incomplete.',
    );
  }

  try {
    final payload = jsonDecode(rawPayload);
    if (payload is! Map) throw const FormatException('Invalid attendance payload.');
    final classId = payload['class_id'];
    final studentId = payload['student_id'];
    final attendanceDate = payload['attendance_date'];
    final status = payload['status'];
    final reason = payload['reason'];
    final deviceRecordedAt = payload['updated_at_device'] ??
        payload['created_at_device'] ?? row['created_at_device'];

    if (classId is! String ||
        studentId is! String ||
        attendanceDate is! String ||
        status is! String ||
        deviceRecordedAt is! String ||
        (reason != null && reason is! String)) {
      throw const FormatException('Missing attendance fields.');
    }

    return {
      'operationId': operationId,
      'classId': classId,
      'studentId': studentId,
      'attendanceDate': attendanceDate,
      'status': status,
      'reason': reason,
      'deviceRecordedAt': deviceRecordedAt,
    };
  } catch (_) {
    throw const AttendanceSyncException(
      'invalid_local_outbox',
      'A saved attendance item on this device is incomplete. It has not been deleted.',
    );
  }
}

class AttendanceSyncSummary {
  const AttendanceSyncSummary({
    required this.submitted,
    required this.synced,
    required this.rejected,
    required this.conflicted,
  });

  const AttendanceSyncSummary.empty()
      : submitted = 0,
        synced = 0,
        rejected = 0,
        conflicted = 0;

  final int submitted;
  final int synced;
  final int rejected;
  final int conflicted;
}

class AttendanceSyncException implements Exception {
  const AttendanceSyncException(
    this.code,
    this.message, {
    this.statusCode,
  });

  final String code;
  final String message;
  final int? statusCode;

  @override
  String toString() => 'AttendanceSyncException($code): $message';
}
