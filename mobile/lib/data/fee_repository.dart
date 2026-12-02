import 'dart:convert';

import 'package:uuid/uuid.dart';

import 'local_database.dart';

const feePaymentMethods = <String>{
  'cash',
  'bank_transfer',
  'mobile_money_manual',
  'cheque',
  'other',
};

class CachedFeeInvoice {
  const CachedFeeInvoice({
    required this.id,
    required this.schoolId,
    required this.studentId,
    required this.invoiceNumber,
    required this.description,
    required this.amountDuePesewas,
    required this.amountPaidPesewas,
    required this.balancePesewas,
    required this.currency,
    required this.status,
    this.dueDate,
    required this.updatedAt,
  });

  final String id;
  final String schoolId;
  final String studentId;
  final String invoiceNumber;
  final String description;
  final int amountDuePesewas;
  final int amountPaidPesewas;
  final int balancePesewas;
  final String currency;
  final String status;
  final String? dueDate;
  final String updatedAt;

  Map<String, Object?> toMap() => {
        'id': id,
        'school_id': schoolId,
        'student_id': studentId,
        'invoice_number': invoiceNumber,
        'description': description,
        'amount_due_pesewas': amountDuePesewas,
        'amount_paid_pesewas': amountPaidPesewas,
        'balance_pesewas': balancePesewas,
        'currency': currency,
        'status': status,
        'due_date': dueDate,
        'updated_at': updatedAt,
      };

  factory CachedFeeInvoice.fromMap(Map<String, Object?> map) => CachedFeeInvoice(
        id: map['id'] as String,
        schoolId: map['school_id'] as String,
        studentId: map['student_id'] as String,
        invoiceNumber: map['invoice_number'] as String,
        description: map['description'] as String,
        amountDuePesewas: map['amount_due_pesewas'] as int,
        amountPaidPesewas: map['amount_paid_pesewas'] as int,
        balancePesewas: map['balance_pesewas'] as int,
        currency: map['currency'] as String,
        status: map['status'] as String,
        dueDate: map['due_date'] as String?,
        updatedAt: map['updated_at'] as String,
      );
}

class FeePaymentHistoryRecord {
  const FeePaymentHistoryRecord({
    required this.id,
    required this.invoiceId,
    required this.invoiceNumber,
    required this.amountPaidPesewas,
    required this.paymentMethod,
    required this.receivedAtDevice,
    required this.syncState,
    this.receiptNumber,
    this.referenceNote,
  });

  final String id;
  final String invoiceId;
  final String invoiceNumber;
  final int amountPaidPesewas;
  final String paymentMethod;
  final String receivedAtDevice;
  final String syncState;
  final String? receiptNumber;
  final String? referenceNote;

  bool get isConfirmed => syncState == 'synced' && receiptNumber != null;
}

class FeePaymentDraftResult {
  const FeePaymentDraftResult({
    required this.saved,
    this.operationId,
    this.message,
  });

  final bool saved;
  final String? operationId;
  final String? message;
}

/// Local fee storage only. The server remains authoritative for permissions,
/// invoice balances and acceptance of each payment.
class FeeRepository {
  FeeRepository({
    LocalDatabase? localDatabase,
    Uuid? uuid,
  })  : _localDatabase = localDatabase ?? LocalDatabase.instance,
        _uuid = uuid ?? const Uuid();

  final LocalDatabase _localDatabase;
  final Uuid _uuid;

  Future<void> replaceAuthorizedInvoiceCache({
    required String schoolId,
    required List<CachedFeeInvoice> invoices,
  }) async {
    _requireText(schoolId, 'schoolId');
    final ids = <String>{};
    for (final invoice in invoices) {
      if (invoice.schoolId != schoolId || invoice.currency != 'GHS') {
        throw ArgumentError('Invoice cache contains a different school or currency.');
      }
      if (invoice.id.trim().isEmpty || !ids.add(invoice.id)) {
        throw ArgumentError('Invoice IDs must be non-empty and unique.');
      }
      if (invoice.amountDuePesewas <= 0 ||
          invoice.amountPaidPesewas < 0 ||
          invoice.balancePesewas < 0 ||
          invoice.amountDuePesewas - invoice.amountPaidPesewas != invoice.balancePesewas) {
        throw ArgumentError('Invoice amounts or balance are inconsistent.');
      }
    }
    final db = await _localDatabase.database;
    await db.transaction((txn) async {
      await txn.delete('cached_fee_invoices', where: 'school_id = ?', whereArgs: [schoolId]);
      for (final invoice in invoices) {
        await txn.insert('cached_fee_invoices', invoice.toMap());
      }
    });
  }

  Future<List<CachedFeeInvoice>> invoicesForSchool(String schoolId) async {
    _requireText(schoolId, 'schoolId');
    final db = await _localDatabase.database;
    final rows = await db.query(
      'cached_fee_invoices',
      where: 'school_id = ?',
      whereArgs: [schoolId],
      orderBy: 'due_date ASC, invoice_number ASC',
    );
    return rows.map(CachedFeeInvoice.fromMap).toList(growable: false);
  }

  /// Queues a payment locally while offline. A pending local amount is
  /// reserved against the cached balance to avoid accidental over-entry.
  /// The server rechecks role, invoice status, idempotency and balance on sync.
  Future<FeePaymentDraftResult> savePaymentDraft({
    required String schoolId,
    required String actorUserId,
    required String invoiceId,
    required int amountPaidPesewas,
    required String paymentMethod,
    required DateTime receivedAtDevice,
    String? referenceNote,
  }) async {
    _requireText(schoolId, 'schoolId');
    _requireText(actorUserId, 'actorUserId');
    _requireText(invoiceId, 'invoiceId');
    if (amountPaidPesewas <= 0) {
      throw ArgumentError.value(amountPaidPesewas, 'amountPaidPesewas');
    }
    if (!feePaymentMethods.contains(paymentMethod)) {
      throw ArgumentError.value(paymentMethod, 'paymentMethod');
    }
    final note = referenceNote?.trim();
    if (note != null && note.length > 240) {
      throw ArgumentError.value(referenceNote, 'referenceNote');
    }

    final db = await _localDatabase.database;
    final now = DateTime.now().toUtc().toIso8601String();
    final operationId = _uuid.v4();
    final draftId = _uuid.v4();
    final received = receivedAtDevice.toUtc().toIso8601String();

    return db.transaction((txn) async {
      final rows = await txn.query(
        'cached_fee_invoices',
        where: 'id = ? AND school_id = ? AND status = ?',
        whereArgs: [invoiceId, schoolId, 'issued'],
        limit: 1,
      );
      if (rows.isEmpty) {
        return const FeePaymentDraftResult(
          saved: false,
          message: 'This issued invoice is not available in the offline cache.',
        );
      }
      final invoice = CachedFeeInvoice.fromMap(rows.first);
      final pendingRows = await txn.rawQuery(
        """SELECT COALESCE(SUM(amount_paid_pesewas), 0) AS total
           FROM fee_payment_drafts
           WHERE school_id = ? AND invoice_id = ? AND sync_state = 'pending'""",
        [schoolId, invoiceId],
      );
      final pending = (pendingRows.first['total'] as int?) ?? 0;
      if (amountPaidPesewas > invoice.balancePesewas - pending) {
        return const FeePaymentDraftResult(
          saved: false,
          message: 'The payment is greater than the cached balance remaining.',
        );
      }

      final payload = <String, Object?>{
        'operationId': operationId,
        'invoiceId': invoiceId,
        'amountPaidPesewas': amountPaidPesewas,
        'paymentMethod': paymentMethod,
        'referenceNote': note == null || note.isEmpty ? null : note,
        'receivedAtDevice': received,
      };
      await txn.insert('fee_payment_drafts', {
        'id': draftId,
        'school_id': schoolId,
        'invoice_id': invoiceId,
        'amount_paid_pesewas': amountPaidPesewas,
        'payment_method': paymentMethod,
        'reference_note': note == null || note.isEmpty ? null : note,
        'operation_id': operationId,
        'received_at_device': received,
        'sync_state': 'pending',
        'created_at': now,
        'updated_at': now,
      });
      await txn.insert('sync_outbox', {
        'operation_id': operationId,
        'school_id': schoolId,
        'actor_user_id': actorUserId,
        'entity_type': 'fee_payment',
        'entity_id': draftId,
        'operation_type': 'fee.payment.create',
        'payload_json': jsonEncode(payload),
        'schema_version': 1,
        'created_at_device': received,
        'sync_state': 'pending',
      });
      return FeePaymentDraftResult(saved: true, operationId: operationId);
    });
  }

  /// Returns local payment history. A receipt is shown as confirmed only
  /// when the trusted server has accepted the operation and supplied its number.
  Future<List<FeePaymentHistoryRecord>> paymentHistoryForSchool({
    required String schoolId,
    required String actorUserId,
  }) async {
    _requireText(schoolId, 'schoolId');
    _requireText(actorUserId, 'actorUserId');
    final db = await _localDatabase.database;
    final rows = await db.rawQuery(
      '''SELECT p.id, p.invoice_id, COALESCE(i.invoice_number, p.invoice_id) AS invoice_number,
              p.amount_paid_pesewas, p.payment_method, p.received_at_device,
              p.sync_state, p.receipt_number, p.reference_note
         FROM fee_payment_drafts p
         INNER JOIN sync_outbox o
           ON o.operation_id = p.operation_id
          AND o.school_id = p.school_id
         LEFT JOIN cached_fee_invoices i
           ON i.id = p.invoice_id AND i.school_id = p.school_id
        WHERE p.school_id = ? AND o.actor_user_id = ?
        ORDER BY p.created_at DESC
        LIMIT 200''',
      [schoolId, actorUserId],
    );
    return rows.map((row) => FeePaymentHistoryRecord(
      id: row['id'] as String,
      invoiceId: row['invoice_id'] as String,
      invoiceNumber: row['invoice_number'] as String,
      amountPaidPesewas: row['amount_paid_pesewas'] as int,
      paymentMethod: row['payment_method'] as String,
      receivedAtDevice: row['received_at_device'] as String,
      syncState: row['sync_state'] as String,
      receiptNumber: row['receipt_number'] as String?,
      referenceNote: row['reference_note'] as String?,
    )).toList(growable: false);
  }

  Future<List<Map<String, Object?>>> pendingPayments({
    required String schoolId,
    required String actorUserId,
    int limit = 50,
  }) async {
    _requireText(schoolId, 'schoolId');
    _requireText(actorUserId, 'actorUserId');
    if (limit < 1 || limit > 200) {
      throw ArgumentError.value(limit, 'limit');
    }
    final db = await _localDatabase.database;
    return db.query(
      'sync_outbox',
      where: "school_id = ? AND actor_user_id = ? AND entity_type = 'fee_payment' AND sync_state = 'pending'",
      whereArgs: [schoolId, actorUserId],
      orderBy: 'created_at_device ASC',
      limit: limit,
    );
  }

  static void _requireText(String value, String field) {
    if (value.trim().isEmpty) {
      throw ArgumentError.value(value, field, 'Must not be empty.');
    }
  }
}
