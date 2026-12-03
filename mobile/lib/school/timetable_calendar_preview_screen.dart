// ignore_for_file: deprecated_member_use
import 'package:flutter/material.dart';

/// Empty timetable and calendar sections awaiting approved school data.
class TimetableCalendarPreviewScreen extends StatelessWidget {
  const TimetableCalendarPreviewScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Timetable & calendar'),
          bottom: const TabBar(
            tabs: [
              Tab(icon: Icon(Icons.calendar_view_week), text: 'Timetable'),
              Tab(icon: Icon(Icons.event_note), text: 'Calendar'),
            ],
          ),
        ),
        body: const TabBarView(
          children: [
            _EmptySchoolSection(
              icon: Icons.calendar_view_week_outlined,
              title: 'No timetable added',
              message: 'The timetable will appear here after the school '
                  'provides and approves its class, subject and teacher details.',
            ),
            _EmptySchoolSection(
              icon: Icons.event_note_outlined,
              title: 'No school events added',
              message: 'Approved school dates and events will appear here '
                  'when the school supplies them.',
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptySchoolSection extends StatelessWidget {
  const _EmptySchoolSection({
    required this.icon,
    required this.title,
    required this.message,
  });

  final IconData icon;
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 52),
            const SizedBox(height: 14),
            Text(
              title,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            Text(message, textAlign: TextAlign.center),
          ],
        ),
      ),
    );
  }
}
