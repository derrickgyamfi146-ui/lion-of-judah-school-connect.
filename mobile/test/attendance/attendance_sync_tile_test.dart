import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lion_of_judah_school_connect/attendance/attendance_sync_tile.dart';
import 'package:lion_of_judah_school_connect/data/attendance_sync_coordinator.dart';

void main() {
  testWidgets('attendance sync waits for a tap and reports the result', (tester) async {
    var calls = 0;

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: AttendanceSyncTile(
          onSync: () async {
            calls++;
            return const AttendanceSyncSummary(
              submitted: 3,
              synced: 2,
              rejected: 1,
              conflicted: 0,
            );
          },
        ),
      ),
    ));

    expect(calls, 0);
    expect(find.text('Sync saved attendance'), findsOneWidget);
    await tester.tap(find.text('Sync saved attendance'));
    await tester.pumpAndSettle();

    expect(calls, 1);
    expect(find.textContaining('2 synced, 1 rejected, 0 conflicts'), findsOneWidget);
  });

  testWidgets('attendance sync displays a safe failure without hiding saved work', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: AttendanceSyncTile(
          onSync: () async {
            throw const AttendanceSyncException(
              'authentication_required',
              'Sign in again before synchronizing attendance.',
            );
          },
        ),
      ),
    ));

    await tester.tap(find.text('Sync saved attendance'));
    await tester.pumpAndSettle();

    expect(
      find.textContaining('Sign in again before synchronizing attendance.'),
      findsOneWidget,
    );
    expect(find.textContaining('remains on this phone'), findsOneWidget);
  });

  testWidgets('attendance sync control is disabled while upload is running', (tester) async {
    var calls = 0;
    final syncCompleter = Completer<AttendanceSyncSummary>();

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: AttendanceSyncTile(
          onSync: () {
            calls++;
            return syncCompleter.future;
          },
        ),
      ),
    ));

    await tester.tap(find.text('Sync saved attendance'));
    await tester.pump();
    expect(calls, 1);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    await tester.tap(find.text('Sync saved attendance'));
    await tester.pump();
    expect(calls, 1);

    syncCompleter.complete(const AttendanceSyncSummary(
      submitted: 1,
      synced: 1,
      rejected: 0,
      conflicted: 0,
    ));
    await tester.pumpAndSettle();
    expect(find.textContaining('1 synced'), findsOneWidget);
  });
}
