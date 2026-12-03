// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../auth/school_api_client.dart';

/// Read-only staff overview. Employment and school-access changes must use
/// separately authorized, audited administration workflows.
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
                  'This read-only list includes teaching and non-teaching staff. '
                  'Employment status and school access are shown separately.',
                ),
              ),
              ...staff.map((member) {
                final name = (member['displayName'] as String? ?? '').trim();
                final staffNumber = member['staffNumber'] as String? ?? '';
                final accountActive = member['accountActive'] == true;
                final accountLabel = accountActive
                    ? 'Sign-in enabled'
                    : 'Sign-in disabled';
                final staffNumberLabel = staffNumber.isEmpty
                    ? 'Staff number not recorded'
                    : 'Staff no. $staffNumber';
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
                      'Employment: ${_employmentLabel(member['employmentStatus'])} · '
                      'School access: ${_membershipLabel(member['membershipStatus'])} · '
                      '$accountLabel',
                    ),
                    isThreeLine: true,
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
