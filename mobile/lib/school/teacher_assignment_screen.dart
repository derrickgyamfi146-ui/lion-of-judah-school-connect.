// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../auth/school_api_client.dart';
import '../data/school_cache_repository.dart';

/// Administrator-only interface for assigning active teachers to a class,
/// subject and academic year. Authorization is enforced by the school API.
class TeacherAssignmentScreen extends StatefulWidget {
  const TeacherAssignmentScreen({
    super.key,
    required this.schoolId,
    required this.api,
  });

  final String schoolId;
  final SchoolApiClient api;

  @override
  State<TeacherAssignmentScreen> createState() => _TeacherAssignmentScreenState();
}

class _TeacherAssignmentScreenState extends State<TeacherAssignmentScreen> {
  List<Map<String, Object?>> _teachers = [];
  List<Map<String, Object?>> _years = [];
  List<Map<String, Object?>> _subjects = [];
  List<Map<String, Object?>> _assignments = [];
  List<SchoolClassRecord> _classes = [];
  String? _teacherId;
  String? _yearId;
  String? _classId;
  String? _subjectId;
  bool _loading = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final values = await Future.wait<Object>([
        widget.api.fetchSchoolTeachers(widget.schoolId),
        widget.api.fetchAcademicYears(widget.schoolId),
        widget.api.fetchSchoolClasses(widget.schoolId),
        widget.api.fetchSchoolSubjects(widget.schoolId),
        widget.api.fetchTeachingAssignments(widget.schoolId),
      ]);
      if (!mounted) return;
      final teachers = values[0] as List<Map<String, Object?>>;
      final years = values[1] as List<Map<String, Object?>>;
      final classes = values[2] as List<SchoolClassRecord>;
      final subjects = values[3] as List<Map<String, Object?>>;
      final assignments = values[4] as List<Map<String, Object?>>;
      setState(() {
        _teachers = teachers;
        _years = years;
        _classes = classes;
        _subjects = subjects;
        _assignments = assignments;
        _teacherId = _keepOrFirst(_teacherId, teachers);
        _yearId = _keepOrFirst(_yearId, years);
        _classId = _keepOrFirst(_classId, classes.map((e) => {'id': e.id}).toList());
        _subjectId = _keepOrFirst(_subjectId, subjects);
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error is SchoolApiException
            ? error.message
            : 'Could not load teachers and academic records. Check your connection.';
      });
    }
  }

  String? _keepOrFirst(String? current, List<Map<String, Object?>> rows) {
    if (current != null && rows.any((row) => row['id'] == current)) return current;
    return rows.isEmpty ? null : rows.first['id'] as String?;
  }

  Future<void> _create() async {
    if (_saving || _teacherId == null || _yearId == null ||
        _classId == null || _subjectId == null) return;
    setState(() => _saving = true);
    try {
      await widget.api.createTeachingAssignment(
        schoolId: widget.schoolId,
        staffUserId: _teacherId!,
        classId: _classId!,
        subjectId: _subjectId!,
        academicYearId: _yearId!,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Teacher assignment created.')),
      );
      await _load();
    } catch (error) {
      if (!mounted) return;
      final message = error is SchoolApiException
          ? error.message
          : 'The assignment could not be saved. Check the selected records.';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _setAssignmentStatus(Map<String, Object?> row) async {
    if (_saving) return;
    final assignmentId = row['id'];
    final currentStatus = row['status'] as String? ?? 'active';
    if (assignmentId is! String || assignmentId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('This assignment cannot be updated because its ID is missing.')),
      );
      return;
    }
    final nextStatus = currentStatus == 'active' ? 'inactive' : 'active';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(nextStatus == 'inactive' ? 'Archive assignment?' : 'Reactivate assignment?'),
        content: Text(
          nextStatus == 'inactive'
              ? 'This stops the teacher assignment from being active. Existing attendance and results will be kept.'
              : 'This makes the teacher assignment active again.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(nextStatus == 'inactive' ? 'Archive' : 'Reactivate'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _saving = true);
    try {
      await widget.api.updateTeachingAssignmentStatus(
        schoolId: widget.schoolId,
        assignmentId: assignmentId,
        status: nextStatus,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(nextStatus == 'inactive'
              ? 'Teaching assignment archived. Historical records were kept.'
              : 'Teaching assignment reactivated.'),
        ),
      );
      await _load();
    } catch (error) {
      if (!mounted) return;
      final message = error is SchoolApiException
          ? error.message
          : 'The assignment status could not be changed. Try again.';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _selector({
    required String label,
    required String? value,
    required List<DropdownMenuItem<String>> items,
    required ValueChanged<String?> onChanged,
  }) =>
      DropdownButtonFormField<String>(
        initialValue: value,
        isExpanded: true,
        decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
        items: items,
        onChanged: _saving ? null : onChanged,
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Teacher assignments'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_error!, textAlign: TextAlign.center),
                        const SizedBox(height: 12),
                        FilledButton(onPressed: _load, child: const Text('Retry')),
                      ],
                    ),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    const Text(
                      'Assign each teacher to the classes and subjects they teach. '
                      'Only active teachers and records from this school are listed.',
                    ),
                    const SizedBox(height: 16),
                    if (_teachers.isEmpty || _years.isEmpty || _classes.isEmpty || _subjects.isEmpty)
                      const Card(
                        child: Padding(
                          padding: EdgeInsets.all(16),
                          child: Text('Add an active teacher, academic year, class and subject before creating an assignment.'),
                        ),
                      )
                    else ...[
                      _selector(
                        label: 'Teacher',
                        value: _teacherId,
                        items: _teachers.map((row) => DropdownMenuItem(
                          value: row['id'] as String,
                          child: Text('${row['displayName']} • ${row['staffNumber']}'),
                        )).toList(),
                        onChanged: (value) => setState(() => _teacherId = value),
                      ),
                      const SizedBox(height: 12),
                      _selector(
                        label: 'Academic year',
                        value: _yearId,
                        items: _years.map((row) => DropdownMenuItem(
                          value: row['id'] as String,
                          child: Text(row['name'] as String? ?? 'Academic year'),
                        )).toList(),
                        onChanged: (value) => setState(() => _yearId = value),
                      ),
                      const SizedBox(height: 12),
                      _selector(
                        label: 'Class',
                        value: _classId,
                        items: _classes.map((row) => DropdownMenuItem(
                          value: row.id,
                          child: Text(row.streamName == null || row.streamName!.isEmpty
                              ? row.name : '${row.name} • ${row.streamName}'),
                        )).toList(),
                        onChanged: (value) => setState(() => _classId = value),
                      ),
                      const SizedBox(height: 12),
                      _selector(
                        label: 'Subject',
                        value: _subjectId,
                        items: _subjects.map((row) => DropdownMenuItem(
                          value: row['id'] as String,
                          child: Text('${row['name']} (${row['code']})'),
                        )).toList(),
                        onChanged: (value) => setState(() => _subjectId = value),
                      ),
                      const SizedBox(height: 12),
                      FilledButton.icon(
                        onPressed: _saving ? null : _create,
                        icon: const Icon(Icons.person_add_alt_1),
                        label: const Text('Assign teacher'),
                      ),
                    ],
                    if (_saving) const LinearProgressIndicator(),
                    const SizedBox(height: 24),
                    Text('Current assignments (${_assignments.length})',
                        style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height: 8),
                    if (_assignments.isEmpty)
                      const Text('No teaching assignments have been created yet.')
                    else
                      ..._assignments.map((row) => Card(
                        child: ListTile(
                          leading: const CircleAvatar(child: Icon(Icons.assignment_ind_outlined)),
                          title: Text('${row['className']} • ${row['subjectName']}'),
                          subtitle: Text('${row['academicYearName']} • ${row['staffUserId']}'),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(row['status'] as String? ?? ''),
                              IconButton(
                                tooltip: row['status'] == 'active'
                                    ? 'Archive assignment'
                                    : 'Reactivate assignment',
                                onPressed: _saving || _loading
                                    ? null
                                    : () => _setAssignmentStatus(row),
                                icon: Icon(row['status'] == 'active'
                                    ? Icons.archive_outlined
                                    : Icons.restore_outlined),
                              ),
                            ],
                          ),
                        ),
                      )),
                    const SizedBox(height: 12),
                    const Text(
                      'A duplicate assignment is rejected by the server. '
                      'Teachers can see only their own assignments.',
                      style: TextStyle(fontSize: 12),
                    ),
                  ],
                ),
    );
  }
}
