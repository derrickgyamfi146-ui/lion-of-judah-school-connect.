import 'account_models.dart';

/// UI-level capability hints only.
///
/// IMPORTANT: These checks are for navigation and screen presentation.
/// Every read/write must also be authorized by the server using the current
/// authenticated identity, school membership, record scope and assignments.
enum AppCapability {
  viewSchoolDashboard,
  manageSchoolSettings,
  manageSchoolAccounts,
  viewStudentDirectory,
  editStudentRecords,
  takeAttendance,
  correctAttendance,
  enterMarks,
  publishResults,
  viewLinkedChildren,
  viewOwnResults,
  viewOwnAttendance,
  viewFeeRecords,
  recordFeePayment,
  viewHomework,
  manageHomework,
  verifyGuardianLinks,
}

class CapabilityHints {
  const CapabilityHints._();

  static Set<AppCapability> forRole(SchoolRole role) {
    switch (role) {
      case SchoolRole.platformOwner:
        // Platform operators do not receive routine access to student data.
        return const {
          AppCapability.viewSchoolDashboard,
        };
      case SchoolRole.schoolAdmin:
        return const {
          AppCapability.viewSchoolDashboard,
          AppCapability.manageSchoolSettings,
          AppCapability.manageSchoolAccounts,
          AppCapability.viewStudentDirectory,
          AppCapability.editStudentRecords,
          AppCapability.takeAttendance,
          AppCapability.correctAttendance,
          AppCapability.enterMarks,
          AppCapability.publishResults,
          AppCapability.viewFeeRecords,
          AppCapability.recordFeePayment,
          AppCapability.viewHomework,
          AppCapability.manageHomework,
          AppCapability.verifyGuardianLinks,
        };
      case SchoolRole.teacher:
        return const {
          AppCapability.viewSchoolDashboard,
          AppCapability.viewStudentDirectory,
          AppCapability.takeAttendance,
          AppCapability.enterMarks,
          AppCapability.viewHomework,
          AppCapability.manageHomework,
        };
      case SchoolRole.parentGuardian:
        return const {
          AppCapability.viewSchoolDashboard,
          AppCapability.viewLinkedChildren,
          AppCapability.viewOwnResults,
          AppCapability.viewOwnAttendance,
          AppCapability.viewFeeRecords,
          AppCapability.viewHomework,
        };
      case SchoolRole.student:
        return const {
          AppCapability.viewSchoolDashboard,
          AppCapability.viewOwnResults,
          AppCapability.viewOwnAttendance,
          AppCapability.viewHomework,
        };
      case SchoolRole.staff:
        // General staff receive no student-record capability by default.
        return const {AppCapability.viewSchoolDashboard};
    }
  }

  static bool allows(SchoolRole role, AppCapability capability) =>
      forRole(role).contains(capability);
}
