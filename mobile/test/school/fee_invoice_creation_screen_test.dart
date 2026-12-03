import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:lion_of_judah_school_connect/auth/school_api_client.dart';
import 'package:lion_of_judah_school_connect/school/fee_invoice_creation_screen.dart';

void main() {
  testWidgets('issues an invoice for a loaded active student and term', (tester) async {
    const schoolId = '10000000-0000-4000-8000-000000000001';
    const studentId = '20000000-0000-4000-8000-000000000051';
    const yearId = '30000000-0000-4000-8000-000000000021';
    const termId = '30000000-0000-4000-8000-000000000031';
    var invoiceIssued = false;

    final api = SchoolApiClient(
      baseUri: Uri.parse('https://api.school.example'),
      accessTokenProvider: () async => 'test-admin-token',
      client: MockClient((request) async {
        expect(request.headers['authorization'], 'Bearer test-admin-token');
        if (request.method == 'GET' && request.url.path.endsWith('/academic-years')) {
          return http.Response(jsonEncode({
            'items': [
              {'id': yearId, 'name': '2026/2027', 'archivedAt': null},
            ],
          }), 200);
        }
        if (request.method == 'GET' && request.url.path.endsWith('/students')) {
          expect(request.url.queryParameters['limit'], '100');
          return http.Response(jsonEncode({
            'items': [
              {
                'id': studentId,
                'schoolId': schoolId,
                'admissionNumber': 'LOJ-TEST-001',
                'displayName': 'Synthetic Learner',
                'classId': null,
                'studentStatus': 'active',
              },
            ],
            'nextCursor': null,
          }), 200);
        }
        if (request.method == 'GET' && request.url.path.endsWith('/terms')) {
          expect(request.url.queryParameters['academicYearId'], yearId);
          return http.Response(jsonEncode({
            'items': [
              {'id': termId, 'name': 'Term 1', 'archivedAt': null},
            ],
          }), 200);
        }
        if (request.method == 'POST' && request.url.path.endsWith('/fees/invoices')) {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          expect(body['studentId'], studentId);
          expect(body['academicYearId'], yearId);
          expect(body['termId'], termId);
          expect(body['description'], 'Term 1 tuition');
          expect(body['amountDuePesewas'], 150050);
          expect(body['dueDate'], isNull);
          invoiceIssued = true;
          return http.Response(jsonEncode({
            'invoiceId': '40000000-0000-4000-8000-000000000001',
            'invoiceNumber': 'INV-TEST-001',
            'status': 'issued',
          }), 201);
        }
        return http.Response(jsonEncode({
          'code': 'unexpected_test_request',
        }), 500);
      }),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: FeeInvoiceCreationScreen(
          schoolId: schoolId,
          api: api,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('Synthetic Learner'), findsOneWidget);
    expect(find.text('2026/2027'), findsOneWidget);
    expect(find.text('Term 1'), findsOneWidget);

    final descriptionField = find.byWidgetPredicate(
      (widget) => widget is TextFormField &&
          widget.decoration?.labelText == 'Invoice description',
    );
    final amountField = find.byWidgetPredicate(
      (widget) => widget is TextFormField &&
          widget.decoration?.labelText == 'Amount due (GH₵)',
    );
    await tester.enterText(descriptionField, '  Term 1 tuition  ');
    await tester.enterText(amountField, '1500.50');
    await tester.tap(find.text('Issue invoice'));
    await tester.pumpAndSettle();

    expect(invoiceIssued, isTrue);
    expect(tester.takeException(), isNull);
    api.close();
  });
}
