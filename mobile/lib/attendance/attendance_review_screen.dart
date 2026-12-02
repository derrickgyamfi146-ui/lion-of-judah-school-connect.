// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../data/attendance_repository.dart';

/// Reviews local attendance drafts. Names are supplied by the caller from
/// the signed-in user's authorized student cache.
class AttendanceReviewScreen extends StatefulWidget {
  const AttendanceReviewScreen({
    super.key,
    required this.schoolId,
    required this.actorUserId,
    required this.classId,
    required this.className,
    required this.attendanceDate,
    required this.studentNames,
    this.repository,
  });

  final String schoolId;
  final String actorUserId;
  final String classId;
  final String className;
  final DateTime attendanceDate;
  final Map<String, String> studentNames;
  final AttendanceRepository? repository;

  @override
  State<AttendanceReviewScreen> createState() =>
      _AttendanceReviewScreenState();
}

class _AttendanceReviewScreenState extends State<AttendanceReviewScreen> {
  late final AttendanceRepository _repository;
  late DateTime _selectedDate;
  late Future<List<AttendanceDraftRecord>> _records;

  @override
  void initState() {
    super.initState();
    _repository = widget.repository ?? AttendanceRepository();
    _selectedDate = _dateOnly(widget.attendanceDate);
    _reload();
  }

  DateTime _dateOnly(DateTime date) =>
      DateTime(date.year, date.month, date.day);

  void _reload() {
    _records = _repository.attendanceForDate(
      schoolId: widget.schoolId,
      actorUserId: widget.actorUserId,
      classId: widget.classId,
      attendanceDate: _selectedDate,
    );
  }

  Future<void> _chooseDate() async {
    final today = _dateOnly(DateTime.now());
    final selected = await showDatePicker(
      context: context,
      initialDate: _selectedDate.isAfter(today) ? today : _selectedDate,
      firstDate: DateTime(2000),
      lastDate: today,
      helpText: 'Choose attendance date',
    );
    if (selected == null || !mounted) return;
    setState(() {
      _selectedDate = _dateOnly(selected);
      _reload();
    });
  }

  String _label(AttendanceStatus status) {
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

  Future<void> _edit(AttendanceDraftRecord record) async {
    var selectedStatus = record.status;
    final reasonController = TextEditingController(text: record.reason ?? '');
    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Correct attendance'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              DropdownButton<AttendanceStatus>(
                isExpanded: true,
                value: selectedStatus,
                items: AttendanceStatus.values
                    .map((status) => DropdownMenuItem(
                          value: status,
                          child: Text(_label(status)),
                        ))
                    .toList(),
                onChanged: (value) {
                  if (value != null) {
                    setDialogState(() => selectedStatus = value);
                  }
                },
              ),
              const SizedBox(height: 12),
              TextField(
                controller: reasonController,
                decoration: const InputDecoration(
                  labelText: 'Reason (optional)',
                  border: OutlineInputBorder(),
                ),
                textCapitalization: TextCapitalization.sentences,
              ),
              const SizedBox(height: 8),
              const Text(
                'Only records that have not synced can be corrected here.',
                style: TextStyle(fontSize: 12),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Save correction'),
            ),
          ],
        ),
      ),
    );

    if (result == true) {
      try {
        final updated = await _repository.updatePendingDraft(
          schoolId: widget.schoolId,
          actorUserId: widget.actorUserId,
          attendanceId: record.id,
          status: selectedStatus,
          reason: reasonController.text,
        );
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(updated
                ? 'Correction saved on this device.'
                : 'This record is no longer editable offline.'),
          ),
        );
        setState(_reload);
      } catch (error) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not correct record: $error')),
        );
      }
    }
    reasonController.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final date = _selectedDate;
    final dateLabel = '${date.day.toString().padLeft(2, '0')}/'
        '${date.month.toString().padLeft(2, '0')}/${date.year}';
    return Scaffold(
      appBar: AppBar(
        title: const Text('Saved attendance'),
        actions: [
          IconButton(
            tooltip: 'Choose attendance date',
            onPressed: _chooseDate,
            icon: const Icon(Icons.calendar_month_outlined),
          ),
          IconButton(
            tooltip: 'Refresh',
            onPressed: () => setState(_reload),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(widget.className,
                    style: Theme.of(context).textTheme.titleLarge),
                Row(
                  children: [
                    Expanded(child: Text('Attendance date: $dateLabel')),
                    TextButton.icon(
                      onPressed: _chooseDate,
                      icon: const Icon(Icons.calendar_today, size: 18),
                      label: const Text('Change date'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                const Text(
                  'Pending records are stored on this device. Synced records '
                  'are read-only here; corrections to those need school-server approval.',
                  style: TextStyle(fontSize: 12, color: Colors.black54),
                ),
              ],
            ),
          ),
          Expanded(
            child: FutureBuilder<List<AttendanceDraftRecord>>(
              future: _records,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snapshot.hasError) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text('Could not load saved attendance: ${snapshot.error}'),
                    ),
                  );
                }
                final records = snapshot.data ?? const <AttendanceDraftRecord>[];
                if (records.isEmpty) {
                  return const Center(
                    child: Text('No attendance has been saved for this class and date.'),
                  );
                }
                return ListView.separated(
                  padding: const EdgeInsets.all(12),
                  itemCount: records.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 6),
                  itemBuilder: (context, index) {
                    final record = records[index];
                    final name = widget.studentNames[record.studentId] ??
                        'Student ${record.studentId}';
                    return Card(
                      child: ListTile(
                        title: Text(name),
                        subtitle: Text(
                          '${_label(record.status)} • ${record.syncState}'
                          '${record.reason == null || record.reason!.isEmpty ? '' : '\\n${record.reason}'}',
                        ),
                        isThreeLine: record.reason != null && record.reason!.isNotEmpty,
                        trailing: record.canEditLocally
                            ? IconButton(
                                tooltip: 'Correct attendance',
                                onPressed: () => _edit(record),
                                icon: const Icon(Icons.edit_outlined),
                              )
                            : const Icon(Icons.lock_outline, size: 20),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
