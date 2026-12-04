// ignore_for_file: deprecated_member_use
import 'package:flutter/material.dart';

import '../auth/school_api_client.dart';
import 'school_communications_screen.dart';

/// Student home screen. Results are fetched without a student ID so the
/// authenticated backend identity and database policies choose the records.
class StudentHomeScreen extends StatefulWidget {
  const StudentHomeScreen({
    super.key,
    required this.schoolId,
    required this.userId,
    required this.api,
    this.onSignOut,
  });

  final String schoolId;
  final String userId;
  final SchoolApiClient api;
  final Future<void> Function()? onSignOut;

  @override
  State<StudentHomeScreen> createState() => _StudentHomeScreenState();
}

class _StudentHomeScreenState extends State<StudentHomeScreen> {
  late Future<List<Map<String, Object?>>> _results;

  @override
  void initState() {
    super.initState();
    _loadResults();
  }

  void _loadResults() {
    _results = widget.api.fetchMyStudentResults(widget.schoolId);
  }

  Future<void> _refresh() async {
    final next = widget.api.fetchMyStudentResults(widget.schoolId);
    setState(() => _results = next);
    try {
      await next;
    } catch (_) {
      // The FutureBuilder displays the error and offers another retry.
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('My student home'),
        actions: [
          IconButton(
            tooltip: 'Sign out',
            onPressed: widget.onSignOut == null
                ? null
                : () => widget.onSignOut!.call(),
            icon: const Icon(Icons.logout),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.school_outlined, size: 32),
                    const SizedBox(height: 8),
                    Text(
                      'Welcome to your school space',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Check your published results, homework and school notices here.',
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Card(
              child: ListTile(
                leading: const CircleAvatar(
                  child: Icon(Icons.campaign_outlined),
                ),
                title: const Text('Announcements and homework'),
                subtitle: const Text('Read school updates and class work'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.of(context).push<void>(
                  MaterialPageRoute(
                    builder: (_) => SchoolCommunicationsScreen(
                      schoolId: widget.schoolId,
                      userId: widget.userId,
                      api: widget.api,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 20),
            Text(
              'My published results',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            FutureBuilder<List<Map<String, Object?>>>(
              future: _results,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Card(
                    child: Padding(
                      padding: EdgeInsets.all(20),
                      child: Center(child: CircularProgressIndicator()),
                    ),
                  );
                }
                if (snapshot.hasError) {
                  return Card(
                    child: ListTile(
                      leading: const Icon(Icons.cloud_off_outlined),
                      title: const Text('Results are not available right now'),
                      subtitle: const Text(
                        'Check your internet connection and try again.',
                      ),
                      trailing: IconButton(
                        tooltip: 'Try again',
                        onPressed: _refresh,
                        icon: const Icon(Icons.refresh),
                      ),
                    ),
                  );
                }
                final rows = snapshot.data ?? const [];
                if (rows.isEmpty) {
                  return const Card(
                    child: Padding(
                      padding: EdgeInsets.all(16),
                      child: Text(
                        'No results have been published for your account yet.',
                      ),
                    ),
                  );
                }
                return Column(
                  children: rows.map((row) {
                    final score = row['score'] as String;
                    final maximum = row['maximumScore'] as String;
                    return Card(
                      child: ListTile(
                        leading: const CircleAvatar(
                          child: Icon(Icons.menu_book_outlined),
                        ),
                        title: Text(row['subjectName'] as String),
                        subtitle: Text(
                          '${row['termName']} • ${row['assessmentName']}',
                        ),
                        trailing: Text(
                          '$score / $maximum',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                    );
                  }).toList(growable: false),
                );
              },
            ),
            const SizedBox(height: 16),
            const Text(
              'Only results published for your own student account are shown.',
              style: TextStyle(color: Colors.black54, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }
}
