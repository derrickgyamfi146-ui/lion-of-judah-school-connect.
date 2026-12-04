import 'package:flutter_test/flutter_test.dart';
import 'package:lion_of_judah_school_connect/auth/account_models.dart';
import 'package:lion_of_judah_school_connect/data/pending_work_sync_policy.dart';

void main() {
  group('PendingWorkSyncPolicy', () {
    test('only teachers and school administrators retry attendance', () {
      expect(
        PendingWorkSyncPolicy.canSyncAttendance(SchoolRole.schoolAdmin),
        isTrue,
      );
      expect(
        PendingWorkSyncPolicy.canSyncAttendance(SchoolRole.teacher),
        isTrue,
      );

      for (final role in [
        SchoolRole.platformOwner,
        SchoolRole.parentGuardian,
        SchoolRole.student,
        SchoolRole.staff,
      ]) {
        expect(
          PendingWorkSyncPolicy.canSyncAttendance(role),
          isFalse,
          reason: '$role must not trigger automatic attendance sync',
        );
      }
    });

    test('only school administrators retry fee payments', () {
      expect(
        PendingWorkSyncPolicy.canSyncFeePayments(SchoolRole.schoolAdmin),
        isTrue,
      );

      for (final role in [
        SchoolRole.platformOwner,
        SchoolRole.teacher,
        SchoolRole.parentGuardian,
        SchoolRole.student,
        SchoolRole.staff,
      ]) {
        expect(
          PendingWorkSyncPolicy.canSyncFeePayments(role),
          isFalse,
          reason: '$role must not trigger automatic fee-payment sync',
        );
      }
    });
  });
}
