// ignore_for_file: deprecated_member_use

import 'package:flutter/material.dart';

import '../data/timetable_calendar_preview_repository.dart';

/// Interactive preview. Changes remain in memory and are not sent to the school.
class TimetableCalendarPreviewScreen extends StatefulWidget {
  const TimetableCalendarPreviewScreen({super.key});

  @override
  State<TimetableCalendarPreviewScreen> createState() => _TimetableCalendarPreviewScreenState();
}

class _TimetableCalendarPreviewScreenState extends State<TimetableCalendarPreviewScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;
  String _selectedClass = 'JHS 1';
  String _selectedDay = 'Monday';
  final _repository = TimetableCalendarPreviewRepository();
  final List<_Lesson> _lessons = [];
  final List<_SchoolEvent> _events = [];
  bool _loading = true;

  Future<void> _loadPreview() async {
    try {
      await _repository.seedExamplesIfEmpty();
      final lessonRows = await _repository.loadLessons();
      final eventRows = await _repository.loadEvents();
      if (!mounted) return;
      setState(() {
        _lessons
          ..clear()
          ..addAll(lessonRows.map((row) => _Lesson(
                row['subject']! as String,
                row['school_class']! as String,
                row['teacher']! as String,
                row['day']! as String,
                row['start_time']! as String,
                row['end_time']! as String,
              )));
        _events
          ..clear()
          ..addAll(eventRows.map((row) => _SchoolEvent(
                row['title']! as String,
                DateTime.parse(row['event_date']! as String),
                row['details']! as String,
              )));
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not load saved preview data.')),
        );
      }
    }
  }

  @override
  void initState() { super.initState(); _tabs = TabController(length: 2, vsync: this); _loadPreview(); }
  @override
  void dispose() { _tabs.dispose(); super.dispose(); }

  Future<void> _addLesson() async {
    final subject = TextEditingController();
    final teacher = TextEditingController();
    final start = TextEditingController(text: '8:00');
    final end = TextEditingController(text: '8:40');
    var day = _selectedDay;
    var schoolClass = _selectedClass;
    final lesson = await showDialog<_Lesson>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, refresh) => AlertDialog(
          title: const Text('Add lesson to preview'),
          content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: subject, decoration: const InputDecoration(labelText: 'Subject')),
            TextField(controller: teacher, decoration: const InputDecoration(labelText: 'Teacher')),
            DropdownButtonFormField<String>(
              initialValue: schoolClass, decoration: const InputDecoration(labelText: 'Class'),
              items: _classes.map((v) => DropdownMenuItem(value: v, child: Text(v))).toList(),
              onChanged: (v) => refresh(() => schoolClass = v ?? schoolClass),
            ),
            DropdownButtonFormField<String>(
              initialValue: day, decoration: const InputDecoration(labelText: 'Day'),
              items: _days.map((v) => DropdownMenuItem(value: v, child: Text(v))).toList(),
              onChanged: (v) => refresh(() => day = v ?? day),
            ),
            TextField(controller: start, decoration: const InputDecoration(labelText: 'Start time (e.g. 8:00)')),
            TextField(controller: end, decoration: const InputDecoration(labelText: 'End time (e.g. 8:40)')),
          ])),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Cancel')),
            FilledButton(onPressed: () {
              if (subject.text.trim().isEmpty || teacher.text.trim().isEmpty ||
                  !_validTime(start.text) || !_validTime(end.text) ||
                  _minutes(end.text) <= _minutes(start.text)) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Enter a subject, teacher and valid start/end times.')));
                return;
              }
              Navigator.pop(dialogContext, _Lesson(subject.text.trim(), schoolClass,
                  teacher.text.trim(), day, start.text.trim(), end.text.trim()));
            }, child: const Text('Add lesson')),
          ],
        ),
      ),
    );
    subject.dispose(); teacher.dispose(); start.dispose(); end.dispose();
    if (lesson != null && mounted) {
      await _repository.addLesson(
        subject: lesson.subject,
        schoolClass: lesson.schoolClass,
        teacher: lesson.teacher,
        day: lesson.day,
        start: lesson.start,
        end: lesson.end,
      );
      if (mounted) setState(() => _lessons.add(lesson));
    }
  }

  Future<void> _addEvent() async {
    final title = TextEditingController();
    final details = TextEditingController();
    DateTime date = DateTime.now();
    final event = await showDialog<_SchoolEvent>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, refresh) => AlertDialog(
          title: const Text('Add school event'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: title, decoration: const InputDecoration(labelText: 'Event name')),
            TextField(controller: details, decoration: const InputDecoration(labelText: 'Details')),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              icon: const Icon(Icons.calendar_today),
              label: Text('${date.day}/${date.month}/${date.year}'),
              onPressed: () async {
                final picked = await showDatePicker(context: dialogContext, initialDate: date,
                    firstDate: DateTime(2020), lastDate: DateTime(2035));
                if (picked != null) refresh(() => date = picked);
              },
            ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Cancel')),
            FilledButton(onPressed: () {
              if (title.text.trim().isEmpty) {
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Enter an event name.')));
                return;
              }
              Navigator.pop(dialogContext, _SchoolEvent(title.text.trim(), date, details.text.trim()));
            }, child: const Text('Add event')),
          ],
        ),
      ),
    );
    title.dispose(); details.dispose();
    if (event != null && mounted) {
      await _repository.addEvent(
        title: event.title,
        date: event.date,
        details: event.details,
      );
      if (mounted) setState(() => _events.add(event));
    }
  }

  @override
  Widget build(BuildContext context) {
    final lessons = _lessons.where((l) => l.schoolClass == _selectedClass && l.day == _selectedDay).toList()
      ..sort((a, b) => _minutes(a.start).compareTo(_minutes(b.start)));
    final events = [..._events]..sort((a, b) => a.date.compareTo(b.date));
    return Scaffold(
      appBar: AppBar(title: const Text('Timetable & calendar'), bottom: TabBar(controller: _tabs, tabs: const [
        Tab(icon: Icon(Icons.calendar_view_week), text: 'Timetable'),
        Tab(icon: Icon(Icons.event_note), text: 'Calendar'),
      ])),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Column(children: [
        Container(width: double.infinity, color: const Color(0xFFFFF4D6), padding: const EdgeInsets.all(10),
          child: const Text('DEMO PREVIEW • Changes are saved on this device only. They are not school records and are not shared.',
            textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.w600))),
        Expanded(child: TabBarView(controller: _tabs, children: [
          _buildTimetable(lessons), _buildCalendar(events),
        ])),
      ]),
    );
  }

  Widget _buildTimetable(List<_Lesson> lessons) => ListView(padding: const EdgeInsets.all(16), children: [
    Row(children: [
      Expanded(child: DropdownButtonFormField<String>(
        initialValue: _selectedClass, decoration: const InputDecoration(labelText: 'Class', border: OutlineInputBorder()),
        items: _classes.map((v) => DropdownMenuItem(value: v, child: Text(v))).toList(),
        onChanged: (v) => setState(() => _selectedClass = v ?? _selectedClass))),
      const SizedBox(width: 10),
      Expanded(child: DropdownButtonFormField<String>(
        initialValue: _selectedDay, decoration: const InputDecoration(labelText: 'Day', border: OutlineInputBorder()),
        items: _days.map((v) => DropdownMenuItem(value: v, child: Text(v))).toList(),
        onChanged: (v) => setState(() => _selectedDay = v ?? _selectedDay))),
    ]),
    const SizedBox(height: 16),
    FilledButton.icon(onPressed: _addLesson, icon: const Icon(Icons.add), label: const Text('Add lesson (device preview)')),
    const SizedBox(height: 8),
    if (lessons.isEmpty) const Card(child: Padding(padding: EdgeInsets.all(20),
      child: Text('No lessons for this class and day in the sample timetable.')))
    else ...lessons.map((lesson) => Card(child: ListTile(
      leading: const CircleAvatar(child: Icon(Icons.menu_book_outlined)),
      title: Text(lesson.subject), subtitle: Text('${lesson.teacher} • ${lesson.schoolClass}'),
      trailing: Text('${lesson.start}\n– ${lesson.end}', textAlign: TextAlign.end)))),
  ]);

  Widget _buildCalendar(List<_SchoolEvent> events) => ListView(padding: const EdgeInsets.all(16), children: [
    FilledButton.icon(onPressed: _addEvent, icon: const Icon(Icons.add), label: const Text('Add event (device preview)')),
    const SizedBox(height: 12),
    const Text('School dates and events', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
    const SizedBox(height: 8),
    if (events.isEmpty) const Text('No events have been added.')
    else ...events.map((event) => Card(child: ListTile(
      leading: const Icon(Icons.event_available_outlined), title: Text(event.title),
      subtitle: Text(event.details),
      trailing: Text('${event.date.day}/${event.date.month}/${event.date.year}', textAlign: TextAlign.end)))),
  ]);

  static const _classes = ['JHS 1', 'JHS 2', 'JHS 3', 'SHS 1', 'SHS 2', 'SHS 3'];
  static const _days = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday'];
  bool _validTime(String value) => RegExp(r'^([01]?\d|2[0-3]):[0-5]\d$').hasMatch(value.trim());
  int _minutes(String value) { final p = value.split(':'); return int.parse(p[0]) * 60 + int.parse(p[1]); }
}

class _Lesson {
  const _Lesson(this.subject, this.schoolClass, this.teacher, this.day, this.start, this.end);
  final String subject, schoolClass, teacher, day, start, end;
}
class _SchoolEvent {
  const _SchoolEvent(this.title, this.date, this.details);
  final String title, details;
  final DateTime date;
}
