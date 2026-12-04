import 'dart:convert';

import 'package:http/http.dart' as http;

import 'local_database.dart';

typedef FeeAccessTokenProvider = Future<String> Function();

class FeePaymentSyncCoordinator {
  FeePaymentSyncCoordinator({
    required this.apiBaseUri,
    required this.accessTokenProvider,
    http.Client? httpClient,
    LocalDatabase? localDatabase,
  })  : _httpClient = httpClient ?? http.Client(),
        _localDatabase = localDatabase ?? LocalDatabase.instance;

  final Uri apiBaseUri;
  final FeeAccessTokenProvider accessTokenProvider;
  final http.Client _httpClient;
  final LocalDatabase _localDatabase;

  Future<FeePaymentSyncSummary> syncPending({
    required String schoolId,
    required String actorUserId,
    int limit = 50,
  }) async {
    if (schoolId.trim().isEmpty || actorUserId.trim().isEmpty) {
      throw ArgumentError('School and signed-in account are required.');
    }
    if (limit < 1 || limit > 200) {
      throw ArgumentError.value(limit, 'limit', 'Must be between 1 and 200.');
    }
    if (apiBaseUri.scheme != 'https') {
      throw const FeePaymentSyncException(
        'https_required',
        'The school sync server must use HTTPS.',
      );
    }
    final token = (await accessTokenProvider()).trim();
    if (token.isEmpty) {
      throw const FeePaymentSyncException(
        'authentication_required',
        'Sign in again before synchronizing fee payments.',
      );
    }

    final db = await _localDatabase.database;
    final rows = await db.query(
      'sync_outbox',
      where: "school_id = ? AND actor_user_id = ? AND entity_type = 'fee_payment' AND operation_type = 'fee.payment.create' AND sync_state = 'pending'",
      whereArgs: [schoolId, actorUserId],
      orderBy: 'created_at_device ASC',
      limit: limit,
    );
    var synced = 0;
    var failed = 0;
    var conflicted = 0;

    for (final row in rows) {
      final operation = feePaymentOperationFromOutboxRow(row);
      final response = await _httpClient
          .post(
            apiBaseUri.resolve(
              '/v1/schools/${Uri.encodeComponent(schoolId)}/fees/payments/sync',
            ),
            headers: {
              'authorization': 'Bearer $token',
              'content-type': 'application/json',
              'accept': 'application/json',
            },
            body: jsonEncode(operation),
          )
          .timeout(const Duration(seconds: 30));

      if (response.statusCode == 401) {
        throw const FeePaymentSyncException(
          'authentication_required',
          'Your session has expired. Sign in again; pending fee payments remain on this device.',
          statusCode: 401,
        );
      }
      if (response.statusCode == 408 ||
          response.statusCode == 425 ||
          response.statusCode == 429 ||
          response.statusCode >= 500) {
        final retryAfterSeconds = _parseRetryAfterSeconds(
          response.headers['retry-after'],
        );
        final code = switch (response.statusCode) {
          408 => 'request_timeout',
          425 => 'server_not_ready',
          429 => 'rate_limited',
          _ => 'sync_server_error',
        };
        throw FeePaymentSyncException(
          code,
          'The school server is temporarily unavailable. Pending fee payments remain on this device and can be retried.',
          statusCode: response.statusCode,
          retryAfterSeconds: retryAfterSeconds,
        );
      }

      String? receiptNumber;
      String localState;
      if (response.statusCode == 200) {
        try {
          final decoded = jsonDecode(response.body);
          if (decoded is! Map ||
              !const {'accepted', 'already_applied'}.contains(decoded['status']) ||
              decoded['receiptNumber'] is! String ||
              (decoded['receiptNumber'] as String).trim().isEmpty) {
            throw const FormatException();
          }
          receiptNumber = decoded['receiptNumber'] as String;
          localState = 'synced';
          synced++;
        } catch (_) {
          throw const FeePaymentSyncException(
            'invalid_server_response',
            'The server response could not be understood. Pending fee payments were kept on this device.',
          );
        }
      } else if (response.statusCode == 409) {
        localState = 'conflict';
        conflicted++;
      } else {
        localState = 'failed';
        failed++;
      }

      final now = DateTime.now().toUtc().toIso8601String();
      await db.transaction((txn) async {
        await txn.update(
          'sync_outbox',
          {
            'sync_state': localState,
            'last_error': localState == 'synced' ? null : 'http_${response.statusCode}',
          },
          where: "operation_id = ? AND school_id = ? AND actor_user_id = ? AND sync_state = 'pending'",
          whereArgs: [row['operation_id'], schoolId, actorUserId],
        );
        await txn.update(
          'fee_payment_drafts',
          {
            'sync_state': localState,
            'receipt_number': receiptNumber,
            'updated_at': now,
          },
          where: "operation_id = ? AND school_id = ? AND sync_state = 'pending'",
          whereArgs: [row['operation_id'], schoolId],
        );
      });
    }
    return FeePaymentSyncSummary(
      submitted: rows.length,
      synced: synced,
      failed: failed,
      conflicted: conflicted,
    );
  }

  void close() => _httpClient.close();
}

int? _parseRetryAfterSeconds(String? value) {
  if (value == null) return null;
  final seconds = int.tryParse(value.trim());
  if (seconds == null || seconds < 0 || seconds > 86400) return null;
  return seconds;
}

Map<String, Object?> feePaymentOperationFromOutboxRow(
  Map<String, Object?> row,
) {
  final operationId = row['operation_id'];
  final rawPayload = row['payload_json'];
  if (operationId is! String || rawPayload is! String) {
    throw const FeePaymentSyncException(
      'invalid_local_outbox',
      'A saved fee payment on this device is incomplete.',
    );
  }
  try {
    final payload = jsonDecode(rawPayload);
    if (payload is! Map ||
        payload['operationId'] != operationId ||
        payload['invoiceId'] is! String ||
        payload['amountPaidPesewas'] is! int ||
        payload['paymentMethod'] is! String ||
        payload['receivedAtDevice'] is! String) {
      throw const FormatException();
    }
    final reference = payload['referenceNote'];
    if (reference != null && reference is! String) throw const FormatException();
    return {
      'operationId': operationId,
      'invoiceId': payload['invoiceId'],
      'amountPaidPesewas': payload['amountPaidPesewas'],
      'paymentMethod': payload['paymentMethod'],
      'referenceNote': reference,
      'receivedAtDevice': payload['receivedAtDevice'],
    };
  } catch (_) {
    throw const FeePaymentSyncException(
      'invalid_local_outbox',
      'A saved fee payment on this device is incomplete. It has not been deleted.',
    );
  }
}

class FeePaymentSyncSummary {
  const FeePaymentSyncSummary({
    required this.submitted,
    required this.synced,
    required this.failed,
    required this.conflicted,
  });

  final int submitted;
  final int synced;
  final int failed;
  final int conflicted;
}

class FeePaymentSyncException implements Exception {
  const FeePaymentSyncException(
    this.code,
    this.message, {
    this.statusCode,
    this.retryAfterSeconds,
  });

  final String code;
  final String message;
  final int? statusCode;
  final int? retryAfterSeconds;

  @override
  String toString() => 'FeePaymentSyncException($code): $message';
}
