import 'package:flutter_test/flutter_test.dart';
import 'package:lion_of_judah_school_connect/data/fee_repository.dart';

void main() {
  FeePaymentHistoryRecord record({
    String syncState = 'pending',
    String? receiptNumber,
  }) => FeePaymentHistoryRecord(
    id: 'draft-1',
    invoiceId: 'invoice-1',
    invoiceNumber: 'LOJ-INV-001',
    amountPaidPesewas: 12500,
    paymentMethod: 'mobile_money_manual',
    receivedAtDevice: '2026-12-02T09:00:00.000Z',
    syncState: syncState,
    receiptNumber: receiptNumber,
  );

  test('pending local payment is not a confirmed receipt', () {
    expect(record().isConfirmed, isFalse);
  });

  test('synced payment without receipt number is not a confirmed receipt', () {
    expect(record(syncState: 'synced').isConfirmed, isFalse);
  });

  test('server-synced payment with receipt number is confirmed', () {
    expect(
      record(syncState: 'synced', receiptNumber: 'RCPT-123').isConfirmed,
      isTrue,
    );
  });

  test('failed and conflicted payments are not confirmed receipts', () {
    expect(record(syncState: 'failed', receiptNumber: 'RCPT-123').isConfirmed, isFalse);
    expect(record(syncState: 'conflict', receiptNumber: 'RCPT-123').isConfirmed, isFalse);
  });
}
