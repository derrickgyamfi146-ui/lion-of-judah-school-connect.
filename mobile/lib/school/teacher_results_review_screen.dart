// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../auth/school_api_client.dart';

/// Read-only review of school results. Drafts remain private to authorized
/// school staff; guardians receive only published rows through the API policy.
class TeacherResultsReviewScreen extends StatefulWidget {
  const TeacherResultsReviewScreen({
    super.key,
    required this.schoolId,
    required this.api,
  });

  final String schoolId;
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
                                    status == 'published' ? 'Published' : 'Draft',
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
                  'This screen is for reviewing records. Publishing and editing existing drafts will be added as a separate, permission-checked workflow.',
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
