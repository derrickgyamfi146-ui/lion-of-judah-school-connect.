// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../auth/auth_session_controller.dart';
import '../auth/account_models.dart';
import '../auth/school_api_client.dart';
import '../fees/guardian_fee_screen.dart';
import 'school_communications_screen.dart';
import 'teacher_results_entry_screen.dart';
import 'teacher_results_review_screen.dart';
import 'academic_setup_screen.dart';
import 'teacher_assignment_screen.dart';
import 'guardian_link_management_screen.dart';
import 'school_member_management_screen.dart';
import 'staff_directory_screen.dart';
import 'student_admissions_screen.dart';
import 'student_home_screen.dart';
import 'timetable_calendar_screen.dart';
import '../attendance/attendance_register_screen.dart';
import '../attendance/attendance_review_screen.dart';
import '../attendance/attendance_sync_tile.dart';
import '../fees/fee_management_screen.dart';
import '../data/fee_repository.dart';
import '../data/attendance_repository.dart';
import '../data/attendance_sync_coordinator.dart';
import '../data/school_cache_repository.dart';
import '../data/authenticated_roster_refresher.dart';
import '../data/authenticated_fee_invoice_refresher.dart';
import '../data/fee_payment_sync_coordinator.dart';
import '../data/encrypted_student_registration_draft_repository.dart';

/// Authenticated, cache-backed school workspace.
///
/// Classes and students must have been loaded from the trusted API into this
/// user's school-scoped cache. The widget never creates roster records.
class SchoolWorkspaceScreen extends StatefulWidget {
  const SchoolWorkspaceScreen({
    super.key,
    required this.session,
    required this.cache,
    this.attendanceRepository,
    this.attendanceSyncCoordinator,
    this.onSignOut,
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
  final Future<void> Function()? onSignOut;
  final AuthenticatedRosterRefresher? rosterRefresher;
  final AuthenticatedFeeInvoiceRefresher? feeInvoiceRefresher;
  final FeePaymentSyncCoordinator? feePaymentSyncCoordinator;
  final SchoolApiClient? guardianApi;
  final EncryptedStudentRegistrationDraftRepository? studentRegistrationDraftRepository;

  @override
  State<SchoolWorkspaceScreen> createState() => _SchoolWorkspaceScreenState();
}

class _SchoolWorkspaceScreenState extends State<SchoolWorkspaceScreen> {
  late Future<List<SchoolClassRecord>> _classesFuture;
  late Future<int> _cachedStudentCountFuture;
  bool _refreshingRoster = false;

  @override
  void initState() {
    super.initState();
    _loadClasses();
  }

  void _loadClasses() {
    final membership = widget.session.activeMembership;
    if (!widget.session.isAuthenticated || membership == null) {
      _classesFuture = Future.error(
        StateError('Sign in and select an active school before continuing.'),
      );
      return;
    }
    if (![SchoolRole.schoolAdmin, SchoolRole.teacher].contains(membership.role)) {
      _classesFuture = Future.value(const <SchoolClassRecord>[]);
      _cachedStudentCountFuture = Future.value(0);
      return;
    }
    _classesFuture = widget.cache.classesForSchool(
      schoolId: membership.schoolId,
    );
    _cachedStudentCountFuture = _classesFuture.then((classes) async {
      if (classes.isEmpty) return 0;
      final students = await widget.cache.studentsForSchool(
        schoolId: membership.schoolId,
      );
      return students.length;
    }).catchError((_) => 0);
  }

  Future<void> _refreshRoster() async {
    final refresher = widget.rosterRefresher;
    if (refresher == null) {
      setState(_loadClasses);
      return;
    }
    setState(() => _refreshingRoster = true);
    try {
      await refresher.refreshCurrentSchool();
      if (!mounted) return;
      setState(_loadClasses);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('School roster refreshed.')),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not refresh the school roster. Check your connection and sign-in.')),
      );
    } finally {
      if (mounted) setState(() => _refreshingRoster = false);
    }
  }

  Future<void> _openClass(SchoolClassRecord schoolClass) async {
    final account = widget.session.account;
    final membership = widget.session.activeMembership;
    if (!widget.session.isAuthenticated ||
        account == null ||
        membership == null ||
        membership.schoolId != schoolClass.schoolId) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Your school session has changed. Sign in again.')),
      );
      return;
    }

    final students = await widget.cache.studentsForSchool(
      schoolId: membership.schoolId,
      classId: schoolClass.id,
    );
    if (!mounted) return;

    final roster = students
        .map((student) => AttendanceStudent(
              id: student.id,
              displayName: student.displayName,
              admissionNumber: student.admissionNumber,
            ))
        .toList(growable: false);
    final names = {
      for (final student in students) student.id: student.displayName,
    };

    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => _ClassAttendanceHub(
          schoolId: membership.schoolId,
          actorUserId: account.user.id,
          schoolClass: schoolClass,
          students: roster,
          studentNames: names,
          repository: widget.attendanceRepository,
          syncCoordinator: widget.attendanceSyncCoordinator,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final membership = widget.session.activeMembership;
    if (!widget.session.isAuthenticated || membership == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('School workspace')),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text('A verified sign-in and active school membership are required.'),
          ),
        ),
      );
    }

    if (membership.role == SchoolRole.parentGuardian) {
      final api = widget.guardianApi;
      if (api == null) {
        return Scaffold(
          appBar: AppBar(
            title: Text(membership.schoolName),
            actions: [
              if (widget.onSignOut != null)
                IconButton(
                  tooltip: 'Sign out',
                  onPressed: () => widget.onSignOut!.call(),
                  icon: const Icon(Icons.logout),
                ),
            ],
          ),
          body: const Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Text('The approved school service is not connected yet. Your verified child links and fee invoices will appear here once it is configured.'),
            ),
          ),
        );
      }
      return GuardianFeeScreen(
        schoolId: membership.schoolId,
        userId: widget.session.account!.user.id,
        api: api,
        onSignOut: widget.onSignOut,
      );
    }

    if (membership.role == SchoolRole.student) {
      final api = widget.guardianApi;
      if (api == null) {
        return Scaffold(
          appBar: AppBar(
            title: Text(membership.schoolName),
            actions: [
              if (widget.onSignOut != null)
                IconButton(
                  tooltip: 'Sign out',
                  onPressed: () => widget.onSignOut!.call(),
                  icon: const Icon(Icons.logout),
                ),
            ],
          ),
          body: const Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                'The approved school service is not connected yet. '
                'Your published results and school updates will appear here after setup.',
                textAlign: TextAlign.center,
              ),
            ),
          ),
        );
      }
      return StudentHomeScreen(
        schoolId: membership.schoolId,
        userId: widget.session.account!.user.id,
        api: api,
        onSignOut: widget.onSignOut,
      );
    }

    if ([SchoolRole.platformOwner, SchoolRole.staff].contains(membership.role)) {
      final message = membership.role == SchoolRole.platformOwner
          ? 'Platform accounts do not receive routine access to school student records.'
          : 'This staff account has dashboard-only access. Ask the school administrator if you need additional duties.';
      return Scaffold(
        appBar: AppBar(
          title: Text(membership.schoolName),
          actions: [
            if (widget.onSignOut != null)
              IconButton(
                tooltip: 'Sign out',
                onPressed: () => widget.onSignOut!.call(),
                icon: const Icon(Icons.logout),
              ),
          ],
        ),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(message, textAlign: TextAlign.center),
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(membership.schoolName),
        centerTitle: false,
        backgroundColor: const Color(0xFFFFFBFB),
        foregroundColor: const Color(0xFF8E2430),
        elevation: 0,
        actions: [
          if (widget.onSignOut != null)
            IconButton(
              tooltip: 'Sign out',
              onPressed: () async => widget.onSignOut!.call(),
              icon: const Icon(Icons.logout),
            ),
          IconButton(
            tooltip: widget.rosterRefresher == null
                ? 'Reload cached classes'
                : 'Refresh school roster',
            onPressed: _refreshingRoster ? null : _refreshRoster,
            icon: _refreshingRoster
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.refresh),
          ),
        ],
      ),
      body: FutureBuilder<List<SchoolClassRecord>>(
        future: _classesFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          final classes = snapshot.data ?? const <SchoolClassRecord>[];
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Container(
                key: const Key('school-workspace-welcome'),
                padding: const EdgeInsets.fromLTRB(18, 20, 18, 20),
                decoration: BoxDecoration(
                  color: const Color(0xFF8E2430),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Row(
                      children: [
                        CircleAvatar(
                          radius: 20,
                          backgroundColor: Colors.white,
                          child: Icon(
                            Icons.school_rounded,
                            color: Color(0xFF8E2430),
                          ),
                        ),
                        SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'LION OF JUDAH INTERNATIONAL SCHOOL',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              letterSpacing: .7,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    Text(
                      'Welcome, ${widget.session.account?.user.displayName.isNotEmpty == true ? widget.session.account!.user.displayName : 'school team'}',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 21,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      membership.role == SchoolRole.schoolAdmin
                          ? 'Administrator workspace'
                          : 'Teacher workspace',
                      style: const TextStyle(
                        color: Color(0xFFFFE8E8),
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(height: 12),
                    const Row(
                      children: [
                        Icon(Icons.verified_user_outlined,
                            color: Color(0xFFFFE8E8), size: 16),
                        SizedBox(width: 6),
                        Text(
                          'Signed in with your approved school access',
                          style: TextStyle(
                            color: Color(0xFFFFE8E8),
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              Text(
                'Your school tools',
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      color: const Color(0xFF29252A),
                      fontWeight: FontWeight.w800,
                    ),
              ),
              const SizedBox(height: 10),
              if (membership.role == SchoolRole.schoolAdmin)
                FutureBuilder<int>(
                  future: _cachedStudentCountFuture,
                  builder: (context, studentSnapshot) {
                    final studentCount = studentSnapshot.data;
                    return Card(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 14,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'School overview',
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            const SizedBox(height: 4),
                            const Text(
                              'Records currently saved on this phone. These may not be the school\'s full totals.',
                              style: TextStyle(fontSize: 12),
                            ),
                            const SizedBox(height: 12),
                            Row(
                              children: [
                                Expanded(
                                  child: _OverviewCount(
                                    label: 'Cached classes',
                                    count: classes.length.toString(),
                                    icon: Icons.class_outlined,
                                  ),
                                ),
                                Expanded(
                                  child: _OverviewCount(
                                    label: 'Cached students',
                                    count: studentSnapshot.connectionState ==
                                            ConnectionState.waiting
                                        ? '…'
                                        : studentSnapshot.hasError
                                            ? '—'
                                            : (studentCount ?? 0).toString(),
                                    icon: Icons.people_outline,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              if (snapshot.hasError)
                Card(
                  color: Theme.of(context).colorScheme.errorContainer,
                  child: const ListTile(
                    leading: Icon(Icons.cloud_off_outlined),
                    title: Text('Class list is not available'),
                    subtitle: Text(
                      'You can still open the school tools allowed for your account. '
                      'Reconnect to the approved school service and refresh the class list.',
                    ),
                  ),
                ),
              if ([SchoolRole.schoolAdmin, SchoolRole.teacher].contains(membership.role))
                Card(
                  child: ListTile(
                    leading: const CircleAvatar(child: Icon(Icons.calendar_month_outlined)),
                    title: const Text('Timetable & calendar'),
                    subtitle: const Text('View the school timetable and approved dates'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push<void>(
                      MaterialPageRoute(
                        builder: (_) {
                          final api = widget.guardianApi;
                          if (api == null) {
                            return Scaffold(
                              appBar: AppBar(title: const Text('Timetable & calendar')),
                              body: const Center(
                                child: Padding(
                                  padding: EdgeInsets.all(24),
                                  child: Text('The approved school service is not connected. Timetable and calendar records will appear after it is configured.'),
                                ),
                              ),
                            );
                          }
                          return TimetableCalendarScreen(
                            api: api,
                            schoolId: membership.schoolId,
                            canManage: membership.role == SchoolRole.schoolAdmin,
                          );
                        },
                      ),
                    ),
                  ),
                ),
              if (widget.guardianApi != null &&
                  [SchoolRole.schoolAdmin, SchoolRole.teacher].contains(membership.role))
                Card(
                  child: ListTile(
                    leading: const CircleAvatar(child: Icon(Icons.campaign_outlined)),
                    title: const Text('Announcements and homework'),
                    subtitle: const Text('Read school notices and class assignments'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push<void>(
                      MaterialPageRoute(
                        builder: (_) => SchoolCommunicationsScreen(
                          schoolId: membership.schoolId,
                          userId: widget.session.account!.user.id,
                          api: widget.guardianApi!,
                          canPublishAnnouncements: [SchoolRole.schoolAdmin, SchoolRole.teacher].contains(membership.role),
                          canPublishHomework: [SchoolRole.schoolAdmin, SchoolRole.teacher].contains(membership.role),
                          isSchoolAdmin: membership.role == SchoolRole.schoolAdmin,
                        ),
                      ),
                    ),
                  ),
                ),
              if (widget.guardianApi != null &&
                  [SchoolRole.schoolAdmin, SchoolRole.teacher].contains(membership.role))
                Card(
                  child: ListTile(
                    leading: const CircleAvatar(child: Icon(Icons.fact_check_outlined)),
                    title: const Text('Review student results'),
                    subtitle: const Text('View saved drafts and published marks for your authorized classes'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push<void>(
                      MaterialPageRoute(
                        builder: (_) => TeacherResultsReviewScreen(
                          schoolId: membership.schoolId,
                          currentUserId: widget.session.account!.user.id,
                          api: widget.guardianApi!,
                        ),
                      ),
                    ),
                  ),
                ),
              if (widget.guardianApi != null &&
                  [SchoolRole.schoolAdmin, SchoolRole.teacher].contains(membership.role))
                Card(
                  child: ListTile(
                    leading: const CircleAvatar(child: Icon(Icons.fact_check_outlined)),
                    title: const Text('Enter student results'),
                    subtitle: const Text('Select learners, subjects and terms; save drafts or publish marks'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push<void>(
                      MaterialPageRoute(
                        builder: (_) => TeacherResultsEntryScreen(
                          schoolId: membership.schoolId,
                          actorUserId: widget.session.account!.user.id,
                          api: widget.guardianApi!,
                        ),
                      ),
                    ),
                  ),
                ),
              if (membership.role == SchoolRole.schoolAdmin &&
                  widget.guardianApi != null)
                Card(
                  child: ListTile(
                    leading: const CircleAvatar(child: Icon(Icons.school_outlined)),
                    title: const Text('Academic setup'),
                    subtitle: const Text('Manage academic years, terms, classes and subjects'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push<void>(
                      MaterialPageRoute(
                        builder: (_) => AcademicSetupScreen(
                          schoolId: membership.schoolId,
                          api: widget.guardianApi!,
                        ),
                      ),
                    ),
                  ),
                ),
              if (membership.role == SchoolRole.schoolAdmin &&
                  widget.guardianApi != null)
                Card(
                  child: ListTile(
                    leading: const CircleAvatar(child: Icon(Icons.person_add_alt_1_outlined)),
                    title: const Text('Student admissions'),
                    subtitle: const Text('Register new learners and optionally place them in a class'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push<void>(
                      MaterialPageRoute(
                        builder: (_) => StudentAdmissionsScreen(
                          schoolId: membership.schoolId,
                          actorUserId: widget.session.account!.user.id,
                          api: widget.guardianApi!,
                          draftRepository: widget.studentRegistrationDraftRepository,
                        ),
                      ),
                    ),
                  ),
                ),
              if (membership.role == SchoolRole.schoolAdmin &&
                  widget.guardianApi != null)
                Card(
                  child: ListTile(
                    leading: const CircleAvatar(child: Icon(Icons.assignment_ind_outlined)),
                    title: const Text('Teacher assignments'),
                    subtitle: const Text('Assign teachers to classes, subjects and academic years'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push<void>(
                      MaterialPageRoute(
                        builder: (_) => TeacherAssignmentScreen(
                          schoolId: membership.schoolId,
                          api: widget.guardianApi!,
                        ),
                      ),
                    ),
                  ),
                ),
              if (membership.role == SchoolRole.schoolAdmin)
                Card(
                  child: ListTile(
                    leading: const CircleAvatar(child: Icon(Icons.account_balance_wallet_outlined)),
                    title: const Text('School fees'),
                    subtitle: const Text('View invoices and record payments, including offline'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push<void>(
                      MaterialPageRoute(
                        builder: (_) => FeeManagementScreen(
                          schoolId: membership.schoolId,
                          actorUserId: widget.session.account!.user.id,
                          repository: FeeRepository(),
                          invoiceRefresher: widget.feeInvoiceRefresher,
                          paymentSyncCoordinator: widget.feePaymentSyncCoordinator,
                          api: widget.guardianApi,
                        ),
                      ),
                    ),
                  ),
                ),
              if (membership.role == SchoolRole.schoolAdmin &&
                  widget.guardianApi != null)
                Card(
                  child: ListTile(
                    leading: const CircleAvatar(child: Icon(Icons.badge_outlined)),
                    title: const Text('Staff directory'),
                    subtitle: const Text('View teachers and other staff, including employment and access status'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push<void>(
                      MaterialPageRoute(
                        builder: (_) => StaffDirectoryScreen(
                          schoolId: membership.schoolId,
                          api: widget.guardianApi!,
                        ),
                      ),
                    ),
                  ),
                ),
              if (membership.role == SchoolRole.schoolAdmin &&
                  widget.guardianApi != null)
                Card(
                  child: ListTile(
                    leading: const CircleAvatar(child: Icon(Icons.manage_accounts_outlined)),
                    title: const Text('School accounts'),
                    subtitle: const Text('View members and suspend or revoke school access'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push<void>(
                      MaterialPageRoute(
                        builder: (_) => SchoolMemberManagementScreen(
                          schoolId: membership.schoolId,
                          currentUserId: widget.session.account!.user.id,
                          api: widget.guardianApi!,
                        ),
                      ),
                    ),
                  ),
                ),
              if (membership.role == SchoolRole.schoolAdmin &&
                  widget.guardianApi != null)
                Card(
                  child: ListTile(
                    leading: const CircleAvatar(child: Icon(Icons.verified_user_outlined)),
                    title: const Text('Guardian verification'),
                    subtitle: const Text('Review and verify parent or guardian links to learners'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push<void>(
                      MaterialPageRoute(
                        builder: (_) => GuardianLinkManagementScreen(
                          schoolId: membership.schoolId,
                          api: widget.guardianApi!,
                        ),
                      ),
                    ),
                  ),
                ),
              if ([SchoolRole.schoolAdmin, SchoolRole.teacher].contains(membership.role))
                Card(
                  child: ListTile(
                    key: const Key('school-workspace-attendance'),
                    leading: const CircleAvatar(
                      child: Icon(Icons.fact_check_outlined),
                    ),
                    title: const Text('Attendance register'),
                    subtitle: const Text(
                      'Choose a class to take attendance or review saved registers',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () {
                      if (classes.isEmpty) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text(
                              'No approved classes are loaded yet. Refresh the school roster first.',
                            ),
                          ),
                        );
                        return;
                      }
                      showModalBottomSheet<void>(
                        context: context,
                        builder: (sheetContext) => SafeArea(
                          child: ListView(
                            shrinkWrap: true,
                            padding: const EdgeInsets.all(16),
                            children: [
                              Text(
                                'Choose a class',
                                style: Theme.of(sheetContext).textTheme.titleLarge,
                              ),
                              const SizedBox(height: 8),
                              for (final schoolClass in classes)
                                ListTile(
                                  leading: const Icon(Icons.class_outlined),
                                  title: Text(schoolClass.name),
                                  subtitle: Text(
                                    schoolClass.streamName?.isNotEmpty == true
                                        ? schoolClass.streamName!
                                        : 'Attendance register',
                                  ),
                                  trailing: const Icon(Icons.chevron_right),
                                  onTap: () {
                                    Navigator.of(sheetContext).pop();
                                    _openClass(schoolClass);
                                  },
                                ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              if (classes.isEmpty)
                const Card(
                  child: ListTile(
                    leading: Icon(Icons.info_outline),
                    title: Text('No classes loaded yet'),
                    subtitle: Text(
                      'Connect to the approved school service and refresh the roster. '
                      'School tools above remain available where your account has permission.',
                    ),
                  ),
                ),
              ...classes.map((schoolClass) => Card(
                    child: ListTile(
                      leading: const CircleAvatar(
                        child: Icon(Icons.class_outlined),
                      ),
                      title: Text(schoolClass.name),
                      subtitle: Text(
                        schoolClass.streamName?.isNotEmpty == true
                            ? schoolClass.streamName!
                            : 'Class attendance',
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => _openClass(schoolClass),
                    ),
                  )),
            ],
          );
        },
      ),
    );
  }
}

class _ClassAttendanceHub extends StatelessWidget {
  const _ClassAttendanceHub({
    required this.schoolId,
    required this.actorUserId,
    required this.schoolClass,
    required this.students,
    required this.studentNames,
    required this.repository,
    required this.syncCoordinator,
  });

  final String schoolId;
  final String actorUserId;
  final SchoolClassRecord schoolClass;
  final List<AttendanceStudent> students;
  final Map<String, String> studentNames;
  final AttendanceRepository? repository;
  final AttendanceSyncCoordinator? syncCoordinator;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(schoolClass.name)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: ListTile(
              leading: const Icon(Icons.fact_check_outlined),
              title: const Text('Take attendance'),
              subtitle: Text('${students.length} students in the cached class roster'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push<void>(
                MaterialPageRoute(
                  builder: (_) => AttendanceRegisterScreen(
                    schoolId: schoolId,
                    actorUserId: actorUserId,
                    classId: schoolClass.id,
                    className: schoolClass.name,
                    students: students,
                    repository: repository,
                  ),
                ),
              ),
            ),
          ),
          Card(
            child: ListTile(
              leading: const Icon(Icons.history_outlined),
              title: const Text('Review saved attendance'),
              subtitle: const Text('View and correct attendance that has not synced'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push<void>(
                MaterialPageRoute(
                  builder: (_) => AttendanceReviewScreen(
                    schoolId: schoolId,
                    actorUserId: actorUserId,
                    classId: schoolClass.id,
                    className: schoolClass.name,
                    attendanceDate: DateTime.now(),
                    studentNames: studentNames,
                    repository: repository,
                  ),
                ),
              ),
            ),
          ),
          if (syncCoordinator != null)
            AttendanceSyncTile(
              onSync: () => syncCoordinator!.syncPending(
                schoolId: schoolId,
                actorUserId: actorUserId,
              ),
            ),
        ],
      ),
    );
  }
}


class _OverviewCount extends StatelessWidget {
  const _OverviewCount({
    required this.label,
    required this.count,
    required this.icon,
  });

  final String label;
  final String count;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 22),
        const SizedBox(width: 8),
        Flexible(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(count, style: Theme.of(context).textTheme.titleLarge),
              Text(label, style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
        ),
      ],
    );
  }
}
