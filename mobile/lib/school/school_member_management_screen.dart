import 'package:flutter/material_ui.dart';

import '../auth/school_api_client.dart';

/// Administrator-only membership management. The API remains the authority
/// for every operation and the directory is deliberately not cached offline.
class SchoolMemberManagementScreen extends StatefulWidget {
  const SchoolMemberManagementScreen({
    super.key,
    required this.schoolId,
    required this.currentUserId,
    required this.api,
  });

  final String schoolId;
  final String currentUserId;
  final SchoolApiClient api;

  @override
  State<SchoolMemberManagementScreen> createState() =>
      _SchoolMemberManagementScreenState();
}

class _SchoolMemberManagementScreenState
    extends State<SchoolMemberManagementScreen> {
  late Future<List<Map<String, Object?>>> _members;
  final Set<String> _busyMemberIds = <String>{};

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    _members = widget.api.fetchSchoolMembers(widget.schoolId);
  }

  Future<void> _changeStatus(
    Map<String, Object?> member,
    String status,
  ) async {
    final id = member['id'] as String;
    final name = (member['displayName'] as String).trim();
    final action = status == 'suspended' ? 'suspend' : 'revoke';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('${status == 'suspended' ? 'Suspend' : 'Revoke'} school access?'),
        content: Text(
          'This will $action access for ${name.isEmpty ? 'this account' : name} in this school. '
          'It will not delete the account or its school records. '
          '${status == 'revoked' ? 'Revocation cannot be undone from this screen.' : 'An administrator can review the account later.'}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(status == 'suspended' ? 'Suspend access' : 'Revoke access'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _busyMemberIds.add(id));
    try {
      await widget.api.updateSchoolMemberStatus(
        schoolId: widget.schoolId,
        memberUserId: id,
        status: status,
      );
      if (!mounted) return;
      setState(_reload);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('School access $status.')),
      );
    } on SchoolApiException catch (error) {
      if (!mounted) return;
      final message = error.code == 'LAST_ACTIVE_SCHOOL_ADMIN'
          ? 'The last active school administrator cannot be suspended or revoked.'
          : error.code == 'SCHOOL_MEMBER_ALREADY_REVOKED'
              ? 'This membership has already been revoked.'
              : error.message;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(message)),
      );
      setState(_reload);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not update school access. Check the connection and try again.')),
      );
    } finally {
      if (mounted) setState(() => _busyMemberIds.remove(id));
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
            tooltip: 'Refresh accounts',
            onPressed: () => setState(_reload),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: FutureBuilder<List<Map<String, Object?>>>(
        future: _members,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.cloud_off_outlined, size: 40),
                    const SizedBox(height: 12),
                    const Text('School accounts could not be loaded.'),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      onPressed: () => setState(_reload),
                      icon: const Icon(Icons.refresh),
                      label: const Text('Try again'),
                    ),
                  ],
                ),
              ),
            );
          }
          final members = snapshot.data ?? const <Map<String, Object?>>[];
          if (members.isEmpty) {
            return const Center(child: Text('No school accounts have been provisioned yet.'));
          }
          return ListView(
            padding: const EdgeInsets.all(12),
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(4, 4, 4, 12),
                child: Text(
                  'Only school administrators can manage access. Changes apply to this school only.',
                ),
              ),
              ...members.map((member) {
                final id = member['id'] as String;
                final name = (member['displayName'] as String).trim();
                final role = member['role'] as String;
                final status = member['status'] as String;
                final accountActive = member['accountActive'] as bool;
                final isSelf = id == widget.currentUserId;
                final busy = _busyMemberIds.contains(id);
                final statusLabel = status == 'active'
                    ? 'Active'
                    : status == 'suspended'
                        ? 'Suspended'
                        : 'Revoked';
                return Card(
                  child: ListTile(
                    leading: CircleAvatar(
                      child: Icon(status == 'active'
                          ? Icons.person_outline
                          : Icons.person_off_outlined),
                    ),
                    title: Text(name.isEmpty ? 'Unnamed account' : name),
                    subtitle: Text(
                      '${_roleLabel(role)} · $statusLabel'
                      '${accountActive ? '' : ' · Sign-in account disabled'}',
                    ),
                    trailing: busy
                        ? const SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : isSelf || status == 'revoked'
                            ? null
                            : PopupMenuButton<String>(
                                tooltip: 'Manage school access',
                                onSelected: (value) => _changeStatus(member, value),
                                itemBuilder: (context) => [
                                  if (status == 'active')
                                    const PopupMenuItem(
                                      value: 'suspended',
                                      child: Text('Suspend access'),
                                    ),
                                  const PopupMenuItem(
                                    value: 'revoked',
                                    child: Text('Revoke access'),
                                  ),
                                ],
                              ),
                  ),
                );
              }),
            ],
          );
        },
      ),
    );
  }
}
