// ignore_for_file: deprecated_member_use
// The app starts in a safe interactive preview until school auth is configured.
import 'package:flutter/material.dart';

import 'school/timetable_calendar_preview_screen.dart';
import 'school/homework_preview_screen.dart';
import 'school/communication_preview_screen.dart';
import 'school/results_report_preview_screen.dart';
import 'school/attendance_register_preview_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const LionSchoolApp());
}

class LionSchoolApp extends StatelessWidget {
  const LionSchoolApp({super.key});

  static const navy = Color(0xFF142B4A);
  static const gold = Color(0xFFD5A83A);

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Lion of Judah School Connect',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: navy,
          primary: navy,
          secondary: gold,
        ),
        scaffoldBackgroundColor: const Color(0xFFF7F8FA),
        appBarTheme: const AppBarTheme(
          backgroundColor: navy,
          foregroundColor: Colors.white,
        ),
      ),
      home: const SchoolHomeScreen(),
    );
  }
}

class SchoolModule {
  const SchoolModule({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.description,
    required this.capabilities,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final String description;
  final List<String> capabilities;
}

const schoolModules = <SchoolModule>[
  SchoolModule(
    title: 'Students',
    subtitle: 'Records and admissions',
    icon: Icons.people_alt_outlined,
    description: 'The student register will keep admissions and class records together.',
    capabilities: ['Student admission records', 'Class and guardian details', 'Student promotion history'],
  ),
  SchoolModule(
    title: 'Attendance',
    subtitle: 'Daily class register',
    icon: Icons.fact_check_outlined,
    description: 'Teachers will record attendance and review earlier registers, including when offline.',
    capabilities: ['Mark present, absent, late or excused', 'Review attendance by date', 'Queue changes for later synchronization'],
  ),
  SchoolModule(
    title: 'Results',
    subtitle: 'Assessments and reports',
    icon: Icons.assessment_outlined,
    description: 'Teachers will prepare assessment results and authorized guardians will view published reports.',
    capabilities: ['Assessment entry', 'Teacher review and publishing', 'Guardian report-card access'],
  ),
  SchoolModule(
    title: 'School fees',
    subtitle: 'Manual records and receipts',
    icon: Icons.account_balance_wallet_outlined,
    description: 'The school office will record invoices and payments. This preview does not collect money.',
    capabilities: ['Fee invoices and balances', 'Manual payment records', 'Printable receipts'],
  ),
  SchoolModule(
    title: 'Communication',
    subtitle: 'Notices and messages',
    icon: Icons.forum_outlined,
    description: 'School staff and guardians will be able to exchange school-related notices and messages.',
    capabilities: ['School announcements', 'Parent-school contact requests', 'Voice-message support planned'],
  ),
  SchoolModule(
    title: 'Homework',
    subtitle: 'Learning and assignments',
    icon: Icons.menu_book_outlined,
    description: 'Teachers will share class assignments and learning instructions with guardians and students.',
    capabilities: ['Class assignments', 'Due dates and instructions', 'Assignment status'],
  ),
  SchoolModule(
    title: 'Timetable',
    subtitle: 'Classes and lesson periods',
    icon: Icons.calendar_view_week_outlined,
    description: 'The school timetable will show lessons by class, teacher and day.',
    capabilities: ['Administrator timetable editing', 'Teacher lesson view', 'Guardian read-only class timetable'],
  ),
  SchoolModule(
    title: 'School calendar',
    subtitle: 'Term dates and events',
    icon: Icons.event_note_outlined,
    description: 'The calendar will keep school dates and events in one place.',
    capabilities: ['Term dates and holidays', 'Examinations and school events', 'Read-only family calendar'],
  ),
];

class SchoolHomeScreen extends StatelessWidget {
  const SchoolHomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Lion of Judah'),
        actions: const [
          Padding(
            padding: EdgeInsets.only(right: 16),
            child: Icon(Icons.school_outlined),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: LionSchoolApp.navy,
              borderRadius: BorderRadius.circular(20),
            ),
            child: const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('SCHOOL CONNECT',
                    style: TextStyle(color: LionSchoolApp.gold,
                        fontWeight: FontWeight.bold, letterSpacing: 1.5)),
                SizedBox(height: 10),
                Text('Education • Communication • Excellence',
                    style: TextStyle(color: Colors.white, fontSize: 20,
                        fontWeight: FontWeight.w600)),
                SizedBox(height: 8),
                Text(
                  'Interactive project preview. School sign-in and live records will be enabled after the school approves and connects its secure service.',
                  style: TextStyle(color: Colors.white70),
                ),
              ],
            ),
          ),
          const SizedBox(height: 22),
          const Text('School modules',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
          const SizedBox(height: 12),
          ...schoolModules.map((module) => Card(
                elevation: 0,
                child: ListTile(
                  key: Key('module-${module.title.toLowerCase().replaceAll(' ', '-')}'),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
                  leading: CircleAvatar(
                    backgroundColor: const Color(0xFFE9EEF5),
                    child: Icon(module.icon, color: LionSchoolApp.navy),
                  ),
                  title: Text(module.title),
                  subtitle: Text(module.subtitle),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => module.title == 'Results'
                          ? const ResultsReportPreviewScreen()
                          : module.title == 'Attendance'
                              ? const AttendanceRegisterPreviewScreen()
                          : module.title == 'Timetable' || module.title == 'School calendar'
                              ? const TimetableCalendarPreviewScreen()
                              : module.title == 'Homework'
                              ? const HomeworkPreviewScreen()
                              : module.title == 'Communication'
                                  ? const CommunicationPreviewScreen()
                                  : ModulePreviewScreen(module: module),
                    ),
                  ),
                ),
              )),
          const SizedBox(height: 12),
          const Text(
            'Preview only: these screens explain the planned features. They do not create, store or send real school records.',
            style: TextStyle(color: Colors.black54),
          ),
        ],
      ),
    );
  }
}

class ModulePreviewScreen extends StatelessWidget {
  const ModulePreviewScreen({super.key, required this.module});

  final SchoolModule module;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(module.title)),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          CircleAvatar(
            radius: 34,
            backgroundColor: const Color(0xFFE9EEF5),
            child: Icon(module.icon, size: 34, color: LionSchoolApp.navy),
          ),
          const SizedBox(height: 20),
          Text(module.subtitle, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 8),
          Text(module.description),
          const SizedBox(height: 24),
          const Text('Planned features',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          ...module.capabilities.map((item) => ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.check_circle_outline,
                    color: LionSchoolApp.navy),
                title: Text(item),
              )),
          const SizedBox(height: 16),
          const Card(
            elevation: 0,
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.info_outline),
                  SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'This is an interactive preview, not a live school account. Secure sign-in, approved hosting and school authorization are still required before real records can be used.',
                    ),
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
