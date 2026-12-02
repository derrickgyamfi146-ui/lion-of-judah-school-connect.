// Flutter 3.50 currently flags the established Material import as deprecated.
// Keep this screen aligned with the rest of the app until its Material API migration.
// ignore_for_file: deprecated_member_use

import 'package:flutter/material.dart';

import '../auth/school_api_client.dart';

/// Read-only communications feed. The server and database decide which
/// announcements and homework this signed-in member is allowed to see.
class SchoolCommunicationsScreen extends StatefulWidget {
  const SchoolCommunicationsScreen({
    super.key,
    required this.schoolId,
    required this.api,
  });

  final String schoolId;
  final SchoolApiClient api;

  @override
  State<SchoolCommunicationsScreen> createState() =>
      _SchoolCommunicationsScreenState();
}

class _SchoolCommunicationsScreenState
    extends State<SchoolCommunicationsScreen> {
  late Future<List<Map<String, Object?>>> _announcements;
  late Future<List<Map<String, Object?>>> _homework;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    _announcements = widget.api.fetchAnnouncements(widget.schoolId);
    _homework = widget.api.fetchHomework(widget.schoolId);
  }

  Future<void> _refresh() async {
    setState(_load);
    try {
      await Future.wait([_announcements, _homework]);
    } catch (_) {
      // The individual panels show their own retry state.
    }
  }

  String _date(Object? value) {
    if (value is! String) return 'Date not provided';
    final parsed = DateTime.tryParse(value);
    if (parsed == null) return 'Date not provided';
    final local = parsed.toLocal();
    return '${local.day.toString().padLeft(2, '0')}/'
        '${local.month.toString().padLeft(2, '0')}/${local.year}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('School communication'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: _refresh,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text('Announcements',
                style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            FutureBuilder<List<Map<String, Object?>>>(
              future: _announcements,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const LinearProgressIndicator();
                }
                if (snapshot.hasError) {
                  return _ErrorPanel(
                    message: 'Announcements could not be loaded.',
                    onRetry: _refresh,
                  );
                }
                final items = snapshot.data ?? const [];
                if (items.isEmpty) {
                  return const _EmptyPanel(
                    message: 'There are no announcements available to this account.',
                  );
                }
                return Column(
                  children: items.map((item) => Card(
                    child: ListTile(
                      leading: const CircleAvatar(
                        child: Icon(Icons.campaign_outlined),
                      ),
                      title: Text(item['title'] as String? ?? 'Announcement'),
                      subtitle: Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          '${item['body'] as String? ?? ''}\n\n'
                          'Published: ${_date(item['publishedAt'])}',
                        ),
                      ),
                      isThreeLine: true,
                    ),
                  )).toList(),
                );
              },
            ),
            const SizedBox(height: 24),
            Text('Homework', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            FutureBuilder<List<Map<String, Object?>>>(
              future: _homework,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const LinearProgressIndicator();
                }
                if (snapshot.hasError) {
                  return _ErrorPanel(
                    message: 'Homework could not be loaded.',
                    onRetry: _refresh,
                  );
                }
                final items = snapshot.data ?? const [];
                if (items.isEmpty) {
                  return const _EmptyPanel(
                    message: 'There is no homework available to this account.',
                  );
                }
                return Column(
                  children: items.map((item) => Card(
                    child: ListTile(
                      leading: const CircleAvatar(
                        child: Icon(Icons.menu_book_outlined),
                      ),
                      title: Text(item['title'] as String? ?? 'Homework'),
                      subtitle: Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          '${item['instructions'] as String? ?? ''}\n\n'
                          'Due: ${_date(item['dueDate'])}',
                        ),
                      ),
                      isThreeLine: true,
                    ),
                  )).toList(),
                );
              },
            ),
            const SizedBox(height: 16),
            const Text(
              'This feed requires an internet connection. The server checks your school membership and class or verified-child access before returning records.',
              style: TextStyle(color: Colors.black54),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyPanel extends StatelessWidget {
  const _EmptyPanel({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) => Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Text(message),
        ),
      );
}

class _ErrorPanel extends StatelessWidget {
  const _ErrorPanel({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Card(
        child: ListTile(
          title: Text(message),
          trailing: IconButton(
            tooltip: 'Retry',
            onPressed: onRetry,
            icon: const Icon(Icons.refresh),
          ),
        ),
      );
}
