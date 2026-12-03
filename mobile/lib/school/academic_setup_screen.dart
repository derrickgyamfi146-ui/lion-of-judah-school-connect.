// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../auth/school_api_client.dart';
import '../data/school_cache_repository.dart';

/// School-administrator tools for creating academic years, terms, classes
/// and subjects. Every write is submitted to the authenticated school API.
class AcademicSetupScreen extends StatefulWidget {
  const AcademicSetupScreen({
    super.key,
    required this.schoolId,
    required this.api,
  });

  final String schoolId;
  final SchoolApiClient api;

  @override
  State<AcademicSetupScreen> createState() => _AcademicSetupScreenState();
}

class _AcademicSetupScreenState extends State<AcademicSetupScreen> {
  final _yearName = TextEditingController();
  final _yearStart = TextEditingController();
  final _yearEnd = TextEditingController();
  final _termName = TextEditingController();
  final _termStart = TextEditingController();
  final _termEnd = TextEditingController();
  final _className = TextEditingController();
  final _streamName = TextEditingController();
  final _subjectName = TextEditingController();
  final _subjectCode = TextEditingController();

  List<Map<String, Object?>> _years = [];
  List<Map<String, Object?>> _terms = [];
  List<Map<String, Object?>> _subjects = [];
  List<SchoolClassRecord> _classes = [];
  String? _selectedYearId;
  bool _loading = true;
  bool _saving = false;
  String? _loadError;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _yearName.dispose();
    _yearStart.dispose();
    _yearEnd.dispose();
    _termName.dispose();
    _termStart.dispose();
    _termEnd.dispose();
    _className.dispose();
    _streamName.dispose();
    _subjectName.dispose();
    _subjectCode.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final years = await widget.api.fetchAcademicYears(widget.schoolId, includeArchived: true);
      final selected = _selectedYearId != null &&
              years.any((year) => year['id'] == _selectedYearId)
          ? _selectedYearId
          : (years.isNotEmpty ? years.first['id'] as String : null);
      final terms = await widget.api.fetchSchoolTerms(
        widget.schoolId,
        academicYearId: selected,
        includeArchived: true,
      );
      final subjects = await widget.api.fetchSchoolSubjects(widget.schoolId, includeArchived: true);
      final classes = await widget.api.fetchSchoolClasses(widget.schoolId, includeArchived: true);
      if (!mounted) return;
      setState(() {
        _years = years;
        _selectedYearId = selected;
        _terms = terms;
        _subjects = subjects;
        _classes = classes;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = error is SchoolApiException
            ? error.message
            : 'Could not load academic setup. Check your connection and try again.';
      });
    }
  }

  Future<void> _toggleArchive({
    required String type,
    required String id,
    required bool archived,
    required String label,
  }) async {
    final action = archived ? 'reactivate' : 'archive';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('${archived ? 'Reactivate' : 'Archive'} $label?'),
        content: Text(
          archived
              ? 'This record will become available for new school work again. Historical records remain unchanged.'
              : 'This record will be hidden from normal active lists. Historical attendance, results and fee records will remain intact.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(archived ? 'Reactivate' : 'Archive'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _save(() => widget.api.setAcademicRecordArchived(
          schoolId: widget.schoolId,
          recordType: type,
          recordId: id,
          archived: !archived,
        ));
  }

  Widget _archiveAction({
    required String type,
    required String id,
    required bool archived,
    required String label,
  }) => TextButton(
        onPressed: _saving
            ? null
            : () => _toggleArchive(
                  type: type,
                  id: id,
                  archived: archived,
                  label: label,
                ),
        child: Text(archived ? 'Reactivate' : 'Archive'),
      );

  Future<void> _pickDate(TextEditingController controller) async {
    final initial = DateTime.tryParse(controller.text) ?? DateTime.now();
    final selected = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (selected != null) {
      controller.text =
          '${selected.year.toString().padLeft(4, '0')}-${selected.month.toString().padLeft(2, '0')}-${selected.day.toString().padLeft(2, '0')}';
    }
  }

  Future<void> _save(Future<Map<String, Object?>> Function() action) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await action();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Saved successfully.')),
      );
      await _load();
    } catch (error) {
      if (!mounted) return;
      final message = error is SchoolApiException
          ? error.message
          : 'The record could not be saved. Check the details and try again.';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(message)),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _dateField(String label, TextEditingController controller) =>
      TextFormField(
        controller: controller,
        readOnly: true,
        decoration: InputDecoration(
          labelText: label,
          hintText: 'Choose a date',
          suffixIcon: const Icon(Icons.calendar_today_outlined),
          border: const OutlineInputBorder(),
        ),
        onTap: () => _pickDate(controller),
      );

  Widget _yearSelector() {
    if (_years.isEmpty) {
      return const Text('Create an academic year before adding terms or classes.');
    }
    return DropdownButtonFormField<String>(
      initialValue: _selectedYearId,
      decoration: const InputDecoration(
        labelText: 'Academic year',
        border: OutlineInputBorder(),
      ),
      items: _years.map((year) {
        final id = year['id'] as String;
        return DropdownMenuItem<String>(
          value: id,
          child: Text(year['name'] as String? ?? 'Academic year'),
        );
      }).toList(),
      onChanged: _saving
          ? null
          : (value) async {
              setState(() => _selectedYearId = value);
              if (value == null) return;
              try {
                final terms = await widget.api.fetchSchoolTerms(
                  widget.schoolId,
                  academicYearId: value,
                  includeArchived: true,
                );
                if (mounted) setState(() => _terms = terms);
              } catch (_) {
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Could not refresh terms.')),
                  );
                }
              }
            },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Academic setup'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _loadError != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_loadError!, textAlign: TextAlign.center),
                        const SizedBox(height: 12),
                        FilledButton(onPressed: _load, child: const Text('Retry')),
                      ],
                    ),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    const Text(
                      'Set up the school calendar and teaching structure. '
                      'Only a school administrator can create these records.',
                    ),
                    const SizedBox(height: 12),
                    ExpansionTile(
                      initiallyExpanded: _years.isEmpty,
                      leading: const Icon(Icons.calendar_month_outlined),
                      title: const Text('Academic years'),
                      subtitle: Text('${_years.length} recorded'),
                      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                      children: [
                        TextField(
                          controller: _yearName,
                          decoration: const InputDecoration(
                            labelText: 'Year name (e.g. 2026/2027)',
                            border: OutlineInputBorder(),
                          ),
                        ),
                        const SizedBox(height: 10),
                        _dateField('Start date', _yearStart),
                        const SizedBox(height: 10),
                        _dateField('End date', _yearEnd),
                        const SizedBox(height: 12),
                        const SizedBox(height: 12),
                        ..._years.map((year) {
                          final archived = year['archivedAt'] != null;
                          final id = year['id'] as String;
                          final name = year['name'] as String? ?? 'Academic year';
                          return ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(name),
                            subtitle: Text(archived ? 'Archived' : (year['status'] as String? ?? 'Recorded')),
                            trailing: _archiveAction(type: 'academic-years', id: id, archived: archived, label: name),
                          );
                        }),
                        FilledButton.icon(
                          onPressed: _saving
                              ? null
                              : () => _save(() => widget.api.createAcademicYear(
                                    schoolId: widget.schoolId,
                                    name: _yearName.text,
                                    startDate: _yearStart.text,
                                    endDate: _yearEnd.text,
                                  )),
                          icon: const Icon(Icons.add),
                          label: const Text('Create academic year'),
                        ),
                      ],
                    ),
                    ExpansionTile(
                      leading: const Icon(Icons.date_range_outlined),
                      title: const Text('Terms'),
                      subtitle: Text('${_terms.length} in selected year'),
                      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                      children: [
                        _yearSelector(),
                        const SizedBox(height: 10),
                        TextField(
                          controller: _termName,
                          decoration: const InputDecoration(
                            labelText: 'Term name (e.g. Term 1)',
                            border: OutlineInputBorder(),
                          ),
                        ),
                        const SizedBox(height: 10),
                        _dateField('Start date', _termStart),
                        const SizedBox(height: 10),
                        _dateField('End date', _termEnd),
                        const SizedBox(height: 12),
                        const SizedBox(height: 12),
                        ..._terms.map((term) {
                          final archived = term['archivedAt'] != null || term['isActive'] == false;
                          final id = term['id'] as String;
                          final name = term['name'] as String? ?? 'Term';
                          return ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(name),
                            subtitle: Text(archived ? 'Archived' : 'Active'),
                            trailing: _archiveAction(type: 'terms', id: id, archived: archived, label: name),
                          );
                        }),
                        FilledButton.icon(
                          onPressed: _saving || _selectedYearId == null
                              ? null
                              : () => _save(() => widget.api.createSchoolTerm(
                                    schoolId: widget.schoolId,
                                    academicYearId: _selectedYearId!,
                                    name: _termName.text,
                                    startDate: _termStart.text,
                                    endDate: _termEnd.text,
                                  )),
                          icon: const Icon(Icons.add),
                          label: const Text('Create term'),
                        ),
                      ],
                    ),
                    ExpansionTile(
                      leading: const Icon(Icons.class_outlined),
                      title: const Text('Classes'),
                      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                      children: [
                        _yearSelector(),
                        const SizedBox(height: 10),
                        TextField(
                          controller: _className,
                          decoration: const InputDecoration(
                            labelText: 'Class name (e.g. JHS 1)',
                            border: OutlineInputBorder(),
                          ),
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: _streamName,
                          decoration: const InputDecoration(
                            labelText: 'Stream (optional, e.g. A)',
                            border: OutlineInputBorder(),
                          ),
                        ),
                        const SizedBox(height: 12),
                        const SizedBox(height: 12),
                        ..._classes.map((schoolClass) {
                          final archived = !schoolClass.isActive;
                          final name = schoolClass.streamName == null || schoolClass.streamName!.isEmpty
                              ? schoolClass.name
                              : '${schoolClass.name} - ${schoolClass.streamName}';
                          return ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(name),
                            subtitle: Text(archived ? 'Archived' : 'Active'),
                            trailing: _archiveAction(type: 'classes', id: schoolClass.id, archived: archived, label: name),
                          );
                        }),
                        FilledButton.icon(
                          onPressed: _saving || _selectedYearId == null
                              ? null
                              : () => _save(() => widget.api.createSchoolClass(
                                    schoolId: widget.schoolId,
                                    academicYearId: _selectedYearId!,
                                    name: _className.text,
                                    streamName: _streamName.text,
                                  )),
                          icon: const Icon(Icons.add),
                          label: const Text('Create class'),
                        ),
                      ],
                    ),
                    ExpansionTile(
                      leading: const Icon(Icons.menu_book_outlined),
                      title: const Text('Subjects'),
                      subtitle: Text('${_subjects.length} active'),
                      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                      children: [
                        TextField(
                          controller: _subjectName,
                          decoration: const InputDecoration(
                            labelText: 'Subject name',
                            border: OutlineInputBorder(),
                          ),
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: _subjectCode,
                          textCapitalization: TextCapitalization.characters,
                          decoration: const InputDecoration(
                            labelText: 'Subject code (e.g. ENG)',
                            border: OutlineInputBorder(),
                          ),
                        ),
                        const SizedBox(height: 12),
                        const SizedBox(height: 12),
                        ..._subjects.map((subject) {
                          final archived = subject['isActive'] == false;
                          final id = subject['id'] as String;
                          final name = subject['name'] as String? ?? 'Subject';
                          return ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(name),
                            subtitle: Text('${subject['code'] ?? ''} • ${archived ? 'Archived' : 'Active'}'),
                            trailing: _archiveAction(type: 'subjects', id: id, archived: archived, label: name),
                          );
                        }),
                        FilledButton.icon(
                          onPressed: _saving
                              ? null
                              : () => _save(() => widget.api.createSchoolSubject(
                                    schoolId: widget.schoolId,
                                    name: _subjectName.text,
                                    code: _subjectCode.text,
                                  )),
                          icon: const Icon(Icons.add),
                          label: const Text('Create subject'),
                        ),
                      ],
                    ),
                    if (_saving) const LinearProgressIndicator(),
                    const SizedBox(height: 16),
                    const Text(
                      'Records are saved by the school service. If a save fails, '
                      'check the message and try again; no offline draft is created here.',
                      style: TextStyle(fontSize: 12),
                    ),
                  ],
                ),
    );
  }
}
