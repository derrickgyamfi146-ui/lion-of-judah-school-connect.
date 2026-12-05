// ignore_for_file: deprecated_member_use

import 'package:flutter/material.dart';

import '../auth/account_models.dart';
import '../auth/auth_session_controller.dart';
import '../auth/sign_in_screen.dart';

/// First screen for a signed-out user. Selecting a role only preselects the
/// sign-in flow; the trusted school API still verifies the actual membership.
class SchoolRoleWelcomeScreen extends StatelessWidget {
  const SchoolRoleWelcomeScreen({
    super.key,
    this.session,
    this.onSignedIn,
    this.unavailableMessage,
    this.unavailableDetail,
  });

  final AuthSessionController? session;
  final VoidCallback? onSignedIn;
  final String? unavailableMessage;
  final String? unavailableDetail;

  @override
  Widget build(BuildContext context) {
    const burgundy = Color(0xFF8E2430);
    const gold = Color(0xFFD5A83A);
    final roles = <({SchoolRole role, String title, String subtitle, IconData icon})>[
      (role: SchoolRole.student, title: 'Student', subtitle: 'Learning and school updates', icon: Icons.school_rounded),
      (role: SchoolRole.parentGuardian, title: 'Parent', subtitle: 'Your child’s progress and updates', icon: Icons.family_restroom_rounded),
      (role: SchoolRole.teacher, title: 'Teacher', subtitle: 'Classes, attendance and results', icon: Icons.cast_for_education_rounded),
      (role: SchoolRole.schoolAdmin, title: 'Admin', subtitle: 'School management and records', icon: Icons.admin_panel_settings_rounded),
    ];

    return Scaffold(
      backgroundColor: const Color(0xFFF7F5F4),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 28),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.fromLTRB(20, 26, 20, 25),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFF741D29), burgundy],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(26),
                      boxShadow: [
                        BoxShadow(color: burgundy.withValues(alpha: .18), blurRadius: 22, offset: const Offset(0, 10)),
                      ],
                    ),
                    child: const Column(
                      children: [
                        CircleAvatar(
                          radius: 34,
                          backgroundColor: Colors.white,
                          child: Icon(Icons.school_rounded, size: 39, color: burgundy),
                        ),
                        SizedBox(height: 17),
                        Text(
                          'LION OF JUDAH',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Colors.white, fontSize: 23, fontWeight: FontWeight.w900, letterSpacing: 1.3),
                        ),
                        SizedBox(height: 5),
                        Text(
                          'INTERNATIONAL SCHOOL',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Color(0xFFFFE8E8), fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 2.1),
                        ),
                        SizedBox(height: 14),
                        Text(
                          'Welcome to our school community',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 30),
                  const Text(
                    'Who are you?',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 25, fontWeight: FontWeight.w900, color: Color(0xFF24212A)),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Choose your section to continue',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 14, color: Color(0xFF6B6670)),
                  ),
                  const SizedBox(height: 22),
                  ...roles.map((item) => Padding(
                    padding: const EdgeInsets.only(bottom: 13),
                    child: Material(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(18),
                      child: InkWell(
                        key: Key('role-choice-${item.role.name}'),
                        borderRadius: BorderRadius.circular(18),
                        onTap: () {
                          final authSession = session;
                          final signedIn = onSignedIn;
                          if (authSession == null || signedIn == null) {
                            showDialog<void>(
                              context: context,
                              builder: (dialogContext) => AlertDialog(
                                title: Text(unavailableMessage ?? 'School sign-in is not ready'),
                                content: Text(unavailableDetail ?? 'The school service must be connected before accounts can sign in.'),
                                actions: [
                                  TextButton(
                                    onPressed: () => Navigator.of(dialogContext).pop(),
                                    child: const Text('OK'),
                                  ),
                                ],
                              ),
                            );
                            return;
                          }
                          Navigator.of(context).push<void>(
                            MaterialPageRoute(
                              builder: (_) => SignInScreen(
                                session: authSession,
                                onSignedIn: signedIn,
                                initialRole: item.role,
                              ),
                            ),
                          );
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 17, vertical: 17),
                          decoration: BoxDecoration(
                            border: Border.all(color: const Color(0xFFE8E1E1)),
                            borderRadius: BorderRadius.circular(18),
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 54,
                                height: 54,
                                decoration: BoxDecoration(color: burgundy.withValues(alpha: .09), borderRadius: BorderRadius.circular(15)),
                                child: Icon(item.icon, color: burgundy, size: 29),
                              ),
                              const SizedBox(width: 15),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(item.title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: Color(0xFF28232A))),
                                    const SizedBox(height: 4),
                                    Text(item.subtitle, style: const TextStyle(fontSize: 12, color: Color(0xFF77717A))),
                                  ],
                                ),
                              ),
                              const Icon(Icons.arrow_forward_ios_rounded, size: 17, color: burgundy),
                            ],
                          ),
                        ),
                      ),
                    ),
                  )),
                  const SizedBox(height: 6),
                  const Text(
                    'Secure access for our school community',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Color(0xFF8A838B), fontSize: 12),
                  ),
                  const SizedBox(height: 4),
                  const Icon(Icons.verified_user_outlined, color: gold, size: 20),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
