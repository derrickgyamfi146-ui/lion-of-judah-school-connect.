// ignore_for_file: deprecated_member_use
import 'package:flutter/material.dart';

/// Empty attendance register shell. Real school records are added only
/// after the school approves the data source and authorised staff access.
class AttendanceRegisterPreviewScreen extends StatelessWidget {
  const AttendanceRegisterPreviewScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Daily attendance')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: const [
          Card(
            elevation: 0,
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.info_outline),
                  SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Attendance records will appear here after the school '
                      'provides and approves the class lists. No sample pupil '
                      'names or attendance records are included.',
                    ),
                  ),
                ],
              ),
            ),
          ),
          SizedBox(height: 16),
          Center(
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: 36, horizontal: 20),
              child: Column(
                children: [
                  Icon(Icons.people_outline, size: 48),
                  SizedBox(height: 12),
                  Text(
                    'No pupil records yet',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                  ),
                  SizedBox(height: 8),
                  Text(
                    'The class and pupil list area is intentionally empty. '
                    'It will be connected to approved school records later.',
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
