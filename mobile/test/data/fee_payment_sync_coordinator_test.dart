import 'package:flutter_test/flutter_test.dart';
import 'package:lion_of_judah_school_connect/data/fee_payment_sync_coordinator.dart';

void main() {
  group('feePaymentOperationFromOutboxRow', () {
    test('converts queued payment without sending local actor identity', () {
      final operation = feePaymentOperationFromOutboxRow({
        'operation_id': '10000000-0000-4000-8000-000000000101',
        'actor_user_id': 'local-admin-id',
        'created_at_device': '2026-12-02T09:00:00.000Z',
        'payload_json': '''
          {
            "operationId": "10000000-0000-4000-8000-000000000101",
            "invoiceId": "10000000-0000-4000-8000-000000000091",
            "amountPaidPesewas": 25000,
            "paymentMethod": "mobile_money_manual",
            "referenceNote": "MoMo reference 123",
            "receivedAtDevice": "2026-12-02T09:00:00.000Z"
          }
        ''',
      });
      expect(operation['operationId'], '10000000-0000-4000-8000-000000000101');
      expect(operation['invoiceId'], '10000000-0000-4000-8000-000000000091');
      expect(operation['amountPaidPesewas'], 25000);
      expect(operation['paymentMethod'], 'mobile_money_manual');
      expect(operation['referenceNote'], 'MoMo reference 123');
      expect(operation.containsKey('actorUserId'), isFalse);
      expect(operation.containsKey('actor_user_id'), isFalse);
    });

    test('does not send an outbox item whose operation ID differs from its payload', () {
      expect(
        () => feePaymentOperationFromOutboxRow({
          'operation_id': '10000000-0000-4000-8000-000000000101',
          'payload_json': '''
            {
              "operationId": "10000000-0000-4000-8000-000000000102",
              "invoiceId": "10000000-0000-4000-8000-000000000091",
              "amountPaidPesewas": 25000,
              "paymentMethod": "cash",
              "receivedAtDevice": "2026-12-02T09:00:00.000Z"
            }
          ''',
        }),
        throwsA(isA<FeePaymentSyncException>()),
      );
    });

    test('keeps malformed queued payments instead of discarding them', () {
      expect(
        () => feePaymentOperationFromOutboxRow({
          'operation_id': '10000000-0000-4000-8000-000000000101',
          'payload_json': '{"amountPaidPesewas":25000}',
        }),
        throwsA(isA<FeePaymentSyncException>()),
      );
    });
  });
}
