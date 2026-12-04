// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../auth/school_api_client.dart';

/// Live school timetable and calendar backed by the authenticated school API.
class TimetableCalendarScreen extends StatefulWidget {
  const TimetableCalendarScreen({
    super.key,
    required this.api,
    required this.schoolId,
    required this.canManage,
  });

  final SchoolApiClient api;
  final String schoolId;
  final bool canManage;

  @override
  State<TimetableCalendarScreen> createState() => _TimetableCalendarScreenState();
}

class _TimetableCalendarScreenState extends State<TimetableCalendarScreen> {
  late Future<List<Map<String, Object?>>> _timetable;
  late Future<List<Map<String, Object?>>> _events;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    _timetable = widget.api.fetchSchoolTimetable(widget.schoolId);
    _events = widget.api.fetchSchoolCalendarEvents(widget.schoolId);
  }

  Future<void> _refresh() async {
    setState(_reload);
    await Future.wait([_timetable, _events]);
  }

  Future<void> _addEvent() async {
    final title = TextEditingController();
    final description = TextEditingController();
    final date = TextEditingController(
      text: DateTime.now().toIso8601String().substring(0, 10),
    );
    String audience = 'all';
    final formKey = GlobalKey<FormState>();
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Add school event'),
          content: Form(
            key: formKey,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextFormField(
                    controller: title,
                    decoration: const InputDecoration(labelText: 'Event title'),
                    validator: (value) => (value?.trim().length ?? 0) < 2
                        ? 'Enter an event title' : null,
                  ),
                  TextFormField(
                    controller: description,
                    decoration: const InputDecoration(labelText: 'Details (optional)'),
                    maxLines: 3,
                  ),
                  TextFormField(
                    controller: date,
                    decoration: const InputDecoration(labelText: 'Date (YYYY-MM-DD)'),
                    validator: (value) => RegExp(r'^\\d{4}-\\d{2}-\\d{2}$')
                        .hasMatch(value ?? '') ? null : 'Use YYYY-MM-DD',
                  ),
                  DropdownButtonFormField<String>(
                    initialValue: audience,
                    decoration: const InputDecoration(labelText: 'Who should see it?'),
                    items: const [
                      DropdownMenuItem(value: 'all', child: Text('Everyone')),
                      DropdownMenuItem(value: 'parents', child: Text('Parents / guardians')),
                      DropdownMenuItem(value: 'students', child: Text('Students')),
                      DropdownMenuItem(value: 'staff', child: Text('Staff')),
                    ],
                    onChanged: (value) => setDialogState(() => audience = value ?? 'all'),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
            FilledButton(
              onPressed: () {
                if (formKey.currentState?.validate() ?? false) {
                  Navigator.pop(dialogContext, true);
                }
              },
              child: const Text('Save event'),
            ),
          ],
        ),
      ),
    );
    if (saved != true) return;
    try {
      await widget.api.createSchoolCalendarEvent(
        schoolId: widget.schoolId,
        title: title.text,
        description: description.text,
        eventDate: date.text,
        audience: audience,
      );
      if (!mounted) return;
      setState(_reload);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('School event saved.')),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not save the event. Check the details and connection.')),
      );
    }
  }

  Future<void> _addLesson() async {
    try {
      final years = await widget.api.fetchAcademicYears(widget.schoolId);
      final classes = await widget.api.fetchSchoolClasses(widget.schoolId);
      final subjects = await widget.api.fetchSchoolSubjects(widget.schoolId);
      if (!mounted) return;
      if (years.isEmpty || classes.isEmpty || subjects.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Add an active academic year, class and subject first.')),
        );
        return;
      }
      String yearId = years.first['id'] as String;
      String classId = classes.first.id;
      String subjectId = subjects.first['id'] as String;
      int weekday = 1;
      final start = TextEditingController(text: '08:00');
      final end = TextEditingController(text: '08:40');
      final room = TextEditingController();
      final formKey = GlobalKey<FormState>();
      final saved = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: const Text('Add timetable lesson'),
            content: Form(
              key: formKey,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    DropdownButtonFormField<String>(
                      initialValue: yearId,
                      decoration: const InputDecoration(labelText: 'Academic year'),
                      items: years.map((item) => DropdownMenuItem(
                        value: item['id'] as String,
                        child: Text(item['name'] as String? ?? 'Academic year'),
                      )).toList(),
                      onChanged: (value) => setDialogState(() => yearId = value!),
                    ),
                    DropdownButtonFormField<String>(
                      initialValue: classId,
                      decoration: const InputDecoration(labelText: 'Class'),
                      items: classes.map((item) => DropdownMenuItem(
                        value: item.id,
                        child: Text(item.name),
                      )).toList(),
                      onChanged: (value) => setDialogState(() => classId = value!),
                    ),
                    DropdownButtonFormField<String>(
                      initialValue: subjectId,
                      decoration: const InputDecoration(labelText: 'Subject'),
                      items: subjects.map((item) => DropdownMenuItem(
                        value: item['id'] as String,
                        child: Text(item['name'] as String? ?? 'Subject'),
                      )).toList(),
                      onChanged: (value) => setDialogState(() => subjectId = value!),
                    ),
                    DropdownButtonFormField<int>(
                      initialValue: weekday,
                      decoration: const InputDecoration(labelText: 'Day'),
                      items: const [
                        DropdownMenuItem(value: 1, child: Text('Monday')),
                        DropdownMenuItem(value: 2, child: Text('Tuesday')),
                        DropdownMenuItem(value: 3, child: Text('Wednesday')),
                        DropdownMenuItem(value: 4, child: Text('Thursday')),
                        DropdownMenuItem(value: 5, child: Text('Friday')),
                      ],
                      onChanged: (value) => setDialogState(() => weekday = value ?? 1),
                    ),
                    TextFormField(
                      controller: start,
                      decoration: const InputDecoration(labelText: 'Start time (HH:MM)'),
                      validator: (value) => RegExp(r'^([01]\\d|2[0-3]):[0-5]\\d$').hasMatch(value ?? '') ? null : 'Use HH:MM',
                    ),
                    TextFormField(
                      controller: end,
                      decoration: const InputDecoration(labelText: 'End time (HH:MM)'),
                      validator: (value) => RegExp(r'^([01]\\d|2[0-3]):[0-5]\\d$').hasMatch(value ?? '') ? null : 'Use HH:MM',
                    ),
                    TextFormField(controller: room, decoration: const InputDecoration(labelText: 'Room (optional)')),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
              FilledButton(
                onPressed: () {
                  if (formKey.currentState?.validate() ?? false) {
                    Navigator.pop(dialogContext, true);
                  }
                },
                child: const Text('Save lesson'),
              ),
            ],
          ),
        ),
      );
      if (saved != true) return;
      await widget.api.createTimetableEntry(
        schoolId: widget.schoolId,
        academicYearId: yearId,
        classId: classId,
        subjectId: subjectId,
        weekday: weekday,
        startsAt: start.text,
        endsAt: end.text,
        room: room.text,
      );
      if (!mounted) return;
      setState(_reload);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Timetable lesson saved.')),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not save the lesson. Check the school setup and connection.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Timetable & calendar'),
          actions: [
            IconButton(
              tooltip: 'Refresh records',
              onPressed: _refresh,
              icon: const Icon(Icons.refresh),
            ),
          ],
          bottom: const TabBar(
            tabs: [
              Tab(icon: Icon(Icons.calendar_view_week), text: 'Timetable'),
              Tab(icon: Icon(Icons.event_note), text: 'Calendar'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            _RecordList(
              future: _timetable,
              emptyText: 'No timetable lessons have been added yet.',
              builder: (item) => ListTile(
                leading: const Icon(Icons.menu_book_outlined),
                title: Text('${item['subjectName'] ?? 'Subject'}'),
                subtitle: Text('${item['className'] ?? 'Class'} • Day ${item['weekday']} • ${item['startsAt']}–${item['endsAt']}${(item['room'] as String? ?? '').isEmpty ? '' : ' • ${item['room']}'}'),
                isThreeLine: true,
              ),
              floatingActionButton: widget.canManage
                  ? FloatingActionButton.extended(
                      onPressed: _addLesson,
                      icon: const Icon(Icons.add),
                      label: const Text('Add lesson'),
                    )
                  : null,
            ),
            _RecordList(
              future: _events,
              emptyText: 'No school events have been published.',
              builder: (item) => ListTile(
                leading: const Icon(Icons.event_available_outlined),
                title: Text('${item['title'] ?? 'School event'}'),
                subtitle: Text('${item['eventDate'] ?? ''} • ${item['description'] ?? ''}'),
                isThreeLine: true,
              ),
              floatingActionButton: widget.canManage
                  ? FloatingActionButton.extended(
                      onPressed: _addEvent,
                      icon: const Icon(Icons.add),
                      label: const Text('Add event'),
                    )
                  : null,
            ),
          ],
        ),
      ),
    );
  }
}

class _RecordList extends StatelessWidget {
  const _RecordList({
    required this.future,
    required this.emptyText,
    required this.builder,
    this.floatingActionButton,
  });

  final Future<List<Map<String, Object?>>> future;
  final String emptyText;
  final Widget Function(Map<String, Object?>) builder;
  final Widget? floatingActionButton;

  @override
  Widget build(BuildContext context) => FutureBuilder<List<Map<String, Object?>>>(
    future: future,
    builder: (context, snapshot) {
      if (snapshot.connectionState == ConnectionState.waiting) {
        return const Center(child: CircularProgressIndicator());
      }
      if (snapshot.hasError) {
        return const Center(child: Padding(
          padding: EdgeInsets.all(24),
          child: Text('Could not load school records. Check your connection and sign-in.'),
        ));
      }
      final items = snapshot.data ?? const <Map<String, Object?>>[];
      if (items.isEmpty) {
        return Scaffold(
          body: Center(child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(emptyText, textAlign: TextAlign.center),
          )),
          floatingActionButton: floatingActionButton,
        );
      }
      return Scaffold(
        body: ListView.separated(
          itemCount: items.length,
          padding: const EdgeInsets.only(bottom: 88),
          separatorBuilder: (_, __) => const Divider(height: 1),
          itemBuilder: (context, index) => builder(items[index]),
        ),
        floatingActionButton: floatingActionButton,
      );
    },
  );
}
