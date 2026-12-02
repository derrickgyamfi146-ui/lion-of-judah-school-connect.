import '../auth/auth_session_controller.dart';
import '../auth/school_api_client.dart';
import 'roster_sync_coordinator.dart';
import 'school_cache_repository.dart';

/// Connects the currently authenticated school membership to the roster
/// downloader and the local SQLite cache.
///
/// The API must use a real identity-provider token provider. This class does
/// not create credentials or grant permissions; every request is authorized
/// again by the trusted server.
class AuthenticatedRosterRefresher {
  AuthenticatedRosterRefresher({
    required AuthSessionController session,
    required SchoolApiClient api,
    required SchoolCacheRepository cache,
  })  : _session = session,
        _coordinator = SchoolRosterSyncCoordinator(
          fetchClasses: api.fetchSchoolClasses,
          fetchStudentPage: ({
            required String schoolId,
            String? cursor,
            int limit = 100,
          }) =>
              api.fetchStudentsPage(
            schoolId: schoolId,
            cursor: cursor,
            limit: limit,
          ),
          replaceSnapshot: cache.replaceAuthorizedSnapshot,
        );

  final AuthSessionController _session;
  final SchoolRosterSyncCoordinator _coordinator;

  Future<SchoolRosterSyncResult> refreshCurrentSchool() {
    if (!_session.isAuthenticated) {
      throw StateError('Sign in before refreshing school records.');
    }
    final account = _session.account;
    final membership = _session.activeMembership;
    if (account == null ||
        membership == null ||
        !membership.isActive ||
        !account.user.accountActive) {
      throw StateError('Select an active school membership before refreshing.');
    }
    return _coordinator.syncSchool(membership.schoolId);
  }
}
