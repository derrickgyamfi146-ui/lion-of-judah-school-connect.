// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../auth/school_api_client.dart';

/// Administrator staff overview. Employment status changes are confirmed and
/// audited by the API; school membership and sign-in access remain separate.
class StaffDirectoryScreen extends StatefulWidget {
  const StaffDirectoryScreen({
    super.key,
    required this.schoolId,
    required this.api,
  });

  final String schoolId;
  final SchoolApiClient api;

  @override
  State<StaffDirectoryScreen> createState() => _StaffDirectoryScreenState();
}

class _StaffDirectoryScreenState extends State<StaffDirectoryScreen> {
  late Future<List<Map<String, Object?>>> _staff;
  final Set<String> _savingStaffIds = <String>{};

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    _staff = widget.api.fetchSchoolStaff(widget.schoolId);
  }

  String _roleLabel(Object? role) => switch (role) {
        'teacher' => 'Teacher',
        'staff' => 'Other staff',
        _ => 'School staff',
      };

  String _employmentLabel(Object? status) => switch (status) {
        'active' => 'Active',
        'suspended' => 'Suspended',
        'left' => 'Left',
        _ => 'Not recorded',
      };

  String _membershipLabel(Object? status) => switch (status) {
        'active' => 'Active',
        'suspended' => 'Suspended',
        'revoked' => 'Revoked',
        _ => 'Not recorded',
      };

  Future<void> _changeEmploymentStatus(
    Map<String, Object?> member,
    String nextStatus,
  ) async {
    final staffUserId = member['id'];
    if (staffUserId is! String || staffUserId.isEmpty) return;

    final name = (member['displayName'] as String? ?? '').trim();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Change employment status?'),
        content: Text(
          'Change ${name.isEmpty ? 'this staff member' : name} to '
          '${_employmentLabel(nextStatus)}? This changes employment records only. '
          'It does not suspend or revoke school access or change sign-in access.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Confirm change'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _savingStaffIds.add(staffUserId));
    try {
      await widget.api.updateSchoolStaffEmploymentStatus(
        schoolId: widget.schoolId,
        staffUserId: staffUserId,
        status: nextStatus,
      );
      if (!mounted) return;
      setState(_reload);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Employment status updated. School access and sign-in were not changed.',
          ),
        ),
      );
    } on SchoolApiException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.message)),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not update employment status. Try again.')),
      );
    } finally {
      if (mounted) {
        setState(() => _savingStaffIds.remove(staffUserId));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Staff directory'),
        actions: [
          IconButton(
            tooltip: 'Refresh staff directory',
            onPressed: () => setState(_reload),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: FutureBuilder<List<Map<String, Object?>>>(
        future: _staff,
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
                    const Text('Staff directory could not be loaded.'),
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

          final staff = snapshot.data ?? const <Map<String, Object?>>[];
          if (staff.isEmpty) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text('No staff records have been added yet.'),
              ),
            );
          }

          return ListView(
            padding: const EdgeInsets.all(12),
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(4, 4, 4, 12),
                child: Text(
                  'This list includes teaching and non-teaching staff. '
                  'Employment status is separate from school access and sign-in. '
                  'Changing employment does not sign anyone out.',
                ),
              ),
              ...staff.map((member) {
                final name = (member['displayName'] as String? ?? '').trim();
                final staffUserId = member['id'] as String?;
                final staffNumber = member['staffNumber'] as String? ?? '';
                final employmentStatus =
                    member['employmentStatus'] as String? ?? '';
                final accountActive = member['accountActive'] == true;
                final accountLabel = accountActive
                    ? 'Sign-in enabled'
                    : 'Sign-in disabled';
                final staffNumberLabel = staffNumber.isEmpty
                    ? 'Staff number not recorded'
                    : 'Staff no. $staffNumber';
                final isSaving = staffUserId != null &&
                    _savingStaffIds.contains(staffUserId);
                return Card(
                  child: ListTile(
                    leading: CircleAvatar(
                      child: Icon(member['role'] == 'teacher'
                          ? Icons.menu_book_outlined
                          : Icons.badge_outlined),
                    ),
                    title: Text(name.isEmpty ? 'Unnamed staff member' : name),
                    subtitle: Text(
                      '${_roleLabel(member['role'])} · $staffNumberLabel\n'
                      'Employment: ${_employmentLabel(employmentStatus)} · '
                      'School access: ${_membershipLabel(member['membershipStatus'])} · '
                      '$accountLabel',
                    ),
                    isThreeLine: true,
                    trailing: isSaving
                        ? const SizedBox(
                            width: 24,
                            height: 24,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : PopupMenuButton<String>(
                            tooltip: 'Change employment status',
                            enabled: staffUserId != null,
                            onSelected: (status) =>
                                _changeEmploymentStatus(member, status),
                            itemBuilder: (_) => [
                              if (employmentStatus != 'active')
                                const PopupMenuItem(
                                  value: 'active',
                                  child: Text('Set employment to active'),
                                ),
                              if (employmentStatus != 'suspended')
                                const PopupMenuItem(
                                  value: 'suspended',
                                  child: Text('Suspend employment'),
                                ),
                              if (employmentStatus != 'left')
                                const PopupMenuItem(
                                  value: 'left',
                                  child: Text('Mark employment as left'),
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
