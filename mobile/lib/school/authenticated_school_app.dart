// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../data/attendance_repository.dart';
import '../data/attendance_sync_coordinator.dart';
import '../auth/auth_session_controller.dart';
import '../auth/school_api_client.dart';
import '../auth/sign_in_screen.dart';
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

  @override
  State<AuthenticatedSchoolApp> createState() => _AuthenticatedSchoolAppState();
}

class _AuthenticatedSchoolAppState extends State<AuthenticatedSchoolApp> {
  bool _showWorkspace = false;
  bool _restoringSession = true;
  final LocalDataLifecycleRepository _localDataLifecycle =
      LocalDataLifecycleRepository();

  @override
  void initState() {
    super.initState();
    _restoreSavedSession();
  }

  Future<void> _restoreSavedSession() async {
    try {
      await widget.session.restoreSession();
      if (mounted) setState(() => _showWorkspace = true);
    } catch (_) {
      // No saved/valid session: stay signed out and let the user sign in.
    } finally {
      if (mounted) setState(() => _restoringSession = false);
    }
  }

  void _onSignedIn() {
    if (mounted) setState(() => _showWorkspace = true);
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
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not check pending work. Please try again.'),
        ),
      );
      return;
    }

    if (!mounted) return;
    if (outstandingWork > 0) {
      final shouldContinue = await showDialog<bool>(
        context: context,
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
        ScaffoldMessenger.of(context).showSnackBar(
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
          : SignInScreen(
              session: widget.session,
              onSignedIn: _onSignedIn,
            ),
    );
  }
}