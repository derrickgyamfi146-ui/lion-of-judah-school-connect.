import 'package:flutter_test/flutter_test.dart';
import 'package:lion_of_judah_school_connect/auth/account_models.dart';
import 'package:lion_of_judah_school_connect/auth/capability_hints.dart';

void main() {
  group('School membership context', () {
    const user = SignedInUser(
      id: 'user-1',
      displayName: 'Test User',
      accountActive: true,
    );

    test('requires an active selected membership', () {
      const membership = SchoolMembership(
        id: 'membership-1',
        schoolId: 'school-1',
        schoolName: 'Test School',
        role: SchoolRole.teacher,
        status: MembershipStatus.active,
      );
      const context = AccountContext(
        user: user,
        memberships: [membership],
        activeMembershipId: 'membership-1',
      );

      expect(context.canEnterSchoolApp, isTrue);
    });

    test('does not allow entry with a suspended membership', () {
      const membership = SchoolMembership(
        id: 'membership-1',
        schoolId: 'school-1',
        schoolName: 'Test School',
        role: SchoolRole.teacher,
        status: MembershipStatus.suspended,
      );
      const context = AccountContext(
        user: user,
        memberships: [membership],
        activeMembershipId: 'membership-1',
      );

      expect(context.canEnterSchoolApp, isFalse);
      expect(context.activeMembership, isNull);
    });

    test('does not allow entry for a disabled account', () {
      const membership = SchoolMembership(
        id: 'membership-1',
        schoolId: 'school-1',
        schoolName: 'Test School',
        role: SchoolRole.schoolAdmin,
        status: MembershipStatus.active,
      );
      const context = AccountContext(
        user: SignedInUser(
          id: 'user-1',
          displayName: 'Disabled User',
          accountActive: false,
        ),
        memberships: [membership],
        activeMembershipId: 'membership-1',
      );

      expect(context.canEnterSchoolApp, isFalse);
    });
  });

  group('Capability hints', () {
    test('guardian cannot manage accounts or publish results', () {
      expect(
        CapabilityHints.allows(
          SchoolRole.parentGuardian,
          AppCapability.manageSchoolAccounts,
        ),
        isFalse,
      );
      expect(
        CapabilityHints.allows(
          SchoolRole.parentGuardian,
          AppCapability.publishResults,
        ),
        isFalse,
      );
    });

    test('teacher has attendance and mark-entry hints, not fee access', () {
      expect(
        CapabilityHints.allows(
          SchoolRole.teacher,
          AppCapability.takeAttendance,
        ),
        isTrue,
      );
      expect(
        CapabilityHints.allows(
          SchoolRole.teacher,
          AppCapability.enterMarks,
        ),
        isTrue,
      );
      expect(
        CapabilityHints.allows(
          SchoolRole.teacher,
          AppCapability.viewFeeRecords,
        ),
        isFalse,
      );
    });

    test('platform owner has no routine student-directory access', () {
      expect(
        CapabilityHints.allows(
          SchoolRole.platformOwner,
          AppCapability.viewStudentDirectory,
        ),
        isFalse,
      );
    });
  });
}
