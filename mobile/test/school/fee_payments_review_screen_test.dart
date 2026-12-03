// ignore_for_file: deprecated_member_use

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:lion_of_judah_school_connect/auth/school_api_client.dart';
import 'package:lion_of_judah_school_connect/school/fee_payments_review_screen.dart';

void main() {
  testWidgets('administrator can inspect and fully reverse a recorded payment', (tester) async {
    const schoolId = '10000000-0000-4000-8000-000000000001';
    const paymentId = '20000000-0000-4000-8000-000000000101';
    const invoiceId = '30000000-0000-4000-8000-000000000101';
    var listRequests = 0;
    var reversalRequests = 0;

    Map<String, Object?> payment({required bool reversed}) => {
      'paymentId': paymentId,
      'invoiceId': invoiceId,
      'invoiceNumber': 'INV-001',
      'studentId': '40000000-0000-4000-8000-000000000101',
      'studentName': 'Synthetic Learner',
      'amountPaidPesewas': '12550',
      'paymentMethod': 'cash',
      'receiptNumber': 'RCPT-ORIGINAL-001',
      'referenceNote': null,
      'serverCreatedAt': '2026-12-02T10:00:00.000Z',
      'reversalId': reversed ? '50000000-0000-4000-8000-000000000101' : null,
      'amountReversedPesewas': reversed ? '12550' : null,
      'reversalReason': reversed ? 'Duplicate manual entry' : null,
      'reversedAt': reversed ? '2026-12-02T11:00:00.000Z' : null,
      'isReversed': reversed,
    };

    final api = SchoolApiClient(
      baseUri: Uri.parse('https://api.school.example'),
      accessTokenProvider: () async => 'test-admin-token',
      client: MockClient((request) async {
        expect(request.headers['authorization'], 'Bearer test-admin-token');
        if (request.method == 'GET' && request.url.path.endsWith('/fees/payments')) {
          listRequests++;
          return http.Response(jsonEncode({
            'items': [payment(reversed: listRequests > 1)],
            'nextCursor': null,
          }), 200);
        }
        if (request.method == 'POST' && request.url.path.endsWith('/reversals')) {
          reversalRequests++;
          expect(request.url.path,
              '/v1/schools/$schoolId/fees/payments/$paymentId/reversals');
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          expect(body['operationId'], isA<String>());
          expect(body['reason'], 'Duplicate manual entry');
          return http.Response(jsonEncode({
            'status': 'accepted',
            'reversalId': '50000000-0000-4000-8000-000000000101',
            'paymentId': paymentId,
            'invoiceId': invoiceId,
            'receiptNumber': 'RCPT-ORIGINAL-001',
            'amountReversedPesewas': 12550,
            'reason': 'Duplicate manual entry',
          }), 200);
        }
        return http.Response(jsonEncode({'code': 'unexpected_request'}), 500);
      }),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: FeePaymentsReviewScreen(
          schoolId: schoolId,
          api: api,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('INV-001 • GH₵ 125.50'), findsOneWidget);
    expect(find.text('Original receipt: RCPT-ORIGINAL-001'), findsOneWidget);
    expect(find.text('Reverse recorded payment'), findsOneWidget);

    await tester.tap(find.text('Reverse recorded payment'));
    await tester.pumpAndSettle();
    expect(find.text('Reverse recorded payment?'), findsOneWidget);
    expect(find.textContaining('does not refund cash'), findsOneWidget);

    final reasonField = find.byType(TextField);
    await tester.enterText(reasonField, 'Duplicate manual entry');
    await tester.tap(find.text('Confirm reversal'));
    await tester.pumpAndSettle();

    expect(reversalRequests, 1);
    expect(listRequests, 2);
    expect(find.text('Reversed in school ledger'), findsOneWidget);
    expect(find.text('Reason: Duplicate manual entry'), findsOneWidget);
    expect(find.text('Original receipt: RCPT-ORIGINAL-001'), findsOneWidget);
    expect(find.text('Reverse recorded payment'), findsNothing);
    expect(tester.takeException(), isNull);
    api.close();
  });

  testWidgets('reversal reason is mandatory before a request is sent', (tester) async {
    const schoolId = '10000000-0000-4000-8000-000000000001';
    var reversalRequests = 0;
    final api = SchoolApiClient(
      baseUri: Uri.parse('https://api.school.example'),
      accessTokenProvider: () async => 'test-admin-token',
      client: MockClient((request) async {
        if (request.method == 'GET') {
          return http.Response(jsonEncode({
            'items': [{
              'paymentId': '20000000-0000-4000-8000-000000000101',
              'invoiceId': '30000000-0000-4000-8000-000000000101',
              'invoiceNumber': 'INV-001',
              'studentId': '40000000-0000-4000-8000-000000000101',
              'studentName': 'Synthetic Learner',
              'amountPaidPesewas': '12550',
              'paymentMethod': 'cash',
              'receiptNumber': 'RCPT-001',
              'referenceNote': null,
              'serverCreatedAt': '2026-12-02T10:00:00.000Z',
              'reversalId': null,
              'amountReversedPesewas': null,
              'reversalReason': null,
              'reversedAt': null,
              'isReversed': false,
            }],
            'nextCursor': null,
          }), 200);
        }
        reversalRequests++;
        return http.Response('{}', 500);
      }),
    );
    await tester.pumpWidget(MaterialApp(
      home: FeePaymentsReviewScreen(schoolId: schoolId, api: api),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reverse recorded payment'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm reversal'));
    await tester.pumpAndSettle();
    expect(find.text('Enter a reason from 3 to 500 characters.'), findsOneWidget);
    expect(reversalRequests, 0);
    api.close();
  });
}
