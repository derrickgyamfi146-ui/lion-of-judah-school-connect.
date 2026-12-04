import '../auth/account_models.dart';

/// Defines which verified school roles may trigger automatic foreground
/// retries of already-saved offline operations.
///
/// Server authorization remains authoritative for every API request. This
/// policy is an additional client-side guard, not a permission grant.
class PendingWorkSyncPolicy {
  const PendingWorkSyncPolicy._();

  static bool canSyncAttendance(SchoolRole role) =>
      role == SchoolRole.schoolAdmin || role == SchoolRole.teacher;

  static bool canSyncFeePayments(SchoolRole role) =>
      role == SchoolRole.schoolAdmin;
}
