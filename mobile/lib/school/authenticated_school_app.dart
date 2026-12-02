// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../data/attendance_repository.dart';
import '../auth/auth_session_controller.dart';
import '../auth/school_api_client.dart';
import '../auth/sign_in_screen.dart';
import '../data/authenticated_roster_refresher.dart';
import '../data/authenticated_fee_invoice_refresher.dart';
import '../data/fee_payment_sync_coordinator.dart';
import '../data/school_cache_repository.dart';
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
    this.rosterRefresher,
    this.feeInvoiceRefresher,
    this.feePaymentSyncCoordinator,
    this.guardianApi,
  });

  final AuthSessionController session;
  final SchoolCacheRepository cache;
  final AttendanceRepository? attendanceRepository;
  final AuthenticatedRosterRefresher? rosterRefresher;
  final AuthenticatedFeeInvoiceRefresher? feeInvoiceRefresher;
  final FeePaymentSyncCoordinator? feePaymentSyncCoordinator;
  final SchoolApiClient? guardianApi;

  @override
  State<AuthenticatedSchoolApp> createState() => _AuthenticatedSchoolAppState();
}

class _AuthenticatedSchoolAppState extends State<AuthenticatedSchoolApp> {
  bool _showWorkspace = false;
  bool _restoringSession = true;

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
              rosterRefresher: widget.rosterRefresher,
              feeInvoiceRefresher: widget.feeInvoiceRefresher,
              feePaymentSyncCoordinator: widget.feePaymentSyncCoordinator,
              guardianApi: widget.guardianApi,
              onSignOut: _signOut,
            )
          : SignInScreen(
              session: widget.session,
              onSignedIn: _onSignedIn,
            ),
    );
  }
}