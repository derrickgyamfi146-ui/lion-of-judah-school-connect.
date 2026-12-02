// Flutter 3.50 currently flags the established Material import as deprecated.
// Keep this screen aligned with the rest of the app until its Material API migration.
// ignore_for_file: deprecated_member_use

import 'package:flutter/material.dart';

import '../auth/school_api_client.dart';
import '../data/school_cache_repository.dart';

/// Read-only communications feed. The server and database decide which
/// announcements and homework this signed-in member is allowed to see.
class SchoolCommunicationsScreen extends StatefulWidget {
  const SchoolCommunicationsScreen({
    super.key,
    required this.schoolId,
    required this.api,
    this.canPublish = false,
    this.isSchoolAdmin = false,
  });

  final String schoolId;
  final SchoolApiClient api;
  final bool canPublish;
  final bool isSchoolAdmin;

  @override
  State<SchoolCommunicationsScreen> createState() =>
      _SchoolCommunicationsScreenState();
}

class _SchoolCommunicationsScreenState
    extends State<SchoolCommunicationsScreen> {
  late Future<List<Map<String, Object?>>> _announcements;
  late Future<List<Map<String, Object?>>> _homework;
  late Future<List<SchoolClassRecord>> _classes;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    _announcements = widget.api.fetchAnnouncements(widget.schoolId);
    _homework = widget.api.fetchHomework(widget.schoolId);
    if (widget.canPublish) _classes = widget.api.fetchSchoolClasses(widget.schoolId);
  }

  Future<void> _refresh() async {
    setState(_load);
    try {
      await Future.wait([_announcements, _homework]);
    } catch (_) {
      // The individual panels show their own retry state.
    }
  }

  Future<void> _showPublishDialog(String kind) async {
    final classes = await _classes;
    if (!mounted) return;
    if (classes.isEmpty) {
      ScaffoldMessenger.of(this.context).showSnackBar(
        const SnackBar(content: Text('No active classes are available. Refresh the class list first.')),
      );
      return;
    }
    final titleController = TextEditingController();
    final bodyController = TextEditingController();
    final dueController = TextEditingController();
    String? selectedClassId = widget.isSchoolAdmin && kind == 'announcement'
        ? null
        : classes.first.id;
    bool schoolWide = widget.isSchoolAdmin && kind == 'announcement';
    bool saving = false;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogBuildContext, setDialogState) => AlertDialog(
          title: Text(kind == 'announcement' ? 'Publish announcement' : 'Publish homework'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(controller: titleController, maxLength: 180,
                  decoration: const InputDecoration(labelText: 'Title')),
                TextField(controller: bodyController, maxLength: 8000, minLines: 3, maxLines: 6,
                  decoration: InputDecoration(labelText: kind == 'announcement' ? 'Message' : 'Instructions')),
                if (kind == 'homework' || !schoolWide)
                  DropdownButtonFormField<String>(
                    value: selectedClassId,
                    decoration: const InputDecoration(labelText: 'Class'),
                    items: classes.where((c) => c.isActive).map((c) => DropdownMenuItem(
                      value: c.id, child: Text(c.streamName == null ? c.name : '${c.name} - ${c.streamName}'),
                    )).toList(),
                    onChanged: (value) => setDialogState(() => selectedClassId = value),
                  ),
                if (kind == 'announcement' && widget.isSchoolAdmin)
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: schoolWide,
                    title: const Text('Whole-school announcement'),
                    onChanged: (value) => setDialogState(() {
                      schoolWide = value ?? false;
                      if (!schoolWide && selectedClassId == null && classes.isNotEmpty) {
                        selectedClassId = classes.first.id;
                      }
                    }),
                  ),
                if (kind == 'homework')
                  TextField(controller: dueController,
                    decoration: const InputDecoration(labelText: 'Due date (YYYY-MM-DD, optional)')),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: saving ? null : () => Navigator.pop(dialogContext),
              child: const Text('Cancel')),
            FilledButton(
              onPressed: saving ? null : () async {
                if (titleController.text.trim().isEmpty || bodyController.text.trim().isEmpty ||
                    (!schoolWide && selectedClassId == null) ||
                    (kind == 'homework' && dueController.text.trim().isNotEmpty &&
                     !RegExp(r'^\\d{4}-\\d{2}-\\d{2}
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
          if (widget.canPublish)
            PopupMenuButton<String>(
              tooltip: 'Publish',
              onSelected: (value) => _showPublishDialog(value),
              itemBuilder: (_) => [
                const PopupMenuItem(value: 'announcement', child: Text('Publish announcement')),
                const PopupMenuItem(value: 'homework', child: Text('Publish homework')),
              ],
            ),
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
).hasMatch(dueController.text.trim()))) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Complete the fields and check the date format.')),
                  );
                  return;
                }
                setDialogState(() => saving = true);
                try {
                  if (kind == 'announcement') {
                    await widget.api.publishAnnouncement(
                      schoolId: widget.schoolId,
                      title: titleController.text.trim(),
                      body: bodyController.text.trim(),
                      classId: schoolWide ? null : selectedClassId,
                    );
                  } else {
                    await widget.api.publishHomework(
                      schoolId: widget.schoolId,
                      classId: selectedClassId!,
                      title: titleController.text.trim(),
                      instructions: bodyController.text.trim(),
                      dueDate: dueController.text.trim().isEmpty ? null : dueController.text.trim(),
                    );
                  }
                  if (!mounted) return;
                  Navigator.pop(dialogContext);
                  setState(_load);
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Published successfully.')),
                  );
                } on SchoolApiException catch (error) {
                  setDialogState(() => saving = false);
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(error.message)),
                  );
                } catch (_) {
                  setDialogState(() => saving = false);
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Could not publish. Check your connection and try again.')),
                  );
                }
              },
              child: Text(saving ? 'Publishing…' : 'Publish'),
            ),
          ],
        ),
      ),
    );
    titleController.dispose();
    bodyController.dispose();
    dueController.dispose();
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
          if (widget.canPublish)
            PopupMenuButton<String>(
              tooltip: 'Publish',
              onSelected: (value) => _showPublishDialog(value),
              itemBuilder: (_) => [
                const PopupMenuItem(value: 'announcement', child: Text('Publish announcement')),
                const PopupMenuItem(value: 'homework', child: Text('Publish homework')),
              ],
            ),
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
