// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../auth/school_api_client.dart';
import 'guardian_contact_screen.dart';

/// School-administrator tools for creating and reviewing guardian-child links.
/// Choices are loaded from the authenticated school's existing records.
class GuardianLinkManagementScreen extends StatefulWidget {
  const GuardianLinkManagementScreen({
    super.key,
    required this.schoolId,
    required this.api,
  });

  final String schoolId;
  final SchoolApiClient api;

  @override
  State<GuardianLinkManagementScreen> createState() =>
      _GuardianLinkManagementScreenState();
}

class _GuardianLinkManagementScreenState
    extends State<GuardianLinkManagementScreen> {
  late Future<_GuardianOptions> _options;
  late Future<List<Map<String, Object?>>> _pending;
  late Future<List<Map<String, Object?>>> _parentRequests;
  String? _selectedGuardianId;
  String? _selectedStudentId;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<_GuardianOptions> _loadOptions() async {
    final guardians = await widget.api.fetchGuardianDirectory(widget.schoolId);
    final students = <Map<String, Object?>>[];
    String? cursor;
    do {
      final page = await widget.api.fetchStudentsPage(
        schoolId: widget.schoolId,
        cursor: cursor,
        limit: 100,
      );
      students.addAll(page.students.map((student) => <String, Object?>{
        'id': student.id,
        'displayName': student.displayName,
        'admissionNumber': student.admissionNumber,
      }));
      cursor = page.nextCursor;
    } while (cursor != null);
    return _GuardianOptions(guardians: guardians, students: students);
  }

  void _load() {
    _options = _loadOptions();
    _pending = widget.api.fetchPendingGuardianLinks(widget.schoolId);
    _parentRequests = widget.api.fetchGuardianLinkRequests(widget.schoolId);
    _selectedGuardianId = null;
    _selectedStudentId = null;
  }

  Future<void> _refresh() async {
    setState(_load);
    await Future.wait([_options, _pending, _parentRequests]);
  }

  Future<void> _createLink() async {
    final guardianId = _selectedGuardianId;
    final studentId = _selectedStudentId;
    if (guardianId == null || studentId == null || _busy) return;
    final guardian = (await _options).guardians
        .firstWhere((item) => item['id'] == guardianId);
    final student = (await _options).students
        .firstWhere((item) => item['id'] == studentId);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Create guardian link?'),
        content: Text(
          'Guardian: ${guardian['displayName']}\n'
          'Student: ${student['displayName']} (${student['admissionNumber']})\n\n'
          'The link will remain pending until an administrator verifies it.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Create pending link'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await widget.api.createGuardianLink(
        schoolId: widget.schoolId,
        guardianUserId: guardianId,
        studentId: studentId,
      );
      if (!mounted) return;
      setState(() {
        _pending = widget.api.fetchPendingGuardianLinks(widget.schoolId);
        _selectedGuardianId = null;
        _selectedStudentId = null;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Pending guardian link created.')),
      );
    } catch (error) {
      if (!mounted) return;
      final message = error is SchoolApiException
          ? error.message
          : 'The guardian link could not be created. Please try again.';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _decide(Map<String, Object?> item, String decision) async {
    final linkId = item['linkId'] as String;
    final guardianId = item['guardianUserId'] as String;
    final studentId = item['studentId'] as String;
    final approved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(decision == 'verified' ? 'Verify guardian link?' : 'Reject guardian link?'),
        content: Text(
          'Guardian ID: $guardianId\nStudent ID: $studentId\n\n'
          'Only continue after checking these IDs against the school’s official records.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(decision == 'verified' ? 'Verify' : 'Reject'),
          ),
        ],
      ),
    );
    if (approved != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await widget.api.decideGuardianLink(
        schoolId: widget.schoolId,
        linkId: linkId,
        decision: decision,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(decision == 'verified' ? 'Guardian link verified.' : 'Guardian link rejected.')),
      );
      setState(() => _pending = widget.api.fetchPendingGuardianLinks(widget.schoolId));
    } catch (error) {
      if (!mounted) return;
      final message = error is SchoolApiException
          ? error.message
          : 'The request could not be updated. Please try again.';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _decideParentRequest(
    Map<String, Object?> item,
    String decision,
  ) async {
    final requestId = item['requestId'] as String;
    final approved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(decision == 'verified'
            ? 'Approve parent request?'
            : 'Reject parent request?'),
        content: Text(
          'Parent: ${item['guardianName'] ?? 'Guardian account'}\n'
          'Child: ${item['learnerName']}\n'
          'Admission number: ${item['admissionNumber']}\n\n'
          'Only approve if the child’s name and admission number match the school’s official records and the parent-child relationship has been checked.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(decision == 'verified' ? 'Approve link' : 'Reject request'),
          ),
        ],
      ),
    );
    if (approved != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await widget.api.decideGuardianLinkRequest(
        schoolId: widget.schoolId,
        requestId: requestId,
        decision: decision,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(decision == 'verified'
              ? 'Parent-child link approved.'
              : 'Parent request rejected.'),
        ),
      );
      setState(() {
        _parentRequests = widget.api.fetchGuardianLinkRequests(widget.schoolId);
        if (decision == 'verified') {
          _pending = widget.api.fetchPendingGuardianLinks(widget.schoolId);
        }
      });
    } catch (error) {
      if (!mounted) return;
      final message = error is SchoolApiException
          ? error.message
          : 'The parent request could not be updated. Please try again.';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Guardian verification'),
        actions: [
          IconButton(
            tooltip: 'Parent contact inbox',
            icon: const Icon(Icons.mark_email_unread_outlined),
            onPressed: () => Navigator.of(context).push<void>(
              MaterialPageRoute(
                builder: (_) => SchoolContactInboxScreen(
                  schoolId: widget.schoolId,
                  api: widget.api,
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: 'Refresh requests',
            onPressed: _busy ? null : () => _refresh(),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('Create a guardian link', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 6),
          const Text('Choose an existing guardian account and an existing learner from this school. New links remain pending until verified.'),
          const SizedBox(height: 12),
          FutureBuilder<_GuardianOptions>(
            future: _options,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Padding(
                  padding: EdgeInsets.all(20),
                  child: Center(child: CircularProgressIndicator()),
                );
              }
              if (snapshot.hasError) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(snapshot.error is SchoolApiException
                        ? (snapshot.error as SchoolApiException).message
                        : 'Could not load guardian and student choices.'),
                    TextButton(onPressed: _refresh, child: const Text('Try again')),
                  ],
                );
              }
              final options = snapshot.data!;
              if (options.guardians.isEmpty || options.students.isEmpty) {
                return Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(options.guardians.isEmpty
                        ? 'No active guardian accounts are registered in this school yet.'
                        : 'No student records are available in this school yet.'),
                  ),
                );
              }
              return Column(
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: _selectedGuardianId,
                    decoration: const InputDecoration(labelText: 'Guardian account'),
                    items: options.guardians.map((guardian) => DropdownMenuItem<String>(
                      value: guardian['id'] as String,
                      child: Text(guardian['displayName'] as String, overflow: TextOverflow.ellipsis),
                    )).toList(),
                    onChanged: _busy ? null : (value) => setState(() => _selectedGuardianId = value),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: _selectedStudentId,
                    decoration: const InputDecoration(labelText: 'Student'),
                    items: options.students.map((student) => DropdownMenuItem<String>(
                      value: student['id'] as String,
                      child: Text('${student['displayName']} — ${student['admissionNumber']}', overflow: TextOverflow.ellipsis),
                    )).toList(),
                    onChanged: _busy ? null : (value) => setState(() => _selectedStudentId = value),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: _busy || _selectedGuardianId == null || _selectedStudentId == null
                          ? null
                          : _createLink,
                      icon: const Icon(Icons.link),
                      label: const Text('Create pending link'),
                    ),
                  ),
                ],
              );
            },
          ),
          const Divider(height: 32),
          Text('Parent requests', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 8),
          FutureBuilder<List<Map<String, Object?>>>(
            future: _parentRequests,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snapshot.hasError) {
                return const Padding(
                  padding: EdgeInsets.all(12),
                  child: Text('Could not load parent child-link requests. Try refreshing.'),
                );
              }
              final requests = snapshot.data ?? const <Map<String, Object?>>[];
              if (requests.isEmpty) {
                return const Padding(
                  padding: EdgeInsets.all(12),
                  child: Text('There are no parent-submitted requests waiting for review.'),
                );
              }
              return Column(
                children: requests.map((item) => Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item['guardianName'] is String && (item['guardianName'] as String).isNotEmpty
                              ? item['guardianName'] as String
                              : 'Guardian account',
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 6),
                        Text('Child: ${item['learnerName']}'),
                        Text('Admission number: ${item['admissionNumber']}'),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          children: [
                            OutlinedButton(
                              onPressed: _busy ? null : () => _decideParentRequest(item, 'rejected'),
                              child: const Text('Reject'),
                            ),
                            FilledButton(
                              onPressed: _busy ? null : () => _decideParentRequest(item, 'verified'),
                              child: const Text('Approve link'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                )).toList(),
              );
            },
          ),
          const Divider(height: 32),
          Text('Pending requests', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 8),
          FutureBuilder<List<Map<String, Object?>>>(
            future: _pending,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snapshot.hasError) {
                final message = snapshot.error is SchoolApiException
                    ? (snapshot.error as SchoolApiException).message
                    : 'Could not load guardian requests. Check your connection and try again.';
                return Column(
                  children: [
                    Text(message),
                    OutlinedButton(onPressed: _refresh, child: const Text('Try again')),
                  ],
                );
              }
              final items = snapshot.data ?? const <Map<String, Object?>>[];
              if (items.isEmpty) {
                return const Padding(
                  padding: EdgeInsets.all(12),
                  child: Text('There are no pending guardian requests.'),
                );
              }
              return Column(
                children: items.map((item) => Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Pending request', style: TextStyle(fontWeight: FontWeight.bold)),
                        const SizedBox(height: 8),
                        SelectableText('Guardian ID: ${item['guardianUserId']}'),
                        SelectableText('Student ID: ${item['studentId']}'),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 8,
                          children: [
                            OutlinedButton(
                              onPressed: _busy ? null : () => _decide(item, 'rejected'),
                              child: const Text('Reject'),
                            ),
                            FilledButton(
                              onPressed: _busy ? null : () => _decide(item, 'verified'),
                              child: const Text('Verify'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                )).toList(),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _GuardianOptions {
  const _GuardianOptions({required this.guardians, required this.students});
  final List<Map<String, Object?>> guardians;
  final List<Map<String, Object?>> students;
}
