// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'account_models.dart';
import 'auth_repository.dart';
import 'auth_session_controller.dart';

/// New parents, teachers and staff can create a Firebase sign-in only when
/// they hold a valid school-issued invitation. The server assigns the role.
class MemberInvitationAcceptScreen extends StatefulWidget {
  const MemberInvitationAcceptScreen({
    super.key,
    required this.session,
    required this.onAccepted,
  });

  final AuthSessionController session;
  final VoidCallback onAccepted;

  @override
  State<MemberInvitationAcceptScreen> createState() =>
      _MemberInvitationAcceptScreenState();
}

class _MemberInvitationAcceptScreenState
    extends State<MemberInvitationAcceptScreen> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _confirmPassword = TextEditingController();
  final _invitationCode = TextEditingController();
  bool _verificationSent = false;
  bool _submitting = false;
  bool _obscurePassword = true;
  String? _message;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _confirmPassword.dispose();
    _invitationCode.dispose();
    super.dispose();
  }

  Future<void> _createAccount() async {
    if (_submitting || !_formKey.currentState!.validate()) return;
    if (_confirmPassword.text != _password.text) {
      setState(() => _error = 'The passwords do not match.');
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
      _message = null;
    });
    try {
      await widget.session.startMemberInvitationRegistration(
        email: _email.text.trim(),
        password: _password.text,
      );
      if (!mounted) return;
      setState(() {
        _verificationSent = true;
        _message =
            'We sent a verification email to ${_email.text.trim()}. Open it, tap the verification link, then return here. Keep this screen open while you check your email.';
      });
    } on AuthFailure catch (error) {
      if (!mounted) return;
      setState(() => _error = error.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _error = 'The account could not be created. Check your connection and try again.');
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _signInExistingAccount() async {
    if (_submitting || !_formKey.currentState!.validate()) return;
    setState(() {
      _submitting = true;
      _error = null;
      _message = null;
    });
    try {
      await widget.session.startMemberInvitationSignIn(
        email: _email.text.trim(),
        password: _password.text,
      );
      if (!mounted) return;
      setState(() {
        _verificationSent = true;
        _message =
            'You are signed in. We sent a verification email if this address was not verified yet. Check your email, then enter the school invitation code below.';
      });
    } on AuthFailure catch (error) {
      if (!mounted) return;
      if (error.code == AuthFailureCode.emailNotVerified) {
        setState(() {
          _verificationSent = true;
          _message = error.message;
        });
      } else {
        setState(() => _error = error.message);
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _error = 'The account could not be signed in. Check your connection and try again.');
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _finishInvitation() async {
    if (_submitting) return;
    final code = _invitationCode.text.trim();
    if (code.length != 43) {
      setState(() => _error = 'Enter the 43-character invitation code supplied by the school.');
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
      _message = null;
    });
    try {
      // Supabase does not restore a client session from a sign-up response
      // while email confirmation is pending. Re-authenticate after the user
      // has clicked the verification link, then redeem the school invitation.
      await widget.session.startMemberInvitationSignIn(
        email: _email.text.trim(),
        password: _password.text,
      );
      final account = await widget.session.completeMemberInvitationRegistration(
        invitationCode: code,
      );
      SchoolMembership? membership;
      for (final candidate in account.memberships) {
        if (candidate.isActive) {
          membership = candidate;
          break;
        }
      }
      if (membership == null) {
        throw const AuthFailure(
          AuthFailureCode.membershipUnavailable,
          'The school invitation did not create an active school membership. Contact the school.',
        );
      }
      widget.session.selectSchool(membership.id);
      if (!mounted) return;
      _password.clear();
      _confirmPassword.clear();
      _invitationCode.clear();
      widget.onAccepted();
    } on AuthFailure catch (error) {
      if (!mounted) return;
      setState(() => _error = error.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _error = 'The invitation could not be accepted. Check the code and try again.');
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Accept school invitation')),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Icon(Icons.mark_email_read_outlined, size: 52),
                    const SizedBox(height: 12),
                    Text(
                      'Create your school account',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Use the email address you want the school to contact. You need a valid invitation code from the school.',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 22),
                    TextFormField(
                      controller: _email,
                      enabled: !_submitting && !_verificationSent,
                      keyboardType: TextInputType.emailAddress,
                      autofillHints: const [AutofillHints.email],
                      decoration: const InputDecoration(
                        labelText: 'Email address',
                        prefixIcon: Icon(Icons.email_outlined),
                        border: OutlineInputBorder(),
                      ),
                      validator: (value) {
                        final normalized = value?.trim() ?? '';
                        return RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$')
                                .hasMatch(normalized)
                            ? null
                            : 'Enter a valid email address.';
                      },
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _password,
                      enabled: !_submitting && !_verificationSent,
                      obscureText: _obscurePassword,
                      autofillHints: const [AutofillHints.newPassword],
                      decoration: InputDecoration(
                        labelText: 'Create password (at least 8 characters)',
                        prefixIcon: const Icon(Icons.lock_outline),
                        border: const OutlineInputBorder(),
                        suffixIcon: IconButton(
                          tooltip: _obscurePassword ? 'Show password' : 'Hide password',
                          onPressed: _submitting || _verificationSent
                              ? null
                              : () => setState(() => _obscurePassword = !_obscurePassword),
                          icon: Icon(_obscurePassword
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined),
                        ),
                      ),
                      validator: (value) => (value ?? '').length >= 8
                          ? null
                          : 'Use at least 8 characters.',
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _confirmPassword,
                      enabled: !_submitting && !_verificationSent,
                      obscureText: true,
                      decoration: const InputDecoration(
                        labelText: 'Confirm password',
                        prefixIcon: Icon(Icons.lock_reset_outlined),
                        border: OutlineInputBorder(),
                      ),
                      validator: (_) => null,
                    ),
                    if (_verificationSent) ...[
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _invitationCode,
                        enabled: !_submitting,
                        maxLength: 43,
                        autocorrect: false,
                        enableSuggestions: false,
                        decoration: const InputDecoration(
                          labelText: 'One-time school invitation code',
                          helperText: 'The school gave this code to you privately.',
                          prefixIcon: Icon(Icons.key_outlined),
                          border: OutlineInputBorder(),
                          counterText: '',
                        ),
                      ),
                    ],
                    if (_message != null) ...[
                      const SizedBox(height: 14),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: colors.secondaryContainer,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(_message!),
                      ),
                    ],
                    if (_error != null) ...[
                      const SizedBox(height: 14),
                      Text(
                        _error!,
                        key: const Key('invitation-registration-error'),
                        style: TextStyle(color: colors.error),
                      ),
                    ],
                    if (!_verificationSent) ...[
                      const SizedBox(height: 8),
                      OutlinedButton(
                        onPressed: _submitting ? null : _signInExistingAccount,
                        child: const Text('Already have an account? Sign in to accept invitation'),
                      ),
                    ],
                    const SizedBox(height: 20),
                    FilledButton(
                      onPressed: _submitting
                          ? null
                          : _verificationSent
                              ? _finishInvitation
                              : _createAccount,
                      child: _submitting
                          ? const SizedBox(
                              height: 20,
                              width: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Text(_verificationSent
                              ? 'I have verified — accept invitation'
                              : 'Create account and send verification email'),
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'Your role comes from the school invitation, not from a choice on this screen. Each invitation can be used once and expires after seven days.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 12),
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
