// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'account_models.dart';
import 'auth_repository.dart';
import 'auth_session_controller.dart';
import 'member_invitation_accept_screen.dart';

/// Sign-in form that delegates all credential verification to the injected
/// authentication service. Role selection only chooses an existing server
/// membership; it never creates an account or grants permissions locally.
class SignInScreen extends StatefulWidget {
  const SignInScreen({
    super.key,
    required this.session,
    required this.onSignedIn,
    this.initialRole,
  });

  final AuthSessionController session;
  final VoidCallback onSignedIn;
  final SchoolRole? initialRole;

  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends State<SignInScreen> {
  final _formKey = GlobalKey<FormState>();
  final _identifierController = TextEditingController();
  final _passwordController = TextEditingController();
  final _administratorCodeController = TextEditingController();
  bool _submitting = false;
  bool _obscurePassword = true;
  SchoolRole? _selectedRole;

  @override
  void initState() {
    super.initState();
    _selectedRole = widget.initialRole;
  }
  String? _errorMessage;

  static const _availableRoles = <SchoolRole>[
    SchoolRole.schoolAdmin,
    SchoolRole.teacher,
    SchoolRole.parentGuardian,
    SchoolRole.student,
  ];

  String _roleLabel(SchoolRole role) {
    switch (role) {
      case SchoolRole.schoolAdmin:
        return 'Administrator';
      case SchoolRole.teacher:
        return 'Teacher';
      case SchoolRole.parentGuardian:
        return 'Parent / Guardian';
      case SchoolRole.student:
        return 'Student';
      case SchoolRole.platformOwner:
        return 'Platform owner';
      case SchoolRole.staff:
        return 'Staff';
    }
  }

  @override
  void dispose() {
    _identifierController.dispose();
    _passwordController.dispose();
    _administratorCodeController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_submitting || !_formKey.currentState!.validate()) return;
    final requestedRole = _selectedRole;
    if (requestedRole == null) return;

    setState(() {
      _submitting = true;
      _errorMessage = null;
    });
    try {
      final account = await widget.session.signIn(
        identifier: _identifierController.text.trim(),
        password: _passwordController.text,
        administratorActivationCode:
            requestedRole == SchoolRole.schoolAdmin &&
                    _administratorCodeController.text.trim().isNotEmpty
                ? _administratorCodeController.text.trim()
                : null,
      );

      // The API supplies the trusted memberships. A choice on this screen
      // merely selects one of those active memberships and cannot elevate
      // an account to a role it was not already granted by the school.
      SchoolMembership? matchingMembership;
      for (final membership in account.memberships) {
        if (membership.isActive && membership.role == requestedRole) {
          matchingMembership = membership;
          break;
        }
      }

      if (matchingMembership == null) {
        await widget.session.signOut();
        if (!mounted) return;
        setState(() {
          _errorMessage =
              'This account is not registered as ' +
              _roleLabel(requestedRole) +
              '. Choose the correct role or contact the school.';
        });
        return;
      }

      widget.session.selectSchool(matchingMembership.id);
      if (!mounted) return;
      _passwordController.clear();
      _administratorCodeController.clear();
      widget.onSignedIn();
    } on AuthFailure catch (error) {
      if (!mounted) return;
      final isAdminActivationPending = requestedRole == SchoolRole.schoolAdmin &&
          _administratorCodeController.text.trim().isEmpty &&
          error.code == AuthFailureCode.membershipUnavailable;
      setState(() => _errorMessage = isAdminActivationPending
          ? 'This administrator account needs its one-time activation code. Enter the code supplied by the school owner for the first sign-in.'
          : error.message);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'We could not sign you in. Please try again.';
      });
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('School Connect'),
        centerTitle: true,
        backgroundColor: const Color(0xFFFFFBFB),
        foregroundColor: const Color(0xFF8E2430),
        elevation: 0,
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      key: const Key('school-sign-in-brand'),
                      padding: const EdgeInsets.fromLTRB(20, 24, 20, 22),
                      decoration: BoxDecoration(
                        color: const Color(0xFF8E2430),
                        borderRadius: BorderRadius.circular(22),
                        boxShadow: [
                          BoxShadow(
                            color: const Color(0xFF8E2430).withValues(alpha: .16),
                            blurRadius: 18,
                            offset: const Offset(0, 8),
                          ),
                        ],
                      ),
                      child: const Column(
                        children: [
                          CircleAvatar(
                            radius: 30,
                            backgroundColor: Colors.white,
                            child: Icon(
                              Icons.school_rounded,
                              color: Color(0xFF8E2430),
                              size: 34,
                            ),
                          ),
                          SizedBox(height: 14),
                          Text(
                            'LION OF JUDAH',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 21,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1.1,
                            ),
                          ),
                          SizedBox(height: 4),
                          Text(
                            'INTERNATIONAL SCHOOL',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: Color(0xFFFFE8E8),
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 2,
                            ),
                          ),
                          SizedBox(height: 12),
                          Text(
                            'Welcome back',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 18,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          SizedBox(height: 4),
                          Text(
                            'Your school community, together.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: Color(0xFFFFE8E8),
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 22),
                    Text(
                      'Sign in to your school account',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                            color: const Color(0xFF29252A),
                            fontWeight: FontWeight.w800,
                          ),
                    ),
                    const SizedBox(height: 7),
                    const Text(
                      'Choose your section and use the details provided by your school.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Color(0xFF68636A), height: 1.4),
                    ),
                    const SizedBox(height: 22),
                    DropdownButtonFormField<SchoolRole>(
                      key: const Key('sign-in-role'),
                      initialValue: _selectedRole,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Who are you?',
                        prefixIcon: Icon(Icons.groups_outlined),
                        border: OutlineInputBorder(),
                      ),
                      items: _availableRoles
                          .map(
                            (role) => DropdownMenuItem<SchoolRole>(
                              value: role,
                              child: Text(_roleLabel(role)),
                            ),
                          )
                          .toList(growable: false),
                      onChanged: _submitting
                          ? null
                          : (role) => setState(() {
                                _selectedRole = role;
                                _errorMessage = null;
                              }),
                      validator: (role) =>
                          role == null ? 'Choose your section.' : null,
                    ),
                    if (_selectedRole == SchoolRole.schoolAdmin) ...[
                      const SizedBox(height: 12),
                      TextFormField(
                        key: const Key('administrator-activation-code'),
                        controller: _administratorCodeController,
                        enabled: !_submitting,
                        keyboardType: TextInputType.number,
                        textAlign: TextAlign.center,
                        textCapitalization: TextCapitalization.none,
                        autocorrect: false,
                        enableSuggestions: false,
                        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                        maxLength: 8,
                        decoration: const InputDecoration(
                          labelText: '8-digit administrator PIN',
                          helperText: 'Enter the one-time PIN supplied by the school. You only need it for your first administrator sign-in.',
                          prefixIcon: Icon(Icons.key_outlined),
                          border: OutlineInputBorder(),
                          counterText: '',
                        ),
                      ),
                      const SizedBox(height: 12),
                      Container(
                        key: const Key('administrator-access-notice'),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: colors.secondaryContainer,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(Icons.verified_user_outlined),
                            SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                'Administrator access must be approved and '
                                'activated by the school. Choosing this option '
                                'does not grant administrator permissions. '
                                'One-time code entry will be available only '
                                'when the school service can verify those codes securely.',
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: _identifierController,
                      enabled: !_submitting,
                      keyboardType: TextInputType.emailAddress,
                      textInputAction: TextInputAction.next,
                      autofillHints: const [AutofillHints.username],
                      decoration: const InputDecoration(
                        labelText: 'School email address',
                        prefixIcon: Icon(Icons.person_outline),
                        border: OutlineInputBorder(),
                      ),
                      validator: (value) =>
                          value == null || value.trim().isEmpty
                              ? 'Enter your school email address.'
                              : null,
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: _passwordController,
                      enabled: !_submitting,
                      obscureText: _obscurePassword,
                      textInputAction: TextInputAction.done,
                      autofillHints: const [AutofillHints.password],
                      onFieldSubmitted: (_) => _submit(),
                      decoration: InputDecoration(
                        labelText: 'Password',
                        prefixIcon: const Icon(Icons.lock_outline),
                        border: const OutlineInputBorder(),
                        suffixIcon: IconButton(
                          tooltip: _obscurePassword
                              ? 'Show password'
                              : 'Hide password',
                          onPressed: _submitting
                              ? null
                              : () => setState(
                                    () => _obscurePassword = !_obscurePassword,
                                  ),
                          icon: Icon(
                            _obscurePassword
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                          ),
                        ),
                      ),
                      validator: (value) => value == null || value.isEmpty
                          ? 'Enter your password.'
                          : null,
                    ),
                    if (_errorMessage != null) ...[
                      const SizedBox(height: 16),
                      Text(
                        _errorMessage!,
                        key: const Key('sign-in-error'),
                        style: TextStyle(color: colors.error),
                        textAlign: TextAlign.center,
                      ),
                    ],
                    const SizedBox(height: 24),
                    FilledButton(
                      onPressed: _submitting ? null : _submit,
                      child: _submitting
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Text('Sign in'),
                    ),
                    const SizedBox(height: 8),
                    TextButton.icon(
                      key: const Key('accept-school-invitation'),
                      onPressed: _submitting
                          ? null
                          : () => Navigator.of(context).push<void>(
                                MaterialPageRoute(
                                  builder: (_) => MemberInvitationAcceptScreen(
                                    session: widget.session,
                                    onAccepted: widget.onSignedIn,
                                  ),
                                ),
                              ),
                      icon: const Icon(Icons.mark_email_read_outlined),
                      label: const Text('Have a school invitation? Create an account'),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'If you cannot sign in, contact the school administrator. '
                      'Your role and access are checked by the school service.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 12, color: Colors.black54),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
