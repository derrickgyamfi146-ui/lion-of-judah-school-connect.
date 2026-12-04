// ignore_for_file: deprecated_member_use
import 'package:flutter/material.dart';

import '../auth/school_api_client.dart';
import '../data/guardian_data_cache_repository.dart';
import '../school/school_communications_screen.dart';
import '../school/guardian_link_request_screen.dart';
import '../school/guardian_contact_screen.dart';
import '../voice/school_record_speech.dart';
import '../voice/voice_assistant.dart';
import '../voice/voice_assist_widgets.dart';

/// Guardian-only, read-only fee view. Cached records are partitioned by account.
class GuardianFeeScreen extends StatefulWidget {
  const GuardianFeeScreen({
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
  State<GuardianFeeScreen> createState() => _GuardianFeeScreenState();
}

class _GuardianFeeScreenState extends State<GuardianFeeScreen> {
  final GuardianDataCacheRepository _cache = GuardianDataCacheRepository();
  List<GuardianLinkedChild> _children = const [];
  List<Map<String, Object?>> _invoices = const [];
  List<Map<String, Object?>> _attendance = const [];
  List<Map<String, Object?>> _results = const [];
  String? _selectedStudentId;
  bool _loadingChildren = true;
  bool _loadingInvoices = false;
  bool _offlineChildren = false;
  bool _offlineInvoices = false;
  bool _offlineAttendance = false;
  bool _offlineResults = false;
  VoiceLanguageChoice _voiceLanguage = VoiceLanguageChoice.english;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final cached = await _cache.load(
        userId: widget.userId,
        schoolId: widget.schoolId,
        resource: 'children',
      );
      if (!mounted) return;
      final cachedAttendance = await _cache.load(
        userId: widget.userId,
        schoolId: widget.schoolId,
        resource: 'attendance',
      );
      if (mounted && cachedAttendance.isNotEmpty) {
        setState(() {
          _attendance = cachedAttendance;
          _offlineAttendance = true;
        });
      }
      if (cached.isNotEmpty) {
        setState(() {
          _children = _parseChildren(cached);
          _offlineChildren = true;
          _loadingChildren = false;
        });
        if (_children.isNotEmpty) {
          await _selectChild(_selectedStudentId ?? _children.first.studentId,
              refreshOnline: false);
        }
      }
    } catch (_) {
      // A damaged cache is treated as empty; the authenticated API is retried.
    }

    try {
      final fresh = await widget.api.fetchGuardianChildren(widget.schoolId);
      final rows = fresh.map((child) => <String, Object?>{
        'studentId': child.studentId,
        'studentName': child.studentName,
        'admissionNumber': child.admissionNumber,
      }).toList(growable: false);
      await _cache.save(
        userId: widget.userId,
        schoolId: widget.schoolId,
        resource: 'children',
        items: rows,
      );
      if (!mounted) return;
      final previous = _selectedStudentId;
      setState(() {
        _children = fresh;
        _offlineChildren = false;
        _loadingChildren = false;
        if (!fresh.any((child) => child.studentId == previous)) {
          _selectedStudentId = fresh.isEmpty ? null : fresh.first.studentId;
          _invoices = const [];
        }
      });
      final verifiedIds = fresh.map((child) => child.studentId).toSet();
      final filteredAttendance = _attendance
          .where((row) => verifiedIds.contains(row['studentId']))
          .toList(growable: false);
      await _cache.save(
        userId: widget.userId,
        schoolId: widget.schoolId,
        resource: 'attendance',
        items: filteredAttendance,
      );
      final cachedResults = await _cache.load(
        userId: widget.userId,
        schoolId: widget.schoolId,
        resource: 'results',
      );
      final filteredResults = cachedResults
          .where((row) => verifiedIds.contains(row['studentId']) && row['status'] == 'published')
          .toList(growable: false);
      await _cache.save(
        userId: widget.userId,
        schoolId: widget.schoolId,
        resource: 'results',
        items: filteredResults,
      );
      if (mounted) {
        setState(() {
          _attendance = filteredAttendance;
          _results = filteredResults
              .where((row) => row['studentId'] == _selectedStudentId)
              .map((row) => Map<String, Object?>.from(row)..remove('studentId'))
              .toList(growable: false);
          _offlineResults = _results.isNotEmpty;
        });
      }
      if (_selectedStudentId != null) {
        await _selectChild(_selectedStudentId!, refreshOnline: true);
      }
      try {
        final attendance = await widget.api.fetchGuardianAttendance(widget.schoolId);
        await _cache.save(
          userId: widget.userId,
          schoolId: widget.schoolId,
          resource: 'attendance',
          items: attendance,
        );
        if (mounted) {
          setState(() {
            _attendance = attendance;
            _offlineAttendance = false;
          });
        }
      } catch (_) {
        // Keep the last verified, account-scoped attendance snapshot.
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingChildren = false);
      if (_children.isNotEmpty && _selectedStudentId != null) {
        // Previously verified child links are displayed as last-known data.
        return;
      }
    }
  }

  List<GuardianLinkedChild> _parseChildren(List<Map<String, Object?>> rows) {
    try {
      return rows.map((row) => GuardianLinkedChild(
        studentId: row['studentId'] as String,
        studentName: row['studentName'] as String,
        admissionNumber: row['admissionNumber'] as String,
      )).toList(growable: false);
    } catch (_) {
      return const [];
    }
  }

  Future<void> _selectChild(String studentId, {bool refreshOnline = true}) async {
    if (!_children.any((child) => child.studentId == studentId)) return;
    setState(() {
      _selectedStudentId = studentId;
      _loadingInvoices = true;
      _offlineInvoices = false;
    });

    final cached = await _cache.load(
      userId: widget.userId,
      schoolId: widget.schoolId,
      resource: 'invoices',
    );
    if (!mounted || _selectedStudentId != studentId) return;
    try {
      final childRows = cached.where((row) => row['studentId'] == studentId)
          .map((row) => Map<String, Object?>.from(row)
            ..remove('studentId'))
          .toList(growable: false);
      setState(() {
        _invoices = childRows;
        _offlineInvoices = childRows.isNotEmpty;
        _loadingInvoices = false;
      });
    } catch (_) {
      // Invalid cached data is ignored.
    }

    final cachedResults = await _cache.load(
      userId: widget.userId,
      schoolId: widget.schoolId,
      resource: 'results',
    );
    if (!mounted || _selectedStudentId != studentId) return;
    final childResults = cachedResults
        .where((row) => row['studentId'] == studentId && row['status'] == 'published')
        .map((row) => Map<String, Object?>.from(row)..remove('studentId'))
        .toList(growable: false);
    setState(() {
      _results = childResults;
      _offlineResults = childResults.isNotEmpty;
    });

    if (!refreshOnline) return;
    try {
      final fresh = await widget.api.fetchFeeInvoices(
        widget.schoolId,
        studentId: studentId,
      );
      final verifiedIds = _children.map((child) => child.studentId).toSet();
      final combined = cached.where((row) =>
          row['studentId'] != studentId && verifiedIds.contains(row['studentId'])).toList()
        ..addAll(fresh.map((invoice) => <String, Object?>{
          ...invoice,
          'studentId': studentId,
        }));
      await _cache.save(
        userId: widget.userId,
        schoolId: widget.schoolId,
        resource: 'invoices',
        items: combined,
      );
      if (!mounted || _selectedStudentId != studentId) return;
      setState(() {
        _invoices = fresh;
        _offlineInvoices = false;
        _loadingInvoices = false;
      });
    } catch (_) {
      if (mounted && _selectedStudentId == studentId) {
        setState(() => _loadingInvoices = false);
      }
    }

    try {
      final freshResults = await widget.api.fetchGuardianResults(
        widget.schoolId,
        studentId: studentId,
      );
      final verifiedIds = _children.map((child) => child.studentId).toSet();
      final allCached = await _cache.load(
        userId: widget.userId,
        schoolId: widget.schoolId,
        resource: 'results',
      );
      final combinedResults = allCached.where((row) =>
          row['studentId'] != studentId &&
          verifiedIds.contains(row['studentId']) &&
          row['status'] == 'published').toList()
        ..addAll(freshResults.map((result) => <String, Object?>{
          ...result,
          'studentId': studentId,
        }));
      await _cache.save(
        userId: widget.userId,
        schoolId: widget.schoolId,
        resource: 'results',
        items: combinedResults,
      );
      if (mounted && _selectedStudentId == studentId) {
        setState(() {
          _results = freshResults;
          _offlineResults = false;
        });
      }
    } catch (_) {
      // Keep the last account-scoped published result snapshot while offline.
    }
  }

  Widget _publishedResultCard(Map<String, Object?> result) {
    final score = double.tryParse(result['score']?.toString() ?? '');
    final maximum = double.tryParse(result['maximumScore']?.toString() ?? '');
    final valid = score != null && maximum != null &&
        score.isFinite && maximum.isFinite && maximum > 0 &&
        score >= 0 && score <= maximum;
    final percentage = valid ? score / maximum * 100 : null;
    final comment = result['teacherComment']?.toString().trim() ?? '';

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.assessment_outlined),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    result['subjectName']?.toString() ?? 'Subject',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                VoiceReadAloudButton(
                  text: guardianResultSpeechText(result),
                  language: _voiceLanguage,
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text('${result['assessmentName']?.toString() ?? 'Assessment'} • '
                '${result['termName']?.toString() ?? 'Term'}'),
            const SizedBox(height: 12),
            if (valid) ...[
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Your child’s score'),
                  Text('${score.toStringAsFixed(2)} / ${maximum.toStringAsFixed(2)}',
                      style: const TextStyle(fontWeight: FontWeight.w600)),
                ],
              ),
              const SizedBox(height: 8),
              LinearProgressIndicator(value: percentage! / 100),
              const SizedBox(height: 6),
              Text('${percentage.toStringAsFixed(1)}%'),
            ] else
              const Text('Score details are unavailable. Please contact the school.'),
            if (comment.isNotEmpty) ...[
              const SizedBox(height: 12),
              const Text('Teacher’s comment',
                  style: TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 4),
              Text(comment),
            ],
          ],
        ),
      ),
    );
  }

  int _amount(Object? value) {
    if (value is int) return value;
    if (value is String) return int.tryParse(value) ?? 0;
    if (value is num && value.isFinite) return value.toInt();
    return 0;
  }

  String _money(Object? value) =>
      'GH₵ ${(_amount(value) / 100).toStringAsFixed(2)}';

  List<Map<String, Object?>> get _selectedAttendance =>
      _attendance.where((row) => row['studentId'] == _selectedStudentId).toList();

  int _attendanceCount(String status) =>
      _selectedAttendance.where((row) => row['status'] == status).length;

  Widget _attendanceCountCard(String label, String status, IconData icon) {
    return SizedBox(
      width: 142,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 20),
              const SizedBox(height: 6),
              Text(
                '${_attendanceCount(status)}',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              Text(label),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Parent dashboard'),
        actions: [
          if (widget.onSignOut != null)
            IconButton(
              tooltip: 'Sign out',
              icon: const Icon(Icons.logout),
              onPressed: () => widget.onSignOut!.call(),
            ),
          IconButton(
            tooltip: 'Request child link',
            icon: const Icon(Icons.person_add_alt_1_outlined),
            onPressed: () => Navigator.of(context).push<void>(
              MaterialPageRoute(
                builder: (_) => GuardianLinkRequestScreen(
                  schoolId: widget.schoolId,
                  api: widget.api,
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: 'Contact the school',
            icon: const Icon(Icons.mail_outline),
            onPressed: () => Navigator.of(context).push<void>(
              MaterialPageRoute(
                builder: (_) => GuardianContactScreen(
                  schoolId: widget.schoolId,
                  api: widget.api,
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: 'Refresh',
            onPressed: _load,
            icon: const Icon(Icons.refresh),
          ),
          IconButton(
            tooltip: 'Announcements and homework',
            icon: const Icon(Icons.campaign_outlined),
            onPressed: () => Navigator.of(context).push<void>(
              MaterialPageRoute(
                builder: (_) => SchoolCommunicationsScreen(
                  schoolId: widget.schoolId,
                  userId: widget.userId,
                  api: widget.api,
                ),
              ),
            ),
          ),
        ],
      ),
      body: _loadingChildren && _children.isEmpty
          ? const Center(child: CircularProgressIndicator())
          : _children.isEmpty
              ? const Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Text('No verified children are linked to this account yet. Connect to the internet or ask the school office to verify the parent-child link.'),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    Text(
                      'Your child’s school information',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Choose a child to view their fees, published results and attendance. '
                      'Only children verified by the school are shown here.',
                    ),
                    const SizedBox(height: 12),
                    VoiceLanguagePicker(
                      value: _voiceLanguage,
                      onChanged: (value) => setState(() => _voiceLanguage = value),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Tap the speaker to hear a fee, result or attendance detail. '
                      'Use read-aloud where other people cannot overhear private school information.',
                      style: TextStyle(color: Colors.black54),
                    ),
                    const SizedBox(height: 8),
                    if (_offlineChildren || _offlineInvoices || _offlineAttendance || _offlineResults)
                      const Card(
                        child: ListTile(
                          leading: Icon(Icons.cloud_off_outlined),
                          title: Text('Showing saved information'),
                          subtitle: Text('This may be out of date. Connect to refresh verified links and balances.'),
                        ),
                      ),
                    const Text('Choose your child', style: TextStyle(fontWeight: FontWeight.w600)),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String>(
                      initialValue: _selectedStudentId ?? _children.first.studentId,
                      decoration: const InputDecoration(border: OutlineInputBorder()),
                      items: _children.map((child) => DropdownMenuItem(
                        value: child.studentId,
                        child: Text('${child.studentName} • ${child.admissionNumber}'),
                      )).toList(),
                      onChanged: (value) {
                        if (value != null) _selectChild(value);
                      },
                    ),
                    const SizedBox(height: 16),
                    Card(
                      child: ListTile(
                        leading: const CircleAvatar(
                          child: Icon(Icons.campaign_outlined),
                        ),
                        title: const Text('School messages and homework'),
                        subtitle: const Text(
                          'Read notices from the school and your child’s class. / Kenkan amanneɛ ne adwuma a wɔde ama fie.',
                        ),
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
                    const Text('Fee invoices', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600)),
                    if (_loadingInvoices && _invoices.isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(16),
                        child: Center(child: CircularProgressIndicator()),
                      )
                    else if (_invoices.isEmpty)
                      const Text('There are no issued fee invoices available for this child.')
                    else
                      ..._invoices.map((invoice) => Card(
                        child: ListTile(
                          title: Text(invoice['invoiceNumber'] as String? ?? 'Fee invoice'),
                          subtitle: Text(
                            '${invoice['description'] as String? ?? ''}\n'
                            'Due: ${_money(invoice['amountDuePesewas'])}  •  '
                            'Paid: ${_money(invoice['amountPaidPesewas'])}\n'
                            'Balance: ${_money(invoice['balancePesewas'])}',
                          ),
                          isThreeLine: true,
                          trailing: VoiceReadAloudButton(
                            text: guardianInvoiceSpeechText(
                              invoice,
                              formatMoney: _money,
                            ),
                            language: _voiceLanguage,
                          ),
                        ),
                      )),
                    const SizedBox(height: 20),
                    const Text('Published results', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600)),
                    if (_results.isEmpty)
                      const Text('No published results are available for this child yet.')
                    else
                      ..._results.map(_publishedResultCard),
                    const SizedBox(height: 20),
                    const Text('Attendance summary', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600)),
                    const Text('Counts are based on the attendance records currently available.'),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: VoiceReadAloudButton(
                        text: guardianAttendanceSummarySpeechText(
                          present: _attendanceCount('present'),
                          absent: _attendanceCount('absent'),
                          late: _attendanceCount('late'),
                          excused: _attendanceCount('excused'),
                        ),
                        language: _voiceLanguage,
                        label: 'Read attendance summary',
                      ),
                    ),
                    Wrap(
                      spacing: 4,
                      runSpacing: 4,
                      children: [
                        _attendanceCountCard('Present', 'present', Icons.check_circle_outline),
                        _attendanceCountCard('Absent', 'absent', Icons.cancel_outlined),
                        _attendanceCountCard('Late', 'late', Icons.schedule),
                        _attendanceCountCard('Excused', 'excused', Icons.info_outline),
                      ],
                    ),
                    const SizedBox(height: 8),
                    const Text('Attendance history', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600)),
                    if (_selectedAttendance.isEmpty)
                      const Text('No attendance records are available for this child yet.')
                    else
                      ..._selectedAttendance.map((row) => Card(
                        child: ListTile(
                          leading: Icon(
                            row['status'] == 'present' ? Icons.check_circle_outline :
                            row['status'] == 'late' ? Icons.schedule :
                            row['status'] == 'excused' ? Icons.info_outline :
                            Icons.cancel_outlined,
                          ),
                          title: Text((row['status'] as String).toUpperCase()),
                          subtitle: Text('${row['attendanceDate'] as String}${(row['reason'] as String?)?.isNotEmpty == true ? ' • ${row['reason']}' : ''}'),
                          trailing: VoiceReadAloudButton(
                            text: guardianAttendanceRecordSpeechText(row),
                            language: _voiceLanguage,
                          ),
                        ),
                      )),
                    const SizedBox(height: 12),
                    const Text('This is a read-only view. Contact the school office for payment and receipt confirmation.'),
                  ],
                ),
    );
  }
}
