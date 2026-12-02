// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../auth/school_api_client.dart';

/// Read-only review of school results. Drafts remain private to authorized
/// school staff; guardians receive only published rows through the API policy.
class TeacherResultsReviewScreen extends StatefulWidget {
  const TeacherResultsReviewScreen({
    super.key,
    required this.schoolId,
    required this.currentUserId,
    required this.api,
  });

  final String schoolId;
  final String currentUserId;
  final SchoolApiClient api;

  @override
  State<TeacherResultsReviewScreen> createState() =>
      _TeacherResultsReviewScreenState();
}

class _TeacherResultsReviewScreenState
    extends State<TeacherResultsReviewScreen> {
  late Future<List<Map<String, Object?>>> _results;
  String _filter = 'all';

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    setState(() {
      _results = widget.api.fetchSchoolResults(widget.schoolId);
    });
  }

  Future<void> _editDraft(Map<String, Object?> row) async {
    final assessment = TextEditingController(text: row['assessmentName']?.toString() ?? '');
    final score = TextEditingController(text: row['score']?.toString() ?? '');
    final maximum = TextEditingController(text: row['maximumScore']?.toString() ?? '');
    final comment = TextEditingController(text: row['teacherComment']?.toString() ?? '');
    bool? publish;
    try {
      publish = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Edit result draft'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(controller: assessment, decoration: const InputDecoration(labelText: 'Assessment name')),
                TextField(controller: score, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Score')),
                TextField(controller: maximum, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Maximum score')),
                TextField(controller: comment, maxLines: 3, decoration: const InputDecoration(labelText: 'Teacher comment')),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Cancel')),
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Save draft')),
            FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Publish')),
          ],
        ),
      );
      if (publish == null || !mounted) return;
      final parsedScore = double.tryParse(score.text.trim());
      final parsedMaximum = double.tryParse(maximum.text.trim());
      if (assessment.text.trim().isEmpty || parsedScore == null || parsedMaximum == null ||
          !parsedScore.isFinite || !parsedMaximum.isFinite || parsedScore < 0 ||
          parsedMaximum <= 0 || parsedScore > parsedMaximum) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Enter a valid assessment name and score.')),
        );
        return;
      }
      try {
        await widget.api.updateStudentResult(
          schoolId: widget.schoolId,
          resultId: row['id'].toString(),
          assessmentName: assessment.text,
          score: parsedScore,
          maximumScore: parsedMaximum,
          teacherComment: comment.text,
          publish: publish,
        );
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(publish ? 'Result published.' : 'Draft saved.')),
        );
        _load();
      } catch (error) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not update this draft: $error')),
        );
      }
    } finally {
      assessment.dispose();
      score.dispose();
      maximum.dispose();
      comment.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Review student results'),
        actions: [
          IconButton(
            tooltip: 'Refresh results',
            onPressed: _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: FutureBuilder<List<Map<String, Object?>>>(
        future: _results,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      'Results could not be loaded. Connect to the internet and try again.',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: _load,
                      child: const Text('Try again'),
                    ),
                  ],
                ),
              ),
            );
          }
          final all = snapshot.data ?? const <Map<String, Object?>>[];
          final rows = all.where((row) =>
              _filter == 'all' || row['status'] == _filter).toList();
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.all(12),
                child: SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'all', label: Text('All')),
                    ButtonSegment(value: 'draft', label: Text('Drafts')),
                    ButtonSegment(value: 'published', label: Text('Published')),
                  ],
                  selected: {_filter},
                  onSelectionChanged: (selection) =>
                      setState(() => _filter = selection.first),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    '${rows.length} result records',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              ),
              Expanded(
                child: rows.isEmpty
                    ? const Center(
                        child: Text('No results in this section yet.'),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.all(12),
                        itemCount: rows.length,
                        separatorBuilder: (_, __) =>
                            const SizedBox(height: 8),
                        itemBuilder: (context, index) {
                          final row = rows[index];
                          final score = row['score'].toString();
                          final maximum = row['maximumScore'].toString();
                          final status = row['status'].toString();
                          final isOwnDraft = row['recordedBy'] == widget.currentUserId;
                          final canEdit = status == 'draft' && isOwnDraft;
                          return Card(
                            child: ListTile(
                              title: Text(
                                row['studentName'].toString(),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              subtitle: Padding(
                                padding: const EdgeInsets.only(top: 6),
                                child: Text(
                                  '${row['subjectName']} • ${row['termName']}\n'
                                  '${row['assessmentName']}',
                                ),
                              ),
                              isThreeLine: true,
                              onTap: canEdit ? () => _editDraft(row) : null,
                              trailing: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text(
                                    '$score / $maximum',
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleSmall,
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    status == 'published'
                                        ? 'Published'
                                        : (isOwnDraft ? 'Your draft' : 'Other staff draft'),
                                    style: Theme.of(context).textTheme.labelSmall,
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
              ),
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 4, 16, 12),
                child: Text(
                  'You can edit or publish only drafts you created. Other staff drafts and published results are read-only.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
