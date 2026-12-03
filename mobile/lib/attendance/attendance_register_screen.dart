// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../data/attendance_repository.dart';

/// Student information must come from the signed-in user's authorized cache
/// or the trusted school server. This screen does not create student records.
class AttendanceStudent {
  const AttendanceStudent({
    required this.id,
    required this.displayName,
    this.admissionNumber,
  });

  final String id;
  final String displayName;
  final String? admissionNumber;
}

class AttendanceRegisterScreen extends StatefulWidget {
  const AttendanceRegisterScreen({
    super.key,
    required this.schoolId,
    required this.actorUserId,
    required this.classId,
    required this.className,
    required this.students,
    this.repository,
  });

  final String schoolId;
  final String actorUserId;
  final String classId;
  final String className;
  final List<AttendanceStudent> students;
  final AttendanceRepository? repository;

  @override
  State<AttendanceRegisterScreen> createState() =>
      _AttendanceRegisterScreenState();
}

class _AttendanceRegisterScreenState extends State<AttendanceRegisterScreen> {
  late final AttendanceRepository _repository;
  late DateTime _attendanceDate;
  final Map<String, AttendanceStatus> _statuses = {};
  final Map<String, TextEditingController> _reasons = {};
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _repository = widget.repository ?? AttendanceRepository();
    final now = DateTime.now();
    _attendanceDate = DateTime(now.year, now.month, now.day);
  }

  @override
  void dispose() {
    for (final controller in _reasons.values) {
      controller.dispose();
    }
    super.dispose();
  }

  TextEditingController _reasonController(String studentId) {
    return _reasons.putIfAbsent(studentId, TextEditingController.new);
  }

  Future<void> _chooseDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _attendanceDate,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (picked != null && mounted) {
      setState(() => _attendanceDate = DateTime(picked.year, picked.month, picked.day));
    }
  }

  Future<void> _saveRegister() async {
    if (_statuses.length != widget.students.length || widget.students.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Choose an attendance status for every student first.')),
      );
      return;
    }

    setState(() => _saving = true);
    try {
      final result = await _repository.saveAttendanceBatch(
        schoolId: widget.schoolId,
        actorUserId: widget.actorUserId,
        classId: widget.classId,
        attendanceDate: _attendanceDate,
        entries: widget.students.map((student) {
          return AttendanceEntryInput(
            studentId: student.id,
            status: _statuses[student.id]!,
            reason: _reasonController(student.id).text,
          );
        }).toList(),
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Saved ${result.saved}. Already recorded: ${result.alreadyRecorded}. '
            'New records are stored on this device and waiting to sync.',
          ),
          duration: const Duration(seconds: 5),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not save attendance: $error')),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String _statusLabel(AttendanceStatus status) {
    switch (status) {
      case AttendanceStatus.present:
        return 'Present';
      case AttendanceStatus.absent:
        return 'Absent';
      case AttendanceStatus.late:
        return 'Late';
      case AttendanceStatus.excused:
        return 'Excused';
    }
  }

  @override
  Widget build(BuildContext context) {
    final markedCount = _statuses.length;
    return Scaffold(
      appBar: AppBar(title: const Text('Class attendance')),
      body: Column(
        children: [
          Material(
            color: const Color(0xFFEAF0F7),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(widget.className,
                      style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      const Icon(Icons.calendar_today_outlined, size: 18),
                      const SizedBox(width: 8),
                      Text('${_attendanceDate.day.toString().padLeft(2, '0')}/'
                          '${_attendanceDate.month.toString().padLeft(2, '0')}/'
                          '${_attendanceDate.year}'),
                      const Spacer(),
                      TextButton(
                        onPressed: _saving ? null : _chooseDate,
                        child: const Text('Change date'),
                      ),
                    ],
                  ),
                  Text('$markedCount of ${widget.students.length} students marked'),
                  const SizedBox(height: 8),
                  const Text(
                    'Attendance is saved on this phone first. When you are ready '
                    'and connected, open this class and tap Sync saved attendance '
                    'to send it using internet data.',
                    style: TextStyle(fontSize: 12, color: Colors.black54),
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            child: widget.students.isEmpty
                ? const Center(child: Text('No students are available for this class.'))
                : ListView.separated(
                    padding: const EdgeInsets.all(12),
                    itemCount: widget.students.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (context, index) {
                      final student = widget.students[index];
                      final status = _statuses[student.id];
                      final needsReason = status == AttendanceStatus.absent ||
                          status == AttendanceStatus.excused;
                      return Card(
                        margin: EdgeInsets.zero,
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(student.displayName,
                                  style: const TextStyle(fontWeight: FontWeight.w600)),
                              if (student.admissionNumber != null &&
                                  student.admissionNumber!.isNotEmpty)
                                Text('Admission no. ${student.admissionNumber}',
                                    style: Theme.of(context).textTheme.bodySmall),
                              const SizedBox(height: 8),
                              DropdownButtonFormField<AttendanceStatus>(
                                initialValue: status,
                                decoration: const InputDecoration(
                                  labelText: 'Attendance status',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                                hint: const Text('Select status'),
                                items: AttendanceStatus.values.map((item) {
                                  return DropdownMenuItem(
                                    value: item,
                                    child: Text(_statusLabel(item)),
                                  );
                                }).toList(),
                                onChanged: _saving
                                    ? null
                                    : (value) {
                                        if (value != null) {
                                          setState(() => _statuses[student.id] = value);
                                        }
                                      },
                              ),
                              if (needsReason) ...[
                                const SizedBox(height: 8),
                                TextField(
                                  controller: _reasonController(student.id),
                                  enabled: !_saving,
                                  decoration: InputDecoration(
                                    labelText: status == AttendanceStatus.absent
                                        ? 'Reason for absence (optional)'
                                        : 'Reason for excusal (optional)',
                                    border: const OutlineInputBorder(),
                                    isDense: true,
                                  ),
                                  textCapitalization: TextCapitalization.sentences,
                                ),
                              ],
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _saving || widget.students.isEmpty ||
                          markedCount != widget.students.length
                      ? null
                      : _saveRegister,
                  icon: _saving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.save_outlined),
                  label: Text(_saving ? 'Saving...' : 'Save class register'),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
