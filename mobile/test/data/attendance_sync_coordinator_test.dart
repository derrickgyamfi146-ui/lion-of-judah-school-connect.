import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:lion_of_judah_school_connect/data/attendance_sync_coordinator.dart';
import 'package:lion_of_judah_school_connect/data/local_database.dart';

const schoolId = '10000000-0000-4000-8000-000000000001';
const actorUserId = '10000000-0000-4000-8000-000000000011';
const otherActorUserId = '10000000-0000-4000-8000-000000000012';
const studentId = '10000000-0000-4000-8000-000000000051';
const classId = '10000000-0000-4000-8000-000000000041';
const deviceTime = '2026-12-01T08:00:00.000Z';

String _uuid(int value) =>
    '10000000-0000-4000-8000-\${value.toString().padLeft(12, '0')}';

Future<Database> _openDatabase() async {
  final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
  await db.execute('''
    CREATE TABLE attendance_drafts (
      id TEXT PRIMARY KEY,
      school_id TEXT NOT NULL,
      student_id TEXT NOT NULL,
      class_id TEXT NOT NULL,
      attendance_date TEXT NOT NULL,
      status TEXT NOT NULL,
      reason TEXT,
      operation_id TEXT NOT NULL UNIQUE,
      server_record_id TEXT,
      sync_state TEXT NOT NULL,
      created_at TEXT NOT NULL,
      updated_at TEXT NOT NULL
    )
  ''');
  await db.execute('''
    CREATE TABLE sync_outbox (
      operation_id TEXT PRIMARY KEY,
      school_id TEXT NOT NULL,
      actor_user_id TEXT NOT NULL,
      entity_type TEXT NOT NULL,
      entity_id TEXT NOT NULL,
      operation_type TEXT NOT NULL,
      payload_json TEXT NOT NULL,
      schema_version INTEGER NOT NULL,
      created_at_device TEXT NOT NULL,
      sync_state TEXT NOT NULL,
      retry_count INTEGER NOT NULL DEFAULT 0,
      last_error TEXT
    )
  ''');
  return db;
}

Future<void> _seedAttendance(
  Database db, {
  required int number,
  String school = schoolId,
  String actor = actorUserId,
  String status = 'present',
}) async {
  final operationId = _uuid(number);
  final draftId = _uuid(number + 1000);
  final recordedAt = DateTime.utc(2026, 12, 1, 8, number % 60).toIso8601String();
  await db.insert('attendance_drafts', {
    'id': draftId,
    'school_id': school,
    'student_id': studentId,
    'class_id': classId,
    'attendance_date': '2026-12-01',
    'status': status,
    'reason': null,
    'operation_id': operationId,
    'server_record_id': null,
    'sync_state': 'pending',
    'created_at': recordedAt,
    'updated_at': recordedAt,
  });
  await db.insert('sync_outbox', {
    'operation_id': operationId,
    'school_id': school,
    'actor_user_id': actor,
    'entity_type': 'attendance',
    'entity_id': draftId,
    'operation_type': 'create',
    'payload_json': jsonEncode({
      'school_id': school,
      'student_id': studentId,
      'class_id': classId,
      'attendance_date': '2026-12-01',
      'status': status,
      'reason': null,
      'created_at_device': recordedAt,
    }),
    'schema_version': 1,
    'created_at_device': recordedAt,
    'sync_state': 'pending',
    'retry_count': 0,
    'last_error': null,
  });
}

Future<Map<String, Object?>> _outboxRow(Database db, String operationId) async {
  final rows = await db.query(
    'sync_outbox',
    where: 'operation_id = ?',
    whereArgs: [operationId],
  );
  return rows.single;
}

Future<Map<String, Object?>> _draftRow(Database db, String operationId) async {
  final rows = await db.query(
    'attendance_drafts',
    where: 'operation_id = ?',
    whereArgs: [operationId],
  );
  return rows.single;
}

void main() {
  late Database rawDatabase;
  late LocalDatabase localDatabase;

  setUpAll(() {
    sqfliteFfiInit();
  });

  setUp(() async {
    rawDatabase = await _openDatabase();
    localDatabase = LocalDatabase.forTesting(rawDatabase);
  });

  tearDown(() async {
    await rawDatabase.close();
  });

  group('AttendanceSyncCoordinator.syncPending', () {
    test('sends only the signed-in user pending attendance over HTTPS', () async {
      await _seedAttendance(rawDatabase, number: 71);
      await _seedAttendance(
        rawDatabase,
        number: 72,
        actor: otherActorUserId,
      );
      var requestCount = 0;
      final httpClient = MockClient((request) async {
        requestCount++;
        expect(request.method, 'POST');
        expect(
          request.url,
          Uri.parse('https://school.example/v1/schools/$schoolId/attendance/sync'),
        );
        expect(request.headers['authorization'], 'Bearer test-admin-token');
        expect(request.headers['content-type'], 'application/json');
        expect(request.headers['accept'], 'application/json');
        final body = jsonDecode(request.body) as Map<String, Object?>;
        final operations = body['operations'] as List;
        expect(operations, hasLength(1));
        final operation = operations.single as Map;
        expect(operation['operationId'], _uuid(71));
        expect(operation['studentId'], studentId);
        expect(operation['classId'], classId);
        expect(operation.containsKey('actorUserId'), isFalse);
        expect(operation.containsKey('actor_user_id'), isFalse);
        return http.Response(jsonEncode({
          'results': [
            {
              'operationId': _uuid(71),
              'status': 'accepted',
              'serverRecordId': _uuid(9001),
            },
          ],
        }), 200);
      });
      final coordinator = AttendanceSyncCoordinator(
        apiBaseUri: Uri.parse('https://school.example'),
        accessTokenProvider: () async => ' test-admin-token ',
        httpClient: httpClient,
        localDatabase: localDatabase,
      );

      final summary = await coordinator.syncPending(
        schoolId: schoolId,
        actorUserId: actorUserId,
      );

      expect(requestCount, 1);
      expect(summary.submitted, 1);
      expect(summary.synced, 1);
      expect(summary.rejected, 0);
      expect(summary.conflicted, 0);
      final outbox = await _outboxRow(rawDatabase, _uuid(71));
      final draft = await _draftRow(rawDatabase, _uuid(71));
      expect(outbox['sync_state'], 'synced');
      expect(outbox['last_error'], isNull);
      expect(draft['sync_state'], 'synced');
      expect(draft['server_record_id'], _uuid(9001));
      expect((await _outboxRow(rawDatabase, _uuid(72)))['sync_state'], 'pending');
      coordinator.close();
    });

    test('maps accepted, already-applied, rejected and conflict results locally', () async {
      for (var i = 1; i <= 4; i++) {
        await _seedAttendance(rawDatabase, number: 80 + i);
      }
      final httpClient = MockClient((_) async {
        return http.Response(jsonEncode({
          'results': [
            {
              'operationId': _uuid(81),
              'status': 'accepted',
              'serverRecordId': _uuid(9011),
            },
            {
              'operationId': _uuid(82),
              'status': 'already_applied',
              'serverRecordId': _uuid(9012),
            },
            {
              'operationId': _uuid(83),
              'status': 'rejected',
              'errorCode': 'NOT_AUTHORIZED_FOR_CLASS',
            },
            {
              'operationId': _uuid(84),
              'status': 'conflict',
            },
          ],
        }), 200);
      });
      final coordinator = AttendanceSyncCoordinator(
        apiBaseUri: Uri.parse('https://school.example'),
        accessTokenProvider: () async => 'test-admin-token',
        httpClient: httpClient,
        localDatabase: localDatabase,
      );

      final summary = await coordinator.syncPending(
        schoolId: schoolId,
        actorUserId: actorUserId,
      );

      expect(summary.submitted, 4);
      expect(summary.synced, 2);
      expect(summary.rejected, 1);
      expect(summary.conflicted, 1);
      expect((await _outboxRow(rawDatabase, _uuid(81)))['sync_state'], 'synced');
      expect((await _draftRow(rawDatabase, _uuid(82)))['server_record_id'], _uuid(9012));
      expect((await _outboxRow(rawDatabase, _uuid(83)))['sync_state'], 'failed');
      expect((await _outboxRow(rawDatabase, _uuid(83)))['last_error'], 'NOT_AUTHORIZED_FOR_CLASS');
      expect((await _draftRow(rawDatabase, _uuid(83)))['sync_state'], 'failed');
      expect((await _outboxRow(rawDatabase, _uuid(84)))['sync_state'], 'conflict');
      expect((await _draftRow(rawDatabase, _uuid(84)))['sync_state'], 'conflict');
      coordinator.close();
    });

    test('does not call the server or request a token when there is no pending work', () async {
      var tokenCalls = 0;
      var requestCalls = 0;
      final coordinator = AttendanceSyncCoordinator(
        apiBaseUri: Uri.parse('https://school.example'),
        accessTokenProvider: () async {
          tokenCalls++;
          return 'test-token';
        },
        httpClient: MockClient((_) async {
          requestCalls++;
          return http.Response('{}', 200);
        }),
        localDatabase: localDatabase,
      );

      final result = await coordinator.syncPending(
        schoolId: schoolId,
        actorUserId: actorUserId,
      );

      expect(result.submitted, 0);
      expect(result.synced, 0);
      expect(tokenCalls, 0);
      expect(requestCalls, 0);
      coordinator.close();
    });

    test('keeps pending data when the server returns an error', () async {
      await _seedAttendance(rawDatabase, number: 91);
      final coordinator = AttendanceSyncCoordinator(
        apiBaseUri: Uri.parse('https://school.example'),
        accessTokenProvider: () async => 'test-token',
        httpClient: MockClient((_) async => http.Response(
          jsonEncode({'code': 'SERVICE_UNAVAILABLE'}),
          503,
        )),
        localDatabase: localDatabase,
      );

      await expectLater(
        coordinator.syncPending(schoolId: schoolId, actorUserId: actorUserId),
        throwsA(
          isA<AttendanceSyncException>()
              .having((error) => error.code, 'code', 'SERVICE_UNAVAILABLE')
              .having((error) => error.statusCode, 'statusCode', 503),
        ),
      );
      expect((await _outboxRow(rawDatabase, _uuid(91)))['sync_state'], 'pending');
      expect((await _draftRow(rawDatabase, _uuid(91)))['sync_state'], 'pending');
      coordinator.close();
    });

    test('keeps pending data after a network exception', () async {
      await _seedAttendance(rawDatabase, number: 92);
      final coordinator = AttendanceSyncCoordinator(
        apiBaseUri: Uri.parse('https://school.example'),
        accessTokenProvider: () async => 'test-token',
        httpClient: MockClient((_) async => throw const SocketException('offline')),
        localDatabase: localDatabase,
      );

      await expectLater(
        coordinator.syncPending(schoolId: schoolId, actorUserId: actorUserId),
        throwsA(isA<SocketException>()),
      );
      expect((await _outboxRow(rawDatabase, _uuid(92)))['sync_state'], 'pending');
      expect((await _draftRow(rawDatabase, _uuid(92)))['sync_state'], 'pending');
      coordinator.close();
    });

    test('keeps every item pending when the server response is incomplete', () async {
      await _seedAttendance(rawDatabase, number: 93);
      await _seedAttendance(rawDatabase, number: 94);
      final coordinator = AttendanceSyncCoordinator(
        apiBaseUri: Uri.parse('https://school.example'),
        accessTokenProvider: () async => 'test-token',
        httpClient: MockClient((_) async => http.Response(jsonEncode({
          'results': [
            {
              'operationId': _uuid(93),
              'status': 'accepted',
              'serverRecordId': _uuid(9033),
            },
          ],
        }), 200)),
        localDatabase: localDatabase,
      );

      await expectLater(
        coordinator.syncPending(schoolId: schoolId, actorUserId: actorUserId),
        throwsA(
          isA<AttendanceSyncException>().having(
            (error) => error.code,
            'code',
            'incomplete_server_response',
          ),
        ),
      );
      for (final id in [_uuid(93), _uuid(94)]) {
        expect((await _outboxRow(rawDatabase, id))['sync_state'], 'pending');
        expect((await _draftRow(rawDatabase, id))['sync_state'], 'pending');
      }
      coordinator.close();
    });

    test('does not update local rows when the server returns an unknown operation ID', () async {
      await _seedAttendance(rawDatabase, number: 95);
      final coordinator = AttendanceSyncCoordinator(
        apiBaseUri: Uri.parse('https://school.example'),
        accessTokenProvider: () async => 'test-token',
        httpClient: MockClient((_) async => http.Response(jsonEncode({
          'results': [
            {
              'operationId': _uuid(999),
              'status': 'accepted',
              'serverRecordId': _uuid(9095),
            },
          ],
        }), 200)),
        localDatabase: localDatabase,
      );

      await expectLater(
        coordinator.syncPending(schoolId: schoolId, actorUserId: actorUserId),
        throwsA(
          isA<AttendanceSyncException>().having(
            (error) => error.code,
            'code',
            'invalid_server_response',
          ),
        ),
      );
      expect((await _outboxRow(rawDatabase, _uuid(95)))['sync_state'], 'pending');
      expect((await _draftRow(rawDatabase, _uuid(95)))['sync_state'], 'pending');
      coordinator.close();
    });

    test('requires a non-empty access token before upload', () async {
      await _seedAttendance(rawDatabase, number: 96);
      var requestCalls = 0;
      final coordinator = AttendanceSyncCoordinator(
        apiBaseUri: Uri.parse('https://school.example'),
        accessTokenProvider: () async => ' ',
        httpClient: MockClient((_) async {
          requestCalls++;
          return http.Response('{}', 200);
        }),
        localDatabase: localDatabase,
      );

      await expectLater(
        coordinator.syncPending(schoolId: schoolId, actorUserId: actorUserId),
        throwsA(
          isA<AttendanceSyncException>().having(
            (error) => error.code,
            'code',
            'authentication_required',
          ),
        ),
      );
      expect(requestCalls, 0);
      expect((await _outboxRow(rawDatabase, _uuid(96)))['sync_state'], 'pending');
      coordinator.close();
    });

    test('requires HTTPS before accessing local pending records', () async {
      var tokenCalls = 0;
      final coordinator = AttendanceSyncCoordinator(
        apiBaseUri: Uri.parse('http://school.example'),
        accessTokenProvider: () async {
          tokenCalls++;
          return 'test-token';
        },
        httpClient: MockClient((_) async => http.Response('{}', 200)),
        localDatabase: localDatabase,
      );

      await expectLater(
        coordinator.syncPending(schoolId: schoolId, actorUserId: actorUserId),
        throwsA(
          isA<AttendanceSyncException>()
              .having((error) => error.code, 'code', 'https_required'),
        ),
      );
      expect(tokenCalls, 0);
      coordinator.close();
    });

    test('respects the requested outbox batch limit', () async {
      for (var i = 1; i <= 3; i++) {
        await _seedAttendance(rawDatabase, number: 100 + i);
      }
      var submittedOperations = 0;
      final coordinator = AttendanceSyncCoordinator(
        apiBaseUri: Uri.parse('https://school.example'),
        accessTokenProvider: () async => 'test-token',
        httpClient: MockClient((request) async {
          final body = jsonDecode(request.body) as Map<String, Object?>;
          final operations = body['operations'] as List;
          submittedOperations = operations.length;
          return http.Response(jsonEncode({
            'results': operations.map((operation) {
              final id = (operation as Map)['operationId'] as String;
              return {
                'operationId': id,
                'status': 'accepted',
                'serverRecordId': _uuid(9100 + submittedOperations),
              };
            }).toList(),
          }), 200);
        }),
        localDatabase: localDatabase,
      );

      final summary = await coordinator.syncPending(
        schoolId: schoolId,
        actorUserId: actorUserId,
        limit: 2,
      );

      expect(submittedOperations, 2);
      expect(summary.submitted, 2);
      expect((await _outboxRow(rawDatabase, _uuid(101)))['sync_state'], 'synced');
      expect((await _outboxRow(rawDatabase, _uuid(102)))['sync_state'], 'synced');
      expect((await _outboxRow(rawDatabase, _uuid(103)))['sync_state'], 'pending');
      coordinator.close();
    });
  });

  group('attendanceOperationFromOutboxRow', () {
    test('converts local payload to API fields without sending local actor ID', () {
      final operation = attendanceOperationFromOutboxRow({
        'operation_id': _uuid(71),
        'actor_user_id': 'local-user-id',
        'created_at_device': deviceTime,
        'payload_json': jsonEncode({
          'school_id': schoolId,
          'student_id': studentId,
          'class_id': classId,
          'attendance_date': '2026-12-01',
          'status': 'present',
          'reason': null,
          'created_at_device': deviceTime,
        }),
      });

      expect(operation['operationId'], _uuid(71));
      expect(operation['studentId'], studentId);
      expect(operation['classId'], classId);
      expect(operation['attendanceDate'], '2026-12-01');
      expect(operation['status'], 'present');
      expect(operation['deviceRecordedAt'], deviceTime);
      expect(operation.containsKey('actorUserId'), isFalse);
      expect(operation.containsKey('actor_user_id'), isFalse);
    });

    test('keeps the optional reason when present', () {
      final operation = attendanceOperationFromOutboxRow({
        'operation_id': _uuid(71),
        'created_at_device': deviceTime,
        'payload_json': jsonEncode({
          'student_id': studentId,
          'class_id': classId,
          'attendance_date': '2026-12-01',
          'status': 'excused',
          'reason': 'Medical appointment',
        }),
      });

      expect(operation['reason'], 'Medical appointment');
      expect(operation['deviceRecordedAt'], deviceTime);
    });

    test('does not discard an incomplete local outbox item', () {
      expect(
        () => attendanceOperationFromOutboxRow({
          'operation_id': _uuid(71),
          'payload_json': '{"status":"present"}',
        }),
        throwsA(isA<AttendanceSyncException>()),
      );
    });
  });
}
