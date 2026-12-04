import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:lion_of_judah_school_connect/data/fee_payment_sync_coordinator.dart';
import 'package:lion_of_judah_school_connect/data/local_database.dart';

const schoolId = '10000000-0000-4000-8000-000000000001';
const actorUserId = '10000000-0000-4000-8000-000000000011';
const operationId = '10000000-0000-4000-8000-000000000101';
const draftId = '10000000-0000-4000-8000-000000000201';
const invoiceId = '10000000-0000-4000-8000-000000000091';

Future<Database> _openDatabase() async {
  final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
  await db.execute('''
    CREATE TABLE fee_payment_drafts (
      id TEXT PRIMARY KEY,
      school_id TEXT NOT NULL,
      invoice_id TEXT NOT NULL,
      amount_paid_pesewas INTEGER NOT NULL,
      payment_method TEXT NOT NULL,
      reference_note TEXT,
      operation_id TEXT NOT NULL UNIQUE,
      received_at_device TEXT NOT NULL,
      sync_state TEXT NOT NULL,
      receipt_number TEXT,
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

Future<void> _seedPayment(Database db) async {
  const receivedAt = '2026-12-04T08:00:00.000Z';
  await db.insert('fee_payment_drafts', {
    'id': draftId,
    'school_id': schoolId,
    'invoice_id': invoiceId,
    'amount_paid_pesewas': 25000,
    'payment_method': 'mobile_money_manual',
    'reference_note': 'Reference 123',
    'operation_id': operationId,
    'received_at_device': receivedAt,
    'sync_state': 'pending',
    'receipt_number': null,
    'created_at': receivedAt,
    'updated_at': receivedAt,
  });
  await db.insert('sync_outbox', {
    'operation_id': operationId,
    'school_id': schoolId,
    'actor_user_id': actorUserId,
    'entity_type': 'fee_payment',
    'entity_id': draftId,
    'operation_type': 'fee.payment.create',
    'payload_json': jsonEncode({
      'operationId': operationId,
      'invoiceId': invoiceId,
      'amountPaidPesewas': 25000,
      'paymentMethod': 'mobile_money_manual',
      'referenceNote': 'Reference 123',
      'receivedAtDevice': receivedAt,
    }),
    'schema_version': 1,
    'created_at_device': receivedAt,
    'sync_state': 'pending',
    'retry_count': 0,
    'last_error': null,
  });
}

Future<Map<String, Object?>> _row(Database db, String table) async {
  final rows = await db.query(table);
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
    await _seedPayment(rawDatabase);
  });

  tearDown(() async {
    await rawDatabase.close();
  });

  group('FeePaymentSyncCoordinator retryable HTTP responses', () {
    test('keeps payment pending on rate limit and exposes Retry-After', () async {
      final coordinator = FeePaymentSyncCoordinator(
        apiBaseUri: Uri.parse('https://school.example'),
        accessTokenProvider: () async => 'test-token',
        httpClient: MockClient((request) async {
          expect(request.method, 'POST');
          expect(request.headers['authorization'], 'Bearer test-token');
          expect(request.url.path, '/v1/schools/$schoolId/fees/payments/sync');
          return http.Response(
            jsonEncode({'code': 'RATE_LIMITED'}),
            429,
            headers: {'retry-after': '45'},
          );
        }),
        localDatabase: localDatabase,
      );

      await expectLater(
        coordinator.syncPending(schoolId: schoolId, actorUserId: actorUserId),
        throwsA(
          isA<FeePaymentSyncException>()
              .having((error) => error.code, 'code', 'rate_limited')
              .having((error) => error.statusCode, 'statusCode', 429)
              .having((error) => error.retryAfterSeconds, 'retryAfter', 45),
        ),
      );

      expect((await _row(rawDatabase, 'sync_outbox'))['sync_state'], 'pending');
      expect((await _row(rawDatabase, 'sync_outbox'))['last_error'], isNull);
      expect((await _row(rawDatabase, 'fee_payment_drafts'))['sync_state'], 'pending');
      expect((await _row(rawDatabase, 'fee_payment_drafts'))['receipt_number'], isNull);
      coordinator.close();
    });

    test('keeps payment pending for temporary timeout, not-ready and server errors', () async {
      const statuses = <int>[408, 425, 503];
      const codes = <int, String>{
        408: 'request_timeout',
        425: 'server_not_ready',
        503: 'sync_server_error',
      };

      for (final status in statuses) {
        final coordinator = FeePaymentSyncCoordinator(
          apiBaseUri: Uri.parse('https://school.example'),
          accessTokenProvider: () async => 'test-token',
          httpClient: MockClient((_) async => http.Response('{}', status)),
          localDatabase: localDatabase,
        );

        await expectLater(
          coordinator.syncPending(schoolId: schoolId, actorUserId: actorUserId),
          throwsA(
            isA<FeePaymentSyncException>()
                .having((error) => error.code, 'code', codes[status])
                .having((error) => error.statusCode, 'statusCode', status),
          ),
        );
        expect((await _row(rawDatabase, 'sync_outbox'))['sync_state'], 'pending');
        expect((await _row(rawDatabase, 'fee_payment_drafts'))['sync_state'], 'pending');
        coordinator.close();
      }
    });

    test('marks payment confirmed only after the server supplies a receipt', () async {
      final coordinator = FeePaymentSyncCoordinator(
        apiBaseUri: Uri.parse('https://school.example'),
        accessTokenProvider: () async => 'test-token',
        httpClient: MockClient((_) async => http.Response(
          jsonEncode({
            'status': 'accepted',
            'receiptNumber': 'RCPT-TEST-001',
          }),
          200,
        )),
        localDatabase: localDatabase,
      );

      final summary = await coordinator.syncPending(
        schoolId: schoolId,
        actorUserId: actorUserId,
      );

      expect(summary.submitted, 1);
      expect(summary.synced, 1);
      expect(summary.failed, 0);
      expect(summary.conflicted, 0);
      expect((await _row(rawDatabase, 'sync_outbox'))['sync_state'], 'synced');
      final payment = await _row(rawDatabase, 'fee_payment_drafts');
      expect(payment['sync_state'], 'synced');
      expect(payment['receipt_number'], 'RCPT-TEST-001');
      coordinator.close();
    });

    test('keeps payment pending when the server returns an empty receipt', () async {
      final coordinator = FeePaymentSyncCoordinator(
        apiBaseUri: Uri.parse('https://school.example'),
        accessTokenProvider: () async => 'test-token',
        httpClient: MockClient((_) async => http.Response(
          jsonEncode({
            'status': 'accepted',
            'receiptNumber': '   ',
          }),
          200,
        )),
        localDatabase: localDatabase,
      );

      await expectLater(
        coordinator.syncPending(schoolId: schoolId, actorUserId: actorUserId),
        throwsA(
          isA<FeePaymentSyncException>()
              .having((error) => error.code, 'code', 'invalid_server_response'),
        ),
      );

      expect((await _row(rawDatabase, 'sync_outbox'))['sync_state'], 'pending');
      expect((await _row(rawDatabase, 'sync_outbox'))['last_error'], isNull);
      expect((await _row(rawDatabase, 'fee_payment_drafts'))['sync_state'], 'pending');
      expect((await _row(rawDatabase, 'fee_payment_drafts'))['receipt_number'], isNull);
      coordinator.close();
    });

    test('does not treat an ordinary client rejection as retryable', () async {
      final coordinator = FeePaymentSyncCoordinator(
        apiBaseUri: Uri.parse('https://school.example'),
        accessTokenProvider: () async => 'test-token',
        httpClient: MockClient((_) async => http.Response(
          jsonEncode({'code': 'INVALID_FEE_PAYMENT'}),
          400,
        )),
        localDatabase: localDatabase,
      );

      final summary = await coordinator.syncPending(
        schoolId: schoolId,
        actorUserId: actorUserId,
      );

      expect(summary.failed, 1);
      expect((await _row(rawDatabase, 'sync_outbox'))['sync_state'], 'failed');
      expect((await _row(rawDatabase, 'fee_payment_drafts'))['sync_state'], 'failed');
      coordinator.close();
    });
  });

  group('feePaymentOperationFromOutboxRow', () {
    test('converts queued payment without sending local actor identity', () {
      final operation = feePaymentOperationFromOutboxRow({
        'operation_id': operationId,
        'actor_user_id': 'local-admin-id',
        'created_at_device': '2026-12-02T09:00:00.000Z',
        'payload_json': jsonEncode({
          'operationId': operationId,
          'invoiceId': invoiceId,
          'amountPaidPesewas': 25000,
          'paymentMethod': 'mobile_money_manual',
          'referenceNote': 'MoMo reference 123',
          'receivedAtDevice': '2026-12-02T09:00:00.000Z',
        }),
      });
      expect(operation['operationId'], operationId);
      expect(operation['invoiceId'], invoiceId);
      expect(operation['amountPaidPesewas'], 25000);
      expect(operation['paymentMethod'], 'mobile_money_manual');
      expect(operation['referenceNote'], 'MoMo reference 123');
      expect(operation.containsKey('actorUserId'), isFalse);
      expect(operation.containsKey('actor_user_id'), isFalse);
    });

    test('does not send an outbox item whose operation ID differs from its payload', () {
      expect(
        () => feePaymentOperationFromOutboxRow({
          'operation_id': operationId,
          'payload_json': jsonEncode({
            'operationId': '10000000-0000-4000-8000-000000000102',
            'invoiceId': invoiceId,
            'amountPaidPesewas': 25000,
            'paymentMethod': 'cash',
            'receivedAtDevice': '2026-12-02T09:00:00.000Z',
          }),
        }),
        throwsA(isA<FeePaymentSyncException>()),
      );
    });

    test('keeps malformed queued payments instead of discarding them', () {
      expect(
        () => feePaymentOperationFromOutboxRow({
          'operation_id': operationId,
          'payload_json': '{"amountPaidPesewas":25000}',
        }),
        throwsA(isA<FeePaymentSyncException>()),
      );
    });
  });
}
