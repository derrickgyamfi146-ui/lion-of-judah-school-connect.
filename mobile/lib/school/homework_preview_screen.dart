// ignore_for_file: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../data/local_database.dart';

/// Clearly fictional homework examples stored only on this device.
class HomeworkPreviewScreen extends StatefulWidget {
  const HomeworkPreviewScreen({super.key});

  @override
  State<HomeworkPreviewScreen> createState() => _HomeworkPreviewScreenState();
}

class _HomeworkPreviewScreenState extends State<HomeworkPreviewScreen> {
  static const _uuid = Uuid();
  List<Map<String, Object?>> _assignments = [];
  bool _loading = true;
  String _filter = 'All';

  Future<void> _load() async {
    try {
      final db = await LocalDatabase.instance.database;
      final count = Sqflite.firstIntValue(await db.rawQuery(
        'SELECT COUNT(*) FROM preview_homework_assignments',
      )) ?? 0;
      if (count == 0) {
        final now = DateTime.now().toUtc().toIso8601String();
        await db.insert('preview_homework_assignments', {
          'id': _uuid.v4(),
          'title': 'Write a short composition',
          'subject': 'English Language',
          'school_class': 'JHS 1',
          'due_date': DateTime.now().add(const Duration(days: 3)).toIso8601String(),
          'instructions': 'Write about your favourite school subject.',
          'is_done': 0,
          'created_at': now,
        });
        await db.insert('preview_homework_assignments', {
          'id': _uuid.v4(),
          'title': 'Practise fractions',
          'subject': 'Mathematics',
          'school_class': 'JHS 1',
          'due_date': DateTime.now().add(const Duration(days: 5)).toIso8601String(),
          'instructions': 'Complete five practice questions in your exercise book.',
          'is_done': 0,
          'created_at': now,
        });
      }
      final rows = await db.query('preview_homework_assignments',
          orderBy: 'due_date ASC, created_at DESC');
      if (mounted) setState(() { _assignments = rows; _loading = false; });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not load saved homework preview.')),
      );
    }
  }

  @override
  void initState() { super.initState(); _load(); }

  Future<void> _addAssignment() async {
    final title = TextEditingController();
    final subject = TextEditingController();
    final instructions = TextEditingController();
    var schoolClass = 'JHS 1';
    var due = DateTime.now().add(const Duration(days: 7));
    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, refresh) => AlertDialog(
          title: const Text('Add homework preview'),
          content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: title, decoration: const InputDecoration(labelText: 'Assignment title')),
            TextField(controller: subject, decoration: const InputDecoration(labelText: 'Subject')),
            DropdownButtonFormField<String>(
              initialValue: schoolClass,
              decoration: const InputDecoration(labelText: 'Class'),
              items: ['JHS 1', 'JHS 2', 'JHS 3'].map((v) => DropdownMenuItem(value: v, child: Text(v))).toList(),
              onChanged: (v) => refresh(() => schoolClass = v ?? schoolClass),
            ),
            TextField(controller: instructions, maxLines: 3,
                decoration: const InputDecoration(labelText: 'Instructions')),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              icon: const Icon(Icons.calendar_today),
              label: Text('Due: ${due.day}/${due.month}/${due.year}'),
              onPressed: () async {
                final picked = await showDatePicker(context: dialogContext,
                    initialDate: due, firstDate: DateTime.now().subtract(const Duration(days: 1)),
                    lastDate: DateTime(2035));
                if (picked != null) refresh(() => due = picked);
              },
            ),
          ])),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
            FilledButton(onPressed: () {
              if (title.text.trim().isEmpty || subject.text.trim().isEmpty) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Enter an assignment title and subject.')),
                );
                return;
              }
              Navigator.pop(dialogContext, true);
            }, child: const Text('Save preview')),
          ],
        ),
      ),
    );
    if (result == true && mounted) {
      final db = await LocalDatabase.instance.database;
      await db.insert('preview_homework_assignments', {
        'id': _uuid.v4(), 'title': title.text.trim(), 'subject': subject.text.trim(),
        'school_class': schoolClass, 'due_date': due.toIso8601String(),
        'instructions': instructions.text.trim(), 'is_done': 0,
        'created_at': DateTime.now().toUtc().toIso8601String(),
      });
      await _load();
    }
    title.dispose(); subject.dispose(); instructions.dispose();
  }

  Future<void> _toggle(Map<String, Object?> item) async {
    final db = await LocalDatabase.instance.database;
    await db.update('preview_homework_assignments',
      {'is_done': (item['is_done'] as int) == 1 ? 0 : 1},
      where: 'id = ?', whereArgs: [item['id']]);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final visible = _assignments.where((item) =>
      _filter == 'All' || (_filter == 'Completed' ? item['is_done'] == 1 : item['is_done'] == 0)
    ).toList();
    return Scaffold(
      appBar: AppBar(title: const Text('Homework')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _addAssignment, icon: const Icon(Icons.add), label: const Text('Add homework'),
      ),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Card(child: Padding(padding: const EdgeInsets.all(14), child: Row(
          crossAxisAlignment: CrossAxisAlignment.start, children: const [
            Icon(Icons.info_outline), SizedBox(width: 10),
            Expanded(child: Text('Device-only preview. These fictional assignments are not sent to teachers, parents or the school.')),
          ],
        ))),
        const SizedBox(height: 12),
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'All', label: Text('All')),
            ButtonSegment(value: 'Pending', label: Text('Pending')),
            ButtonSegment(value: 'Completed', label: Text('Completed')),
          ],
          selected: {_filter},
          onSelectionChanged: (value) => setState(() => _filter = value.first),
        ),
        const SizedBox(height: 12),
        if (_loading) const Center(child: CircularProgressIndicator())
        else if (visible.isEmpty) const Padding(
          padding: EdgeInsets.all(24), child: Center(child: Text('No homework in this view yet.')),
        )
        else ...visible.map((item) {
          final done = item['is_done'] == 1;
          final due = DateTime.parse(item['due_date']! as String);
          return Card(child: CheckboxListTile(
            value: done,
            onChanged: (_) => _toggle(item),
            title: Text(item['title']! as String,
                style: TextStyle(decoration: done ? TextDecoration.lineThrough : null)),
            subtitle: Text('${item['subject']} • ${item['school_class']}\nDue ${due.day}/${due.month}/${due.year}\n${item['instructions']}'),
            isThreeLine: true,
            controlAffinity: ListTileControlAffinity.leading,
          ));
        }),
        const SizedBox(height: 80),
      ]),
    );
  }
}
