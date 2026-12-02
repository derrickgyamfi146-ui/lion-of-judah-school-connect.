// ignore: deprecated_member_use
import 'package:flutter/material.dart';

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
      home: const ProjectFoundationScreen(),
    );
  }
}

class ProjectFoundationScreen extends StatelessWidget {
  const ProjectFoundationScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final modules = <({IconData icon, String title, String subtitle})>[
      (icon: Icons.people_alt_outlined, title: 'Students', subtitle: 'Records and admissions'),
      (icon: Icons.fact_check_outlined, title: 'Attendance', subtitle: 'Offline-ready register'),
      (icon: Icons.assessment_outlined, title: 'Results', subtitle: 'Assessments and reports'),
      (icon: Icons.account_balance_wallet_outlined, title: 'School fees', subtitle: 'Manual records and receipts'),
      (icon: Icons.forum_outlined, title: 'Communication', subtitle: 'Notices and messages'),
      (icon: Icons.menu_book_outlined, title: 'Homework', subtitle: 'Learning and assignments'),
    ];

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
                Text('Project foundation preview. Authentication, offline storage and synchronization are not connected yet.',
                    style: TextStyle(color: Colors.white70)),
              ],
            ),
          ),
          const SizedBox(height: 22),
          const Text('School modules',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
          const SizedBox(height: 12),
          ...modules.map((module) => Card(
                elevation: 0,
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor: const Color(0xFFE9EEF5),
                    child: Icon(module.icon, color: LionSchoolApp.navy),
                  ),
                  title: Text(module.title),
                  subtitle: Text(module.subtitle),
                  trailing: const Icon(Icons.lock_outline, size: 18),
                ),
              )),
          const SizedBox(height: 12),
          const Text(
            'Next: implement secure sign-in, role permissions, SQLite storage and synchronization. This preview does not yet store or transmit school records.',
            style: TextStyle(color: Colors.black54),
          ),
        ],
      ),
    );
  }
}
