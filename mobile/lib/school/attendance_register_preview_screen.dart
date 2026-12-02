// ignore_for_file: deprecated_member_use
import 'package:flutter/material.dart';

/// Fictional, in-memory attendance register preview.
/// No real pupil data is read, saved, or synchronized.
class AttendanceRegisterPreviewScreen extends StatefulWidget {
  const AttendanceRegisterPreviewScreen({super.key});

  @override
  State<AttendanceRegisterPreviewScreen> createState() =>
      _AttendanceRegisterPreviewScreenState();
}

class _AttendanceRegisterPreviewScreenState
    extends State<AttendanceRegisterPreviewScreen> {
  static const _students = <String>[
    'Ama Mensah',
    'Kojo Boateng',
    'Abena Owusu',
    'Yaw Asare',
    'Akosua Osei',
    'Kofi Addo',
    'Esi Appiah',
    'Kwame Antwi',
  ];

  final Map<String, String> _attendance = {
    for (final student in _students) student: 'Present',
  };
  String _filter = 'All';

  int _count(String status) =>
      _attendance.values.where((value) => value == status).length;

  @override
  Widget build(BuildContext context) {
    final visible = _students.where((student) =>
        _filter == 'All' || _attendance[student] == _filter).toList();

    return Scaffold(
      appBar: AppBar(title: const Text('Daily attendance')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            color: const Color(0xFFFFF4D6),
            elevation: 0,
            child: const Padding(
              padding: EdgeInsets.all(14),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.info_outline, color: Color(0xFF785600)),
                  SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'DEMO REGISTER — all pupil names are fictional. Changes are temporary and stay only on this screen.',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            elevation: 0,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('JHS 2 • Sample class',
                      style: TextStyle(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 4),
                  Text('Register date: ${DateTime.now().day}/${DateTime.now().month}/${DateTime.now().year}'),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      _CountChip(label: 'Present', count: _count('Present')),
                      _CountChip(label: 'Absent', count: _count('Absent')),
                      _CountChip(label: 'Late', count: _count('Late')),
                      _CountChip(label: 'Excused', count: _count('Excused')),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'All', label: Text('All')),
              ButtonSegment(value: 'Present', label: Text('Present')),
              ButtonSegment(value: 'Absent', label: Text('Absent')),
              ButtonSegment(value: 'Late', label: Text('Late')),
            ],
            selected: {_filter},
            onSelectionChanged: (selection) =>
                setState(() => _filter = selection.first),
          ),
          const SizedBox(height: 8),
          ...visible.map((student) => Card(
                elevation: 0,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 14, vertical: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(student,
                          style: const TextStyle(
                              fontWeight: FontWeight.w600, fontSize: 16)),
                      const SizedBox(height: 6),
                      DropdownButtonFormField<String>(
                        value: _attendance[student],
                        decoration: const InputDecoration(
                          labelText: 'Attendance status',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        items: const ['Present', 'Absent', 'Late', 'Excused']
                            .map((status) => DropdownMenuItem(
                                value: status, child: Text(status)))
                            .toList(),
                        onChanged: (value) {
                          if (value != null) {
                            setState(() => _attendance[student] = value);
                          }
                        },
                      ),
                    ],
                  ),
                ),
              )),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: () => setState(() {
              for (final student in _students) {
                _attendance[student] = 'Present';
              }
              _filter = 'All';
            }),
            icon: const Icon(Icons.restart_alt),
            label: const Text('Reset sample register'),
          ),
          const SizedBox(height: 8),
          const Text(
            'Real attendance will require teacher sign-in, class permissions, local database storage and an approved school synchronization service.',
            style: TextStyle(color: Colors.black54),
          ),
        ],
      ),
    );
  }
}

class _CountChip extends StatelessWidget {
  const _CountChip({required this.label, required this.count});
  final String label;
  final int count;

  @override
  Widget build(BuildContext context) => Chip(
        label: Text('$label: $count'),
        avatar: const Icon(Icons.circle, size: 10),
      );
}
