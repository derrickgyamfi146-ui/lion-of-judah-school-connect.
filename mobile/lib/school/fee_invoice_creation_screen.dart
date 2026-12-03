// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../auth/school_api_client.dart';
import '../data/school_cache_repository.dart';

/// Online-only administrator workflow for issuing an invoice to a real,
/// active student in an active academic year and term.
class FeeInvoiceCreationScreen extends StatefulWidget {
  const FeeInvoiceCreationScreen({
    super.key,
    required this.schoolId,
    required this.api,
  });

  final String schoolId;
  final SchoolApiClient api;

  @override
  State<FeeInvoiceCreationScreen> createState() =>
      _FeeInvoiceCreationScreenState();
}

class _FeeInvoiceCreationScreenState extends State<FeeInvoiceCreationScreen> {
  final _formKey = GlobalKey<FormState>();
  final _description = TextEditingController();
  final _amount = TextEditingController();

  List<Map<String, Object?>> _years = const [];
  List<Map<String, Object?>> _terms = const [];
  final List<CachedStudentRecord> _students = [];
  CachedStudentRecord? _selectedStudent;
  String? _selectedYearId;
  String? _selectedTermId;
  String? _nextStudentCursor;
  String? _dueDate;
  String? _loadError;
  bool _loading = true;
  bool _loadingTerms = false;
  bool _loadingMoreStudents = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _description.dispose();
    _amount.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
      _years = const [];
      _terms = const [];
      _students.clear();
      _selectedStudent = null;
      _selectedYearId = null;
      _selectedTermId = null;
      _nextStudentCursor = null;
    });
    try {
      final years = await widget.api.fetchAcademicYears(widget.schoolId);
      final activeYears = years.where((year) => year['archivedAt'] == null).toList();
      final studentPage = await widget.api.fetchStudentsPage(
        schoolId: widget.schoolId,
        limit: 100,
      );
      final activeStudents = studentPage.students
          .where((student) => student.studentStatus == 'active')
          .toList(growable: false);

      final selectedYearId =
          activeYears.isEmpty ? null : activeYears.first['id'] as String;
      final terms = selectedYearId == null
          ? <Map<String, Object?>>[]
          : await widget.api.fetchSchoolTerms(
              widget.schoolId,
              academicYearId: selectedYearId,
            );
      final activeTerms = terms.where((term) => term['archivedAt'] == null).toList();

      if (!mounted) return;
      setState(() {
        _years = activeYears;
        _selectedYearId = selectedYearId;
        _terms = activeTerms;
        _selectedTermId =
            activeTerms.isEmpty ? null : activeTerms.first['id'] as String;
        _students.addAll(activeStudents);
        _selectedStudent = activeStudents.isEmpty ? null : activeStudents.first;
        _nextStudentCursor = studentPage.nextCursor;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = error is SchoolApiException
            ? error.message
            : 'Could not load students and academic records. Check the connection and try again.';
      });
    }
  }

  Future<void> _changeYear(String? yearId) async {
    if (yearId == null) return;
    setState(() {
      _selectedYearId = yearId;
      _selectedTermId = null;
      _terms = const [];
      _loadingTerms = true;
    });
    try {
      final terms = await widget.api.fetchSchoolTerms(
        widget.schoolId,
        academicYearId: yearId,
      );
      final activeTerms =
          terms.where((term) => term['archivedAt'] == null).toList();
      if (!mounted || _selectedYearId != yearId) return;
      setState(() {
        _terms = activeTerms;
        _selectedTermId =
            activeTerms.isEmpty ? null : activeTerms.first['id'] as String;
        _loadingTerms = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingTerms = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not load terms for that year.')),
      );
    }
  }

  Future<void> _loadMoreStudents(
    BuildContext dialogContext,
    StateSetter updateDialog,
  ) async {
    final cursor = _nextStudentCursor;
    if (cursor == null || _loadingMoreStudents) return;
    setState(() => _loadingMoreStudents = true);
    if (dialogContext.mounted) updateDialog(() {});
    try {
      final page = await widget.api.fetchStudentsPage(
        schoolId: widget.schoolId,
        cursor: cursor,
        limit: 100,
      );
      if (!mounted) return;
      setState(() {
        _students.addAll(page.students.where(
          (student) => student.studentStatus == 'active',
        ));
        _nextStudentCursor = page.nextCursor;
      });
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('More students could not be loaded.')),
        );
      }
    } finally {
      if (mounted) setState(() => _loadingMoreStudents = false);
      if (dialogContext.mounted) updateDialog(() {});
    }
  }

  Future<void> _chooseStudent() async {
    var search = '';
    final selected = await showDialog<CachedStudentRecord>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) {
          final query = search.trim().toLowerCase();
          final filtered = _students.where((student) {
            final name = student.displayName.toLowerCase();
            final admission = student.admissionNumber.toLowerCase();
            return query.isEmpty || name.contains(query) || admission.contains(query);
          }).toList(growable: false);
          return AlertDialog(
            title: const Text('Choose student'),
            content: SizedBox(
              width: double.maxFinite,
              height: 420,
              child: Column(
                children: [
                  TextField(
                    autofocus: true,
                    decoration: const InputDecoration(
                      labelText: 'Search name or admission number',
                      prefixIcon: Icon(Icons.search),
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (value) => setDialogState(() => search = value),
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: filtered.isEmpty
                        ? const Center(child: Text('No matching active students.'))
                        : ListView.builder(
                            itemCount: filtered.length,
                            itemBuilder: (context, index) {
                              final student = filtered[index];
                              return ListTile(
                                title: Text(student.displayName),
                                subtitle: Text(student.admissionNumber),
                                onTap: () => Navigator.of(dialogContext).pop(student),
                              );
                            },
                          ),
                  ),
                  if (_nextStudentCursor != null)
                    TextButton.icon(
                      onPressed: _loadingMoreStudents
                          ? null
                          : () => _loadMoreStudents(dialogContext, setDialogState),
                      icon: _loadingMoreStudents
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.expand_more),
                      label: Text(
                        _loadingMoreStudents ? 'Loading students' : 'Load more students',
                      ),
                    ),
                  Text(
                    '${_students.length} active students loaded',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: const Text('Close'),
              ),
            ],
          );
        },
      ),
    );
    if (selected != null && mounted) {
      setState(() => _selectedStudent = selected);
    }
  }

  Future<void> _pickDueDate() async {
    final initial = _dueDate == null ? DateTime.now() : DateTime.parse(_dueDate!);
    final selected = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (selected != null) {
      setState(() {
        _dueDate =
            '${selected.year.toString().padLeft(4, '0')}-${selected.month.toString().padLeft(2, '0')}-${selected.day.toString().padLeft(2, '0')}';
      });
    }
  }

  int? _amountInPesewas(String value) {
    final normalized = value.trim();
    if (!RegExp(r'^\d+(?:\.\d{1,2})?$').hasMatch(normalized)) return null;
    final parts = normalized.split('.');
    final whole = int.tryParse(parts.first);
    if (whole == null) return null;
    final fraction = parts.length == 1 ? 0 : int.parse(parts[1].padRight(2, '0'));
    final amount = whole * 100 + fraction;
    return amount > 9007199254740991 ? null : amount;
  }

  Future<void> _issue() async {
    if (_saving || !_formKey.currentState!.validate()) return;
    final student = _selectedStudent;
    final yearId = _selectedYearId;
    final termId = _selectedTermId;
    final amount = _amountInPesewas(_amount.text);
    if (student == null || yearId == null || termId == null || amount == null || amount < 1) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Choose a student, active year and term, and enter a valid amount.')),
      );
      return;
    }
    setState(() => _saving = true);
    try {
      await widget.api.createFeeInvoice(
        schoolId: widget.schoolId,
        studentId: student.id,
        academicYearId: yearId,
        termId: termId,
        description: _description.text,
        amountDuePesewas: amount,
        dueDate: _dueDate,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Invoice issued successfully by the school server.')),
      );
      Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) return;
      final message = error is SchoolApiException
          ? error.message
          : 'The invoice was not issued. Check the details and try again.';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String _yearName(Map<String, Object?> year) =>
      year['name'] as String? ?? 'Academic year';
  String _termName(Map<String, Object?> term) =>
      term['name'] as String? ?? 'Term';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Issue fee invoice'),
        actions: [
          IconButton(
            tooltip: 'Refresh students and terms',
            onPressed: _loading || _saving ? null : _load,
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
              : Form(
                  key: _formKey,
                  child: ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      const Text(
                        'Create an official fee invoice for one active student. '
                        'The server checks the school, academic year and term before issuing it.',
                      ),
                      const SizedBox(height: 16),
                      OutlinedButton.icon(
                        onPressed: _saving || (_students.isEmpty && _nextStudentCursor == null) ? null : _chooseStudent,
                        icon: const Icon(Icons.person_search_outlined),
                        label: Text(
                          _selectedStudent == null
                              ? 'Choose student'
                              : '${_selectedStudent!.displayName} • ${_selectedStudent!.admissionNumber}',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (_students.isEmpty)
                        const Padding(
                          padding: EdgeInsets.only(top: 8),
                          child: Text('No active students are available. Register or reactivate a student first.'),
                        ),
                      const SizedBox(height: 16),
                      DropdownButtonFormField<String>(
                        initialValue: _selectedYearId,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Academic year',
                          border: OutlineInputBorder(),
                        ),
                        items: _years.map((year) {
                          final id = year['id'] as String;
                          return DropdownMenuItem(
                            value: id,
                            child: Text(_yearName(year)),
                          );
                        }).toList(),
                        onChanged: _saving ? null : _changeYear,
                      ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                        initialValue: _selectedTermId,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Term',
                          border: OutlineInputBorder(),
                        ),
                        items: _terms.map((term) {
                          final id = term['id'] as String;
                          return DropdownMenuItem(
                            value: id,
                            child: Text(_termName(term)),
                          );
                        }).toList(),
                        onChanged: _saving || _loadingTerms || _terms.isEmpty
                            ? null
                            : (value) => setState(() => _selectedTermId = value),
                      ),
                      if (_years.isEmpty)
                        const Padding(
                          padding: EdgeInsets.only(top: 8),
                          child: Text('Create an active academic year before issuing invoices.'),
                        ),
                      if (_selectedYearId != null && !_loadingTerms && _terms.isEmpty)
                        const Padding(
                          padding: EdgeInsets.only(top: 8),
                          child: Text('Create an active term in the selected academic year first.'),
                        ),
                      const SizedBox(height: 16),
                      TextFormField(
                        controller: _description,
                        maxLength: 240,
                        decoration: const InputDecoration(
                          labelText: 'Invoice description',
                          hintText: 'e.g. Term 1 tuition',
                          border: OutlineInputBorder(),
                        ),
                        validator: (value) {
                          final text = value?.trim() ?? '';
                          if (text.isEmpty || text.length > 240) {
                            return 'Enter a description from 1 to 240 characters.';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 8),
                      TextFormField(
                        controller: _amount,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: const InputDecoration(
                          labelText: 'Amount due (GH₵)',
                          hintText: 'e.g. 1500.00',
                          prefixText: 'GH₵ ',
                          border: OutlineInputBorder(),
                        ),
                        validator: (value) {
                          final amount = _amountInPesewas(value ?? '');
                          if (amount == null || amount < 1) {
                            return 'Enter an amount with up to 2 decimal places.';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                        onPressed: _saving ? null : _pickDueDate,
                        icon: const Icon(Icons.calendar_today_outlined),
                        label: Text(_dueDate == null ? 'Choose due date (optional)' : 'Due date: $_dueDate'),
                      ),
                      if (_dueDate != null)
                        Align(
                          alignment: Alignment.centerRight,
                          child: TextButton(
                            onPressed: _saving ? null : () => setState(() => _dueDate = null),
                            child: const Text('Clear due date'),
                          ),
                        ),
                      const SizedBox(height: 20),
                      FilledButton.icon(
                        onPressed: _saving || _years.isEmpty || _terms.isEmpty || _selectedStudent == null
                            ? null
                            : _issue,
                        icon: _saving
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.receipt_long_outlined),
                        label: Text(_saving ? 'Issuing invoice' : 'Issue invoice'),
                      ),
                      const SizedBox(height: 16),
                      const Text(
                        'Invoices are issued online. This screen does not invent payment status or transfer money.',
                      ),
                    ],
                  ),
                ),
    );
  }
}
