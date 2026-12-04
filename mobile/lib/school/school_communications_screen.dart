// ignore_for_file: deprecated_member_use
import 'package:flutter/material.dart';

import '../auth/school_api_client.dart';
import '../data/school_cache_repository.dart';
import '../data/communications_cache_repository.dart';
import '../voice/voice_assistant.dart';
import '../voice/voice_assist_widgets.dart';

/// Communications feed with an authenticated online refresh and staff publishing.
class SchoolCommunicationsScreen extends StatefulWidget {
  const SchoolCommunicationsScreen({
    super.key,
    required this.schoolId,
    required this.userId,
    required this.api,
    this.canPublishAnnouncements = false,
    this.canPublishHomework = false,
    this.isSchoolAdmin = false,
  });

  final String schoolId;
  final String userId;
  final SchoolApiClient api;
  final bool canPublishAnnouncements;
  final bool canPublishHomework;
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
  final CommunicationsCacheRepository _cache = CommunicationsCacheRepository();
  bool _largeText = false;
  VoiceLanguageChoice _voiceLanguage = VoiceLanguageChoice.english;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    // Render the last server-authorized snapshot immediately, even offline.
    _announcements = _cache.load(
      userId: widget.userId,
      schoolId: widget.schoolId,
      resource: 'announcements',
    );
    _homework = _cache.load(
      userId: widget.userId,
      schoolId: widget.schoolId,
      resource: 'homework',
    );
    if (widget.canPublishAnnouncements || widget.canPublishHomework) {
      _classes = widget.api.fetchSchoolClasses(widget.schoolId);
    }
    _refreshOnline();
  }

  Future<void> _refreshOnline() async {
    try {
      final results = await Future.wait([
        widget.api.fetchAnnouncements(widget.schoolId),
        widget.api.fetchHomework(widget.schoolId),
      ]);
      await _cache.save(
        userId: widget.userId,
        schoolId: widget.schoolId,
        resource: 'announcements',
        items: results[0],
      );
      await _cache.save(
        userId: widget.userId,
        schoolId: widget.schoolId,
        resource: 'homework',
        items: results[1],
      );
      if (!mounted) return;
      setState(() {
        _announcements = Future.value(results[0]);
        _homework = Future.value(results[1]);
      });
    } catch (_) {
      // Keep the last cached data visible when the network is unavailable.
    }
  }

  Future<void> _refresh() async {
    if (widget.canPublishAnnouncements || widget.canPublishHomework) {
      _classes = widget.api.fetchSchoolClasses(widget.schoolId);
    }
    await _refreshOnline();
  }

  String _date(Object? value) {
    if (value is! String) return 'Date not provided';
    final parsed = DateTime.tryParse(value);
    if (parsed == null) return 'Date not provided';
    final local = parsed.toLocal();
    return '${local.day.toString().padLeft(2, '0')}/'
        '${local.month.toString().padLeft(2, '0')}/${local.year}';
  }

  Future<void> _publish(String kind) async {
    if ((kind == 'announcement' && !widget.canPublishAnnouncements) ||
        (kind == 'homework' && !widget.canPublishHomework)) {
      return;
    }
    List<SchoolClassRecord> classes;
    try {
      classes = await _classes;
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not load the class list. Refresh and try again.')),
        );
      }
      return;
    }
    if (!mounted) return;
    final activeClasses = classes.where((item) => item.isActive).toList();
    if (activeClasses.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No active classes are available.')),
      );
      return;
    }

    final title = TextEditingController();
    final message = TextEditingController();
    final dueDate = TextEditingController();
    String? classId = activeClasses.first.id;
    bool wholeSchool = widget.isSchoolAdmin && kind == 'announcement';
    bool saving = false;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: Text(kind == 'announcement' ? 'Publish announcement' : 'Publish homework'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: title,
                  maxLength: 180,
                  decoration: const InputDecoration(labelText: 'Title'),
                ),
                TextField(
                  controller: message,
                  maxLength: 8000,
                  minLines: 3,
                  maxLines: 6,
                  decoration: InputDecoration(
                    labelText: kind == 'announcement' ? 'Message' : 'Instructions',
                  ),
                ),
                if (kind == 'homework' || !wholeSchool)
                  DropdownButtonFormField<String>(
                    initialValue: classId,
                    decoration: const InputDecoration(labelText: 'Class'),
                    items: activeClasses.map((item) => DropdownMenuItem(
                      value: item.id,
                      child: Text(item.streamName == null
                          ? item.name
                          : '${item.name} - ${item.streamName}'),
                    )).toList(),
                    onChanged: (value) => setDialogState(() => classId = value),
                  ),
                if (kind == 'announcement' && widget.isSchoolAdmin)
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: wholeSchool,
                    title: const Text('Whole-school announcement'),
                    onChanged: (value) => setDialogState(() {
                      wholeSchool = value ?? false;
                      classId ??= activeClasses.first.id;
                    }),
                  ),
                if (kind == 'homework')
                  TextField(
                    controller: dueDate,
                    decoration: const InputDecoration(
                      labelText: 'Due date (YYYY-MM-DD, optional)',
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: saving ? null : () async {
                final date = dueDate.text.trim();
                final dateValid = date.isEmpty ||
                    (RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date) &&
                     DateTime.tryParse(date) != null);
                if (title.text.trim().isEmpty ||
                    message.text.trim().isEmpty ||
                    (!wholeSchool && classId == null) ||
                    (kind == 'homework' && !dateValid)) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Complete the fields and check the due date.')),
                  );
                  return;
                }
                setDialogState(() => saving = true);
                try {
                  if (kind == 'announcement') {
                    await widget.api.publishAnnouncement(
                      schoolId: widget.schoolId,
                      title: title.text.trim(),
                      body: message.text.trim(),
                      classId: wholeSchool ? null : classId,
                    );
                  } else {
                    await widget.api.publishHomework(
                      schoolId: widget.schoolId,
                      classId: classId!,
                      title: title.text.trim(),
                      instructions: message.text.trim(),
                      dueDate: date.isEmpty ? null : date,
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
    title.dispose();
    message.dispose();
    dueDate.dispose();
  }

  Widget _feed({
    required String heading,
    required Future<List<Map<String, Object?>>> future,
    required String emptyMessage,
    required Widget Function(Map<String, Object?>) itemBuilder,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(heading, style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 8),
        FutureBuilder<List<Map<String, Object?>>>(
          future: future,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const LinearProgressIndicator();
            }
            if (snapshot.hasError) {
              return Card(child: ListTile(
                title: const Text('Could not load this section.'),
                trailing: IconButton(
                  tooltip: 'Retry',
                  onPressed: _refresh,
                  icon: const Icon(Icons.refresh),
                ),
              ));
            }
            final items = snapshot.data ?? const [];
            if (items.isEmpty) {
              return Card(child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text(emptyMessage),
              ));
            }
            return Column(children: items.map(itemBuilder).toList());
          },
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('School communication'),
        actions: [
          IconButton(
            tooltip: _largeText ? 'Use normal text size' : 'Make text larger',
            icon: Icon(_largeText ? Icons.text_fields : Icons.text_increase),
            onPressed: () => setState(() => _largeText = !_largeText),
          ),
          if (widget.canPublishAnnouncements || widget.canPublishHomework)
            PopupMenuButton<String>(
              tooltip: 'Publish',
              onSelected: _publish,
              itemBuilder: (_) => [
                if (widget.canPublishAnnouncements)
                  const PopupMenuItem(value: 'announcement', child: Text('Publish announcement')),
                if (widget.canPublishHomework)
                  const PopupMenuItem(value: 'homework', child: Text('Publish homework')),
              ],
            ),
          IconButton(
            tooltip: 'Refresh',
            onPressed: _refresh,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(_largeText ? 1.2 : 1.0),
        ),
        child: RefreshIndicator(
          onRefresh: _refresh,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (!widget.canPublishAnnouncements && !widget.canPublishHomework)
                const Card(
                  child: Padding(
                    padding: EdgeInsets.all(16),
                    child: Text(
                      'Read school updates and homework here. / Kenkan nsɛm ne adwuma a sukuu no de ama fie ha.',
                    ),
                  ),
                ),
              VoiceLanguagePicker(
                value: _voiceLanguage,
                onChanged: (value) => setState(() => _voiceLanguage = value),
              ),
              const SizedBox(height: 8),
              _feed(
              heading: 'Announcements / Nsɛm a sukuu no de ma',
              future: _announcements,
              emptyMessage: 'There are no announcements available to this account.',
              itemBuilder: (item) => Card(
                child: ListTile(
                  leading: const CircleAvatar(child: Icon(Icons.campaign_outlined)),
                  title: Text(item['title'] as String? ?? 'Announcement'),
                  subtitle: Text(
                    '${item['body'] as String? ?? ''}\n\nPublished / Beree: ${_date(item['publishedAt'])}',
                  ),
                  isThreeLine: true,
                  trailing: VoiceReadAloudButton(
                    text: '${item['title'] as String? ?? 'Announcement'}. ${item['body'] as String? ?? ''}',
                    language: _voiceLanguage,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 24),
            _feed(
              heading: 'Homework / Adwuma a wɔde ama fie',
              future: _homework,
              emptyMessage: 'There is no homework available to this account.',
              itemBuilder: (item) => Card(
                child: ListTile(
                  leading: const CircleAvatar(child: Icon(Icons.menu_book_outlined)),
                  title: Text(item['title'] as String? ?? 'Homework'),
                  subtitle: Text(
                    '${item['instructions'] as String? ?? ''}\n\nDue / Da a ɛsɛ sɛ wode ba: ${_date(item['dueDate'])}',
                  ),
                  isThreeLine: true,
                  trailing: VoiceReadAloudButton(
                    text: '${item['title'] as String? ?? 'Homework'}. ${item['instructions'] as String? ?? ''}',
                    language: _voiceLanguage,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 16),
            const Text(
              'Previously downloaded notices remain available offline. New updates require internet. The server checks your school membership and class or verified-child access. / Nsɛm a woatwe dada no betumi akɔ so ayɛ adwuma bere a internet nni hɔ.',
              style: TextStyle(color: Colors.black54),
            ),
            ],
          ),
        ),
      ),
    );
  }
}
