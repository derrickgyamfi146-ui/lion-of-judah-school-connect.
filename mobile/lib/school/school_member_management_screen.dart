// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../auth/school_api_client.dart';

/// Administrator-only membership management. The API remains the authority
/// for every operation and the directory is deliberately not cached offline.
class SchoolMemberManagementScreen extends StatefulWidget {
  const SchoolMemberManagementScreen({super.key, required this.schoolId, required this.currentUserId, required this.api});

  final String schoolId;
  final String currentUserId;
  final SchoolApiClient api;

  @override
  State<SchoolMemberManagementScreen> createState() => _SchoolMemberManagementScreenState();
}

class _SchoolMemberManagementScreenState extends State<SchoolMemberManagementScreen> {
  late Future<List<Map<String, Object?>>> _members;
  late Future<List<Map<String, Object?>>> _invitations;
  final Set<String> _busyMemberIds = <String>{};
  bool _creatingInvitation = false;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    _members = widget.api.fetchSchoolMembers(widget.schoolId);
    _invitations = widget.api.fetchSchoolMemberInvitations(widget.schoolId);
  }

  Future<void> _changeStatus(Map<String, Object?> member, String status) async {
    final id = member['id'] as String;
    final name = (member['displayName'] as String).trim();
    final action = status == 'suspended' ? 'suspend' : 'revoke';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('${status == 'suspended' ? 'Suspend' : 'Revoke'} school access?'),
        content: Text('This will $action access for ${name.isEmpty ? 'this account' : name} in this school. It will not delete the account or its school records. ${status == 'revoked' ? 'Revocation cannot be undone from this screen.' : 'An administrator can review the account later.'}'),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.of(dialogContext).pop(true), child: Text(status == 'suspended' ? 'Suspend access' : 'Revoke access')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busyMemberIds.add(id));
    try {
      await widget.api.updateSchoolMemberStatus(schoolId: widget.schoolId, memberUserId: id, status: status);
      if (!mounted) return;
      setState(_reload);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('School access $status.')));
    } on SchoolApiException catch (error) {
      if (!mounted) return;
      final message = error.code == 'LAST_ACTIVE_SCHOOL_ADMIN'
          ? 'The last active school administrator cannot be suspended or revoked.'
          : error.code == 'SCHOOL_MEMBER_ALREADY_REVOKED'
              ? 'This membership has already been revoked.'
              : error.message;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
      setState(_reload);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Could not update school access. Check the connection and try again.')));
    } finally {
      if (mounted) setState(() => _busyMemberIds.remove(id));
    }
  }

  Future<void> _revokeInvitation(Map<String, Object?> invitation) async {
    final id = invitation['id'] as String;
    final name = (invitation['displayName'] as String).trim();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Revoke invitation?'),
        content: Text('This will revoke the invitation for ${name.isEmpty ? 'this person' : name}. It will not affect other school accounts.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Keep invitation'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Revoke invitation'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final busyKey = 'invitation:$id';
    setState(() => _busyMemberIds.add(busyKey));
    try {
      await widget.api.revokeSchoolMemberInvitation(
        schoolId: widget.schoolId,
        invitationId: id,
      );
      if (!mounted) return;
      setState(_reload);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Invitation revoked.')),
      );
    } on SchoolApiException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.message)),
      );
      setState(_reload);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('The invitation could not be revoked. Check the connection.')),
      );
    } finally {
      if (mounted) setState(() => _busyMemberIds.remove(busyKey));
    }
  }

  Future<void> _createInvitation() async {
    final nameController = TextEditingController();
    final staffNumberController = TextEditingController();
    final formKey = GlobalKey<FormState>();
    var selectedRole = 'guardian';

    final details = await showDialog<Map<String, String>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('Invite a school member'),
          content: SizedBox(
            width: 420,
            child: Form(
              key: formKey,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      'Enter the name and role approved by the school. The invitation code can be used once and expires after seven days.',
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: nameController,
                      autofocus: true,
                      textCapitalization: TextCapitalization.words,
                      maxLength: 160,
                      decoration: const InputDecoration(
                        labelText: 'Full name',
                        border: OutlineInputBorder(),
                      ),
                      validator: (value) => value == null || value.trim().isEmpty
                          ? 'Enter the person’s name.'
                          : null,
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: selectedRole,
                      decoration: const InputDecoration(
                        labelText: 'Account type',
                        border: OutlineInputBorder(),
                      ),
                      items: const [
                        DropdownMenuItem(value: 'guardian', child: Text('Parent / Guardian')),
                        DropdownMenuItem(value: 'teacher', child: Text('Teacher')),
                        DropdownMenuItem(value: 'staff', child: Text('Other staff')),
                      ],
                      onChanged: (value) {
                        if (value != null) setDialogState(() => selectedRole = value);
                      },
                    ),
                    if (selectedRole != 'guardian') ...[
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: staffNumberController,
                        maxLength: 40,
                        decoration: const InputDecoration(
                          labelText: 'School staff number',
                          border: OutlineInputBorder(),
                        ),
                        validator: (value) => value == null || value.trim().isEmpty
                            ? 'Enter the school-issued staff number.'
                            : null,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                if (!formKey.currentState!.validate()) return;
                Navigator.of(dialogContext).pop({
                  'displayName': nameController.text.trim(),
                  'role': selectedRole,
                  'staffNumber': staffNumberController.text.trim(),
                });
              },
              child: const Text('Create invitation'),
            ),
          ],
        ),
      ),
    );

    // The dialog route may still be running its reverse transition after
    // showDialog completes. The short-lived controllers are left to be
    // collected after the dialog subtree is removed rather than disposed
    // while TextFormField is still listening during that transition.
    if (details == null || !mounted) return;

    setState(() => _creatingInvitation = true);
    try {
      final invitation = await widget.api.createSchoolMemberInvitation(
        schoolId: widget.schoolId,
        displayName: details['displayName']!,
        role: details['role']!,
        staffNumber: details['staffNumber'],
      );
      if (!mounted) return;
      final code = invitation['code'] as String?;
      if (code == null || code.length != 43) {
        throw const SchoolApiException(
          'invalid_member_invitation_response',
          'The school service did not return a valid invitation code.',
        );
      }
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Invitation created'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('For ${details['displayName']} · ${_roleLabel(details['role']!)}'),
              const SizedBox(height: 12),
              const Text('Give this code privately to the person. It can be used once and expires in seven days. It will not be shown again.'),
              const SizedBox(height: 12),
              SelectableText(
                code,
                key: const Key('school-member-invitation-code'),
                style: const TextStyle(fontWeight: FontWeight.bold, letterSpacing: 1.1),
              ),
            ],
          ),
          actions: [
            TextButton.icon(
              onPressed: () => Clipboard.setData(ClipboardData(text: code)),
              icon: const Icon(Icons.copy),
              label: const Text('Copy code'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Done'),
            ),
          ],
        ),
      );
      if (mounted) {
        setState(_reload);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Invitation created. Share the code privately; do not post it in a group.')),
        );
      }
    } on SchoolApiException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.message)),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('The invitation could not be created. Check the connection and try again.')),
      );
    } finally {
      if (mounted) setState(() => _creatingInvitation = false);
    }
  }

  String _roleLabel(String role) => switch (role) {
    'school_admin' => 'School administrator',
    'teacher' => 'Teacher',
    'guardian' => 'Parent / guardian',
    'staff' => 'Staff',
    'student' => 'Student',
    'platform_owner' => 'Platform owner',
    _ => 'School member',
  };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('School accounts'),
        actions: [
          IconButton(
            tooltip: 'Invite parent, teacher or staff',
            onPressed: _creatingInvitation ? null : _createInvitation,
            icon: const Icon(Icons.person_add_alt_1),
          ),
          IconButton(
            tooltip: 'Refresh accounts',
            onPressed: () => setState(_reload),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: FutureBuilder<List<Map<String, Object?>>>(
        future: _members,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator());
          if (snapshot.hasError) {
            return Center(child: Padding(padding: const EdgeInsets.all(24), child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.cloud_off_outlined, size: 40), const SizedBox(height: 12), const Text('School accounts could not be loaded.'), const SizedBox(height: 12),
              FilledButton.icon(onPressed: () => setState(_reload), icon: const Icon(Icons.refresh), label: const Text('Try again')),
            ])));
          }
          final members = snapshot.data ?? const <Map<String, Object?>>[];
          return ListView(padding: const EdgeInsets.all(12), children: [
            const Padding(padding: EdgeInsets.fromLTRB(4, 4, 4, 12), child: Text('Only school administrators can manage access. Changes apply to this school only.')),
            if (members.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 18),
                child: Text('No school accounts have been activated yet. Use the add button to invite a parent, teacher or staff member.'),
              ),
            ...members.map((member) {
              final id = member['id'] as String;
              final name = (member['displayName'] as String).trim();
              final role = member['role'] as String;
              final status = member['status'] as String;
              final accountActive = member['accountActive'] as bool;
              final isSelf = id == widget.currentUserId;
              final busy = _busyMemberIds.contains(id);
              final statusLabel = status == 'active' ? 'Active' : status == 'suspended' ? 'Suspended' : 'Revoked';
              return Card(child: ListTile(
                leading: CircleAvatar(child: Icon(status == 'active' ? Icons.person_outline : Icons.person_off_outlined)),
                title: Text(name.isEmpty ? 'Unnamed account' : name),
                subtitle: Text('${_roleLabel(role)} · $statusLabel${accountActive ? '' : ' · Sign-in account disabled'}'),
                trailing: busy ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2)) : isSelf || status == 'revoked' ? null : PopupMenuButton<String>(
                  tooltip: 'Manage school access',
                  onSelected: (value) => _changeStatus(member, value),
                  itemBuilder: (context) => [
                    if (status == 'active') const PopupMenuItem(value: 'suspended', child: Text('Suspend access')),
                    const PopupMenuItem(value: 'revoked', child: Text('Revoke access')),
                  ],
                ),
              ));
            }),
            const Divider(height: 32),
            Text('School invitations', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 4),
            const Text('Pending codes can be used once. Accepted and revoked invitations remain visible for the audit trail.'),
            const SizedBox(height: 8),
            FutureBuilder<List<Map<String, Object?>>>(
              future: _invitations,
              builder: (context, invitationSnapshot) {
                if (invitationSnapshot.connectionState == ConnectionState.waiting) {
                  return const Padding(
                    padding: EdgeInsets.all(16),
                    child: Center(child: CircularProgressIndicator()),
                  );
                }
                if (invitationSnapshot.hasError) {
                  return const Padding(
                    padding: EdgeInsets.all(12),
                    child: Text('Invitation history could not be loaded. Refresh after checking the school service connection.'),
                  );
                }
                final invitations = invitationSnapshot.data ?? const <Map<String, Object?>>[];
                if (invitations.isEmpty) {
                  return const Padding(
                    padding: EdgeInsets.all(12),
                    child: Text('No invitations have been created.'),
                  );
                }
                return Column(
                  children: invitations.map((invitation) {
                    final id = invitation['id'] as String;
                    final name = (invitation['displayName'] as String).trim();
                    final accepted = invitation['acceptedAt'] != null;
                    final revoked = invitation['revokedAt'] != null;
                    final expiry = DateTime.tryParse('${invitation['expiresAt'] ?? ''}');
                    final expired = !accepted && !revoked && expiry != null && expiry.isBefore(DateTime.now());
                    final status = accepted
                        ? 'Accepted'
                        : revoked
                            ? 'Revoked'
                            : expired
                                ? 'Expired'
                                : 'Pending';
                    final role = invitation['role'] as String;
                    final busy = _busyMemberIds.contains('invitation:$id');
                    return Card(
                      child: ListTile(
                        leading: CircleAvatar(
                          child: Icon(accepted
                              ? Icons.check_circle_outline
                              : revoked || expired
                                  ? Icons.key_off_outlined
                                  : Icons.schedule_outlined),
                        ),
                        title: Text(name.isEmpty ? 'Unnamed invitee' : name),
                        subtitle: Text(
                          '${_roleLabel(role)} · $status'
                          '${expiry == null ? '' : ' · Expires ${expiry.toLocal().toString().substring(0, 16)}'}',
                        ),
                        trailing: busy
                            ? const SizedBox(
                                width: 22,
                                height: 22,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : status != 'Pending'
                                ? null
                                : IconButton(
                                    tooltip: 'Revoke invitation',
                                    onPressed: () => _revokeInvitation(invitation),
                                    icon: const Icon(Icons.block_outlined),
                                  ),
                      ),
                    );
                  }).toList(growable: false),
                );
              },
            ),
          ]);
        },
      ),
    );
  }
}
