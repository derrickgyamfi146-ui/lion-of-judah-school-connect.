// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../auth/school_api_client.dart';
import '../data/encrypted_student_registration_draft_repository.dart';

/// School-admin admission form. New records are sent to the trusted API;
/// this screen does not create local student records or guardian links.
class StudentAdmissionsScreen extends StatefulWidget {
  const StudentAdmissionsScreen({
    super.key,
    required this.schoolId,
    required this.actorUserId,
    required this.api,
    this.draftRepository,
  });

  final String schoolId;
  final String actorUserId;
  final SchoolApiClient api;
  final EncryptedStudentRegistrationDraftRepository? draftRepository;

  @override
  State<StudentAdmissionsScreen> createState() => _StudentAdmissionsScreenState();
}

class _StudentAdmissionsScreenState extends State<StudentAdmissionsScreen> {
  final _formKey = GlobalKey<FormState>();
  final _admissionNumber = TextEditingController();
  final _displayName = TextEditingController();
  final _draftSearch = TextEditingController();
  List<Map<String, Object?>> _classes = [];
  String? _classId;
  bool _loading = true;
  bool _saving = false;
  bool _loadingDrafts = false;
  List<StudentRegistrationDraft> _pendingDrafts = [];
  String? _syncingDraftId;
  String? _draftError;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadClasses();
    if (widget.draftRepository != null) _loadPendingDrafts();
  }

  @override
  void dispose() {
    _admissionNumber.dispose();
    _displayName.dispose();
    _draftSearch.dispose();
    super.dispose();
  }

  Future<void> _loadClasses() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final classes = await widget.api.fetchSchoolClasses(widget.schoolId);
      if (!mounted) return;
      setState(() {
        _classes = classes
            .where((item) => item.isActive)
            .map((item) => <String, Object?>{
                  'id': item.id,
                  'name': item.name,
                  'streamName': item.streamName,
                })
            .toList(growable: false);
        if (_classId != null && !_classes.any((item) => item['id'] == _classId)) {
          _classId = null;
        }
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Could not load school classes. Check your connection and retry.';
      });
    }
  }

  Future<void> _saveOfflineDraft() async {
    final drafts = widget.draftRepository;
    if (_saving || _syncingDraftId != null || drafts == null ||
        !_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      await drafts.saveDraft(
        schoolId: widget.schoolId,
        actorUserId: widget.actorUserId,
        admissionNumber: _admissionNumber.text,
        displayName: _displayName.text,
        classId: _classId,
      );
      await _loadPendingDrafts();
      if (!mounted) return;
      _admissionNumber.clear();
      _displayName.clear();
      setState(() => _classId = null);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Encrypted draft saved on this phone. It is not yet an official student record.'),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not save the encrypted draft: $error')),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _loadPendingDrafts() async {
    final drafts = widget.draftRepository;
    if (drafts == null) return;
    setState(() {
      _loadingDrafts = true;
      _draftError = null;
    });
    try {
      final items = await drafts.pendingDrafts(
        schoolId: widget.schoolId,
        actorUserId: widget.actorUserId,
      );
      if (!mounted) return;
      setState(() => _pendingDrafts = items);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _draftError =
            'Saved drafts could not be unlocked. Keep this account and phone secure; do not clear app data.';
      });
    } finally {
      if (mounted) setState(() => _loadingDrafts = false);
    }
  }

  Future<void> _syncDraft(StudentRegistrationDraft draft) async {
    final drafts = widget.draftRepository;
    if (_saving || _syncingDraftId != null || drafts == null) return;
    setState(() => _syncingDraftId = draft.id);
    try {
      await widget.api.createSchoolStudent(
        schoolId: draft.schoolId,
        admissionNumber: draft.admissionNumber,
        displayName: draft.displayName,
        classId: draft.classId,
        operationId: draft.operationId,
      );
      await drafts.markAccepted(
        schoolId: draft.schoolId,
        actorUserId: draft.actorUserId,
        operationId: draft.operationId,
      );
      await _loadPendingDrafts();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Student admission submitted successfully. The saved draft is now marked complete.'),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      final message = error is SchoolApiException
          ? error.message
          : 'The draft was not marked complete. Check the connection and try again.';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(message)),
      );
    } finally {
      if (mounted) setState(() => _syncingDraftId = null);
    }
  }

  Future<void> _showDraftDetails(StudentRegistrationDraft draft) async {
    final classRecord = _classes.where((item) => item['id'] == draft.classId);
    final className = draft.classId == null
        ? 'Not assigned yet'
        : classRecord.isEmpty
            ? 'Previously selected class (not currently loaded)'
            : [
                classRecord.first['name'] as String? ?? 'Class',
                if ((classRecord.first['streamName'] as String?)?.isNotEmpty == true)
                  classRecord.first['streamName'] as String,
              ].join(' - ');
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Offline draft details'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(draft.displayName,
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 14),
            const Text('ADMISSION NUMBER',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11)),
            Text(draft.admissionNumber),
            const SizedBox(height: 10),
            const Text('CLASS',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11)),
            Text(className),
            const SizedBox(height: 10),
            const Text('SAVED ON THIS PHONE',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11)),
            Text(draft.createdAt.toLocal().toString().split('.').first),
            const SizedBox(height: 14),
            const Text(
              'This encrypted draft is waiting for school review. It is not an official student record.',
              style: TextStyle(fontSize: 12),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<void> _register() async {
    if (_saving || _syncingDraftId != null || !_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      await widget.api.createSchoolStudent(
        schoolId: widget.schoolId,
        admissionNumber: _admissionNumber.text,
        displayName: _displayName.text,
        classId: _classId,
      );
      if (!mounted) return;
      _admissionNumber.clear();
      _displayName.clear();
      setState(() => _classId = null);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Student admission saved.')),
      );
    } catch (error) {
      if (!mounted) return;
      final message = error is SchoolApiException
          ? error.message
          : 'The student could not be registered. Check the details and try again.';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(message)),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Student admissions'),
        actions: [
          IconButton(
            tooltip: 'Refresh classes',
            onPressed: _loading || _saving ? null : _loadClasses,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Form(
                  key: _formKey,
                  child: ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      if (_error != null) ...[
                        Card(
                          color: Theme.of(context).colorScheme.surfaceContainerHighest,
                          child: ListTile(
                            leading: const Icon(Icons.cloud_off_outlined),
                            title: const Text('Class list is unavailable'),
                            subtitle: Text(_error!),
                            trailing: IconButton(
                              tooltip: 'Retry',
                              onPressed: _saving ? null : _loadClasses,
                              icon: const Icon(Icons.refresh),
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],
                      const Text(
                        'Register a learner using the admission number issued by the school. '
                        'The school administrator is responsible for checking the details.',
                      ),
                      const SizedBox(height: 16),
                      TextFormField(
                        controller: _admissionNumber,
                        textCapitalization: TextCapitalization.characters,
                        maxLength: 40,
                        decoration: const InputDecoration(
                          labelText: 'Admission number',
                          border: OutlineInputBorder(),
                        ),
                        validator: (value) => value == null || value.trim().isEmpty
                            ? 'Enter an admission number.'
                            : null,
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _displayName,
                        textCapitalization: TextCapitalization.words,
                        maxLength: 160,
                        decoration: const InputDecoration(
                          labelText: 'Student full name',
                          border: OutlineInputBorder(),
                        ),
                        validator: (value) => value == null || value.trim().isEmpty
                            ? 'Enter the student name.'
                            : null,
                      ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String?>(
                        initialValue: _classId,
                        decoration: const InputDecoration(
                          labelText: 'Class (optional)',
                          border: OutlineInputBorder(),
                        ),
                        items: [
                          const DropdownMenuItem<String?>(
                            value: null,
                            child: Text('Not assigned yet'),
                          ),
                          ..._classes.map((item) {
                            final id = item['id'] as String;
                            final name = item['name'] as String? ?? 'Class';
                            final stream = item['streamName'] as String?;
                            return DropdownMenuItem<String?>(
                              value: id,
                              child: Text(stream == null || stream.isEmpty
                                  ? name
                                  : '$name - $stream'),
                            );
                          }),
                        ],
                        onChanged: _saving ? null : (value) => setState(() => _classId = value),
                      ),
                      const SizedBox(height: 20),
                      FilledButton.icon(
                        onPressed: _saving ? null : _register,
                        icon: _saving
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.person_add_alt_1),
                        label: Text(_saving ? 'Saving...' : 'Register student'),
                      ),
                      if (widget.draftRepository != null) ...[
                        const SizedBox(height: 10),
                        OutlinedButton.icon(
                          onPressed: _saving ? null : _saveOfflineDraft,
                          icon: const Icon(Icons.lock_outline),
                          label: const Text('Save encrypted offline draft'),
                        ),
                      ],
                      if (widget.draftRepository != null) ...[
                        const SizedBox(height: 22),
                        Row(
                          children: [
                            const Expanded(
                              child: Text(
                                'Saved offline drafts',
                                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                              ),
                            ),
                            IconButton(
                              tooltip: 'Refresh saved drafts',
                              onPressed: _loadingDrafts ? null : _loadPendingDrafts,
                              icon: const Icon(Icons.refresh),
                            ),
                          ],
                        ),
                        const Text(
                          'Encrypted entries waiting on this phone. They are not official student records.',
                          style: TextStyle(fontSize: 12),
                        ),
                        const SizedBox(height: 8),
                        if (_loadingDrafts)
                          const LinearProgressIndicator()
                        else if (_draftError != null)
                          ListTile(
                            leading: const Icon(Icons.lock_outline),
                            title: const Text('Drafts are locked'),
                            subtitle: Text(_draftError!),
                            trailing: IconButton(
                              tooltip: 'Try again',
                              onPressed: _loadPendingDrafts,
                              icon: const Icon(Icons.refresh),
                            ),
                          )
                        else if (_pendingDrafts.isEmpty)
                          const ListTile(
                            leading: Icon(Icons.inbox_outlined),
                            title: Text('No pending drafts'),
                            subtitle: Text('New encrypted drafts will appear here.'),
                          )
                        else ...[
                          TextField(
                            controller: _draftSearch,
                            onChanged: (_) => setState(() {}),
                            decoration: InputDecoration(
                              labelText: 'Find a saved draft',
                              hintText: 'Search name or admission number',
                              prefixIcon: const Icon(Icons.search),
                              suffixIcon: _draftSearch.text.isEmpty
                                  ? null
                                  : IconButton(
                                      tooltip: 'Clear search',
                                      onPressed: () {
                                        _draftSearch.clear();
                                        setState(() {});
                                      },
                                      icon: const Icon(Icons.clear),
                                    ),
                              border: const OutlineInputBorder(),
                            ),
                          ),
                          const SizedBox(height: 8),
                          if (_pendingDrafts.where((draft) {
                            final query = _draftSearch.text.trim().toLowerCase();
                            return query.isEmpty ||
                                draft.displayName.toLowerCase().contains(query) ||
                                draft.admissionNumber.toLowerCase().contains(query);
                          }).isEmpty)
                            const ListTile(
                              leading: Icon(Icons.search_off_outlined),
                              title: Text('No matching drafts'),
                              subtitle: Text('Try another name or admission number.'),
                            )
                          else
                            for (final draft in _pendingDrafts.where((draft) {
                              final query = _draftSearch.text.trim().toLowerCase();
                              return query.isEmpty ||
                                  draft.displayName.toLowerCase().contains(query) ||
                                  draft.admissionNumber.toLowerCase().contains(query);
                            }))
                              Card(
                                child: ListTile(
                                  leading: const CircleAvatar(child: Icon(Icons.lock_outline)),
                                  title: Text(draft.displayName),
                                  subtitle: Text(
                                    'Admission: ${draft.admissionNumber}\\n'
                                    'Saved: ${draft.createdAt.toLocal().toString().split('.').first}',
                                  ),
                                  isThreeLine: true,
                                  trailing: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      IconButton(
                                        tooltip: 'Submit this saved admission',
                                        onPressed: _syncingDraftId == null
                                            ? () => _syncDraft(draft)
                                            : null,
                                        icon: _syncingDraftId == draft.id
                                            ? const SizedBox(
                                                width: 20,
                                                height: 20,
                                                child: CircularProgressIndicator(strokeWidth: 2),
                                              )
                                            : const Icon(Icons.cloud_upload_outlined),
                                      ),
                                      IconButton(
                                        tooltip: 'View saved draft',
                                        onPressed: () => _showDraftDetails(draft),
                                        icon: const Icon(Icons.visibility_outlined),
                                      ),
                                    ],
                                  ),
                                  onTap: () => _showDraftDetails(draft),
                                ),
                              ),
                        ],
                      ],
                      const SizedBox(height: 16),
                      const Text(
                        'Only school administrators can register students.'
                        'Do not enter real learner information until the school has approved the live service and data-handling arrangements.',
                        style: TextStyle(fontSize: 12),
                      ),
                    ],
                  ),
                ),
    );
  }
}
