import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../data/connectivity_aware_sync_coordinator.dart';
import '../data/pending_work_sync_policy.dart';
import '../data/attendance_repository.dart';
import '../data/attendance_sync_coordinator.dart';
import '../auth/auth_session_controller.dart';
import '../auth/school_api_client.dart';
import 'school_role_welcome_screen.dart';
import '../data/authenticated_roster_refresher.dart';
import '../data/authenticated_fee_invoice_refresher.dart';
import '../data/fee_payment_sync_coordinator.dart';
import '../data/encrypted_student_registration_draft_repository.dart';
import '../data/school_cache_repository.dart';
import '../data/local_data_lifecycle_repository.dart';
import 'school_workspace_screen.dart';

/// Navigation shell for an app instance whose trusted auth dependencies have
/// already been configured by the host application.
///
/// No default/demo credentials or fake authentication provider are created
/// here. A real deployment must inject the school's approved provider.
class AuthenticatedSchoolApp extends StatefulWidget {
  const AuthenticatedSchoolApp({
    super.key,
    required this.session,
    required this.cache,
    this.attendanceRepository,
    this.attendanceSyncCoordinator,
    this.rosterRefresher,
    this.feeInvoiceRefresher,
    this.feePaymentSyncCoordinator,
    this.guardianApi,
    this.studentRegistrationDraftRepository,
    this.localDataLifecycleRepository,
  });

  final AuthSessionController session;
  final SchoolCacheRepository cache;
  final AttendanceRepository? attendanceRepository;
  final AttendanceSyncCoordinator? attendanceSyncCoordinator;
  final AuthenticatedRosterRefresher? rosterRefresher;
  final AuthenticatedFeeInvoiceRefresher? feeInvoiceRefresher;
  final FeePaymentSyncCoordinator? feePaymentSyncCoordinator;
  final SchoolApiClient? guardianApi;
  final EncryptedStudentRegistrationDraftRepository? studentRegistrationDraftRepository;

  /// Injectable so shared-device sign-out safety can be tested without a real
  /// platform database or destructive cleanup of a developer's local data.
  final LocalDataLifecycleRepository? localDataLifecycleRepository;

  @override
  State<AuthenticatedSchoolApp> createState() => _AuthenticatedSchoolAppState();
}

class _AuthenticatedSchoolAppState extends State<AuthenticatedSchoolApp>
    with WidgetsBindingObserver {
  bool _showWorkspace = false;
  bool _restoringSession = true;
  late final LocalDataLifecycleRepository _localDataLifecycle =
      widget.localDataLifecycleRepository ?? LocalDataLifecycleRepository();
  ConnectivityAwareSyncCoordinator? _autoSync;
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();
  final GlobalKey<ScaffoldMessengerState> _scaffoldMessengerKey =
      GlobalKey<ScaffoldMessengerState>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    // Listen only when the host has supplied a real sync coordinator.
    // Student-admission drafts are deliberately excluded: an administrator
    // must tap "Submit this saved admission" to create an official record.
    if (widget.attendanceSyncCoordinator != null ||
        widget.feePaymentSyncCoordinator != null) {
      final connectivity = Connectivity();
      _autoSync = ConnectivityAwareSyncCoordinator(
        connectivityChanges: connectivity.onConnectivityChanged,
        checkConnectivity: connectivity.checkConnectivity,
        syncPending: _syncPendingWork,
      );
    }
    _restoreSavedSession();
  }

  Future<void> _restoreSavedSession() async {
    var restored = false;
    try {
      await widget.session.restoreSession();
      if (mounted) {
        setState(() => _showWorkspace = true);
        restored = widget.session.isAuthenticated;
      }
    } catch (_) {
      // No saved/valid session: stay signed out and let the user sign in.
    } finally {
      if (mounted) setState(() => _restoringSession = false);
    }
    // Begin listening only after a verified school session exists. The
    // initial check runs once here, using that session's active membership.
    if (restored) _autoSync?.start();
  }

  void _onSignedIn() {
    if (mounted) setState(() => _showWorkspace = true);
    _autoSync?.start();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _showWorkspace) {
      unawaited(_autoSync?.retryNow() ?? Future<void>.value());
    }
  }

  Future<void> _syncPendingWork() async {
    if (!mounted || _restoringSession || !_showWorkspace) return;
    final account = widget.session.account;
    final membership = widget.session.activeMembership;
    if (!widget.session.isAuthenticated ||
        account == null ||
        membership == null ||
        !membership.isActive ||
        !account.user.accountActive) {
      return;
    }

    final actorUserId = account.user.id.trim();
    final schoolId = membership.schoolId.trim();
    if (actorUserId.isEmpty || schoolId.isEmpty) return;

    // Attendance is queued only after a staff member saves the register.
    // The server rechecks the current identity, class assignment and date.
    if (PendingWorkSyncPolicy.canSyncAttendance(membership.role)) {
      final attendance = widget.attendanceSyncCoordinator;
      if (attendance != null) {
        try {
          await attendance.syncPending(
            schoolId: schoolId,
            actorUserId: actorUserId,
          );
        } catch (_) {
          // The coordinator keeps unsuccessful entries pending on the phone.
        }
      }
    }

    // Fee payments are auto-retried only for school administrators. They
    // remain labelled unconfirmed until the API returns its receipt.
    if (PendingWorkSyncPolicy.canSyncFeePayments(membership.role)) {
      final payments = widget.feePaymentSyncCoordinator;
      if (payments != null) {
        try {
          final summary = await payments.syncPending(
            schoolId: schoolId,
            actorUserId: actorUserId,
          );
          if (summary.synced > 0) {
            try {
              await widget.feeInvoiceRefresher?.refreshCurrentSchool();
            } catch (_) {
              // A later refresh will reconcile the invoice cache.
            }
          }
        } catch (_) {
          // Unconfirmed payments remain queued; never fabricate receipts.
        }
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_autoSync?.close() ?? Future<void>.value());
    super.dispose();
  }

  Future<void> _signOut() async {
    final userId = widget.session.account?.user.id;
    if (userId == null || userId.trim().isEmpty) return;

    var outstandingWork = 0;
    try {
      outstandingWork =
          await _localDataLifecycle.outstandingWorkCount(userId: userId);
    } catch (_) {
      // If local work cannot be inspected, do not risk silently signing out
      // while the user may have unsynchronized records.
      if (!mounted) return;
      _scaffoldMessengerKey.currentState?.showSnackBar(
        const SnackBar(
          content: Text('Could not check pending work. Please try again.'),
        ),
      );
      return;
    }

    if (!mounted) return;
    if (outstandingWork > 0) {
      // This State is above the MaterialApp returned by build(), so its
      // context has no MaterialLocalizations. Use the app's Navigator context.
      final dialogContext = _navigatorKey.currentContext;
      if (dialogContext == null) return;
      final shouldContinue = await showDialog<bool>(
        context: dialogContext,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Unsent work is still on this device'),
          content: Text(
            '$outstandingWork item(s) are pending, failed, or need review. '
            'Signing out will clear downloaded school data, but your unsent '
            'work will be kept on this device and linked to this account. '
            'Sign back in with this account to continue syncing or resolving it.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Stay signed in'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Sign out and keep work'),
            ),
          ],
        ),
      );
      if (shouldContinue != true) return;
    }

    try {
      await _localDataLifecycle.clearCachedData();
    } catch (_) {
      // Fail closed: do not end the session while another account's private
      // school snapshots may still be present on this shared device.
      if (mounted) {
        _scaffoldMessengerKey.currentState?.showSnackBar(
          const SnackBar(
            content: Text(
              'Downloaded school data could not be cleared. You are still '
              'signed in. Please try again before handing this device to someone else.',
            ),
          ),
        );
      }
      return;
    }

    try {
      await widget.session.signOut();
    } catch (_) {
      // The session controller clears local state even if remote revocation
      // fails. Never leave the protected workspace visible on this device.
    } finally {
      if (mounted) setState(() => _showWorkspace = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    const navy = Color(0xFF142B4A);
    const gold = Color(0xFFD5A83A);
    return MaterialApp(
      navigatorKey: _navigatorKey,
      scaffoldMessengerKey: _scaffoldMessengerKey,
      title: 'Lion of Judah School Connect',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: navy,
          primary: navy,
          secondary: gold,
        ),
        scaffoldBackgroundColor: const Color(0xFFF7F8FA),
        appBarTheme: const AppBarTheme(
          backgroundColor: navy,
          foregroundColor: Colors.white,
        ),
      ),
      home: _restoringSession
          ? const Scaffold(
              body: Center(child: CircularProgressIndicator()),
            )
          : _showWorkspace && widget.session.isAuthenticated
          ? SchoolWorkspaceScreen(
              session: widget.session,
              cache: widget.cache,
              attendanceRepository: widget.attendanceRepository,
              attendanceSyncCoordinator: widget.attendanceSyncCoordinator,
              rosterRefresher: widget.rosterRefresher,
              feeInvoiceRefresher: widget.feeInvoiceRefresher,
              feePaymentSyncCoordinator: widget.feePaymentSyncCoordinator,
              guardianApi: widget.guardianApi,
              studentRegistrationDraftRepository: widget.studentRegistrationDraftRepository,
              onSignOut: _signOut,
            )
          : SchoolRoleWelcomeScreen(
              session: widget.session,
              onSignedIn: _onSignedIn,
            ),
    );
  }
}