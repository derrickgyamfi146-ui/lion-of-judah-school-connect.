// ignore_for_file: deprecated_member_use
import 'package:flutter/material.dart';

import '../auth/school_api_client.dart';
import '../data/student_result_draft_repository.dart';
import '../data/result_entry_options_cache_repository.dart';

/// Result-entry form with account-scoped local drafts. The server and database
/// re-check school membership and class/subject assignments whenever syncing.
class TeacherResultsEntryScreen extends StatefulWidget {
  TeacherResultsEntryScreen({
    super.key,
    required this.schoolId,
    required this.api,
    required this.actorUserId,
    StudentResultDraftRepository? drafts,
    ResultEntryOptionsCacheRepository? optionsCache,
  })  : drafts = drafts ?? StudentResultDraftRepository(),
        optionsCache = optionsCache ?? ResultEntryOptionsCacheRepository();

  final String schoolId;
  final String actorUserId;
  final SchoolApiClient api;
  final StudentResultDraftRepository drafts;
  final ResultEntryOptionsCacheRepository optionsCache;

  @override
  State<TeacherResultsEntryScreen> createState() => _TeacherResultsEntryScreenState();
}

class _TeacherResultsEntryScreenState extends State<TeacherResultsEntryScreen> {
  final _assessment = TextEditingController();
  final _score = TextEditingController();
  final _maximum = TextEditingController(text: '100');
  final _comment = TextEditingController();
  Map<String, List<Map<String, Object?>>> _options = {};
  String? _classId;
  String? _studentId;
  String? _subjectId;
  String? _termId;
  bool _loading = true;
  bool _usingOfflineOptions = false;
  bool _saving = false;
  int _pendingDrafts = 0;
  int _conflictDrafts = 0;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadOptions();
    _refreshPendingCount();
  }

  @override
  void dispose() {
    _assessment.dispose();
    _score.dispose();
    _maximum.dispose();
    _comment.dispose();
    super.dispose();
  }

  Future<void> _loadOptions({String? classId}) async {
    setState(() {
      _loading = true;
      _error = null;
      _studentId = null;
      _subjectId = null;
    });
    try {
      final options = await widget.api.fetchResultEntryOptions(
        widget.schoolId,
        classId: classId,
      );
      await widget.optionsCache.save(
        userId: widget.actorUserId,
        schoolId: widget.schoolId,
        classId: classId,
        options: options,
      );
      if (!mounted) return;
      setState(() {
        _options = options;
        _classId = classId ?? _classId;
        _usingOfflineOptions = false;
        _loading = false;
      });
    } catch (_) {
      var cached = await widget.optionsCache.load(
        userId: widget.actorUserId,
        schoolId: widget.schoolId,
        classId: classId,
      );
      // A full authorized snapshot can support a newly selected class offline.
      // Keep the student's list restricted to that class in the form.
      cached ??= classId == null
          ? null
          : await widget.optionsCache.load(
              userId: widget.actorUserId,
              schoolId: widget.schoolId,
            );
      if (!mounted) return;
      setState(() {
        _loading = false;
        if (cached != null) {
          _options = {
            ...cached,
            if (classId != null)
              'students': (cached['students'] ?? const [])
                  .where((student) => student['classId'] == classId)
                  .toList(growable: false),
          };
          _classId = classId ?? _classId;
          _usingOfflineOptions = true;
          _error = null;
        } else {
          _error = 'No saved choices are available yet. Connect once while signed in to download your authorized classes, students, subjects and terms.';
        }
      });
    }
  }

  String _label(Map<String, Object?> item, String key) =>
      (item[key] ?? '').toString();

  String _classLabel(Map<String, Object?> item) {
    final name = _label(item, 'name');
    final stream = _label(item, 'streamName');
    return stream.isEmpty ? name : '$name — $stream';
  }

  Future<void> _refreshPendingCount() async {
    final count = await widget.drafts.pendingCount(
      schoolId: widget.schoolId,
      actorUserId: widget.actorUserId,
    );
    final conflicts = await widget.drafts.conflictCount(
      schoolId: widget.schoolId,
      actorUserId: widget.actorUserId,
    );
    if (mounted) {
      setState(() {
        _pendingDrafts = count;
        _conflictDrafts = conflicts;
      });
    }
  }

  Future<void> _syncDrafts() async {
    setState(() => _saving = true);
    try {
      final report = await StudentResultSyncCoordinator(
        repository: widget.drafts,
        api: widget.api,
      ).syncPending(
        schoolId: widget.schoolId,
        actorUserId: widget.actorUserId,
      );
      if (!mounted) return;
      await _refreshPendingCount();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(
          '${report.synced} synced, ${report.conflicts} need attention, ${report.remaining} still waiting.',
        )),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not sync yet. Your saved drafts remain on this phone.')),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _save({required bool publish}) async {
    final score = double.tryParse(_score.text.trim());
    final maximum = double.tryParse(_maximum.text.trim());
    if (_classId == null || _studentId == null || _subjectId == null ||
        _termId == null || _assessment.text.trim().isEmpty ||
        score == null || maximum == null || !score.isFinite ||
        !maximum.isFinite || score < 0 || maximum <= 0 || score > maximum ||
        _comment.text.length > 2000) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Complete every selection and enter a valid score.')),
      );
      return;
    }
    setState(() => _saving = true);
    try {
      await widget.drafts.save(
        schoolId: widget.schoolId,
        actorUserId: widget.actorUserId,
        studentId: _studentId!,
        classId: _classId!,
        subjectId: _subjectId!,
        termId: _termId!,
        assessmentName: _assessment.text,
        score: score,
        maximumScore: maximum,
        teacherComment: _comment.text,
        publishWhenSynced: publish,
      );
      _score.clear();
      _comment.clear();
      await _refreshPendingCount();
      if (!mounted) return;
      if (publish) {
        await _syncDrafts();
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Draft saved on this phone. Sync it when you have internet.')),
        );
      }
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('The draft could not be saved. Please try again.')),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final classes = _options['classes'] ?? const <Map<String, Object?>>[];
    final students = _options['students'] ?? const <Map<String, Object?>>[];
    final subjects = _options['subjects'] ?? const <Map<String, Object?>>[];
    final terms = _options['terms'] ?? const <Map<String, Object?>>[];
    return Scaffold(
      appBar: AppBar(
        title: const Text('Enter student results'),
        actions: [
          IconButton(
            tooltip: 'Sync saved drafts ($_pendingDrafts)',
            onPressed: _saving || _pendingDrafts == 0 ? null : _syncDrafts,
            icon: const Icon(Icons.cloud_upload_outlined),
          ),
          IconButton(
            tooltip: 'Refresh choices',
            onPressed: _loading ? null : () => _loadOptions(classId: _classId),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Text(_error!, textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    FilledButton(onPressed: () => _loadOptions(classId: _classId), child: const Text('Try again')),
                  ]),
                ))
              : ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    const Text('Choose the class, learner, subject and term. Your school account only receives choices it is authorized to use.'),
                    if (_usingOfflineOptions) ...[
                      const SizedBox(height: 8),
                      const MaterialBanner(
                        content: Text('Offline mode: using choices previously downloaded for this account and school. They may be out of date. Sync will be checked by the server.'),
                        actions: [SizedBox.shrink()],
                      ),
                    ],
                    const SizedBox(height: 16),
                    DropdownButtonFormField<String>(
                      initialValue: _classId,
                      decoration: const InputDecoration(labelText: 'Class', border: OutlineInputBorder()),
                      items: classes.map((item) => DropdownMenuItem(
                        value: _label(item, 'id'),
                        child: Text(_classLabel(item), overflow: TextOverflow.ellipsis),
                      )).toList(),
                      onChanged: _saving ? null : (value) => _loadOptions(classId: value),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: _studentId,
                      decoration: const InputDecoration(labelText: 'Student', border: OutlineInputBorder()),
                      items: students.map((item) => DropdownMenuItem(
                        value: _label(item, 'id'),
                        child: Text('${_label(item, 'displayName')} (${_label(item, 'admissionNumber')})', overflow: TextOverflow.ellipsis),
                      )).toList(),
                      onChanged: _saving ? null : (value) => setState(() => _studentId = value),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: _subjectId,
                      decoration: const InputDecoration(labelText: 'Subject', border: OutlineInputBorder()),
                      items: subjects.map((item) => DropdownMenuItem(
                        value: _label(item, 'id'),
                        child: Text('${_label(item, 'name')} (${_label(item, 'code')})', overflow: TextOverflow.ellipsis),
                      )).toList(),
                      onChanged: _saving ? null : (value) => setState(() => _subjectId = value),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: _termId,
                      decoration: const InputDecoration(labelText: 'Term', border: OutlineInputBorder()),
                      items: terms.map((item) => DropdownMenuItem(
                        value: _label(item, 'id'),
                        child: Text('${_label(item, 'academicYearName')} — ${_label(item, 'name')}', overflow: TextOverflow.ellipsis),
                      )).toList(),
                      onChanged: _saving ? null : (value) => setState(() => _termId = value),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _assessment,
                      maxLength: 180,
                      decoration: const InputDecoration(labelText: 'Assessment name', hintText: 'e.g. Mid-term examination', border: OutlineInputBorder()),
                    ),
                    const SizedBox(height: 8),
                    Row(children: [
                      Expanded(child: TextField(
                        controller: _score,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: const InputDecoration(labelText: 'Score', border: OutlineInputBorder()),
                      )),
                      const SizedBox(width: 12),
                      Expanded(child: TextField(
                        controller: _maximum,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: const InputDecoration(labelText: 'Maximum score', border: OutlineInputBorder()),
                      )),
                    ]),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _comment,
                      maxLength: 2000,
                      maxLines: 3,
                      decoration: const InputDecoration(labelText: 'Teacher comment (optional)', border: OutlineInputBorder()),
                    ),
                    const SizedBox(height: 12),
                    Text('Saved drafts waiting to sync: $_pendingDrafts. Drafts needing attention: $_conflictDrafts. Drafts stay on this phone until the server accepts them.'),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      onPressed: _saving ? null : () => _save(publish: false),
                      icon: const Icon(Icons.save_outlined),
                      label: const Text('Save draft on this phone'),
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed: _saving ? null : () => _save(publish: true),
                      icon: const Icon(Icons.publish_outlined),
                      label: const Text('Publish result (sync now)'),
                    ),
                    if (_saving) const Padding(
                      padding: EdgeInsets.only(top: 12),
                      child: Center(child: CircularProgressIndicator()),
                    ),
                  ],
                ),
    );
  }
}
