// ignore_for_file: deprecated_member_use
import 'package:flutter/material.dart';

/// A clearly labelled, fictional guardian report-card preview.
/// It never reads or writes real student records.
class ResultsReportPreviewScreen extends StatefulWidget {
  const ResultsReportPreviewScreen({super.key});

  @override
  State<ResultsReportPreviewScreen> createState() =>
      _ResultsReportPreviewScreenState();
}

class _ResultsReportPreviewScreenState
    extends State<ResultsReportPreviewScreen> {
  static const _terms = ['First Term', 'Second Term', 'Third Term'];
  String _term = _terms.first;

  static const _firstTerm = <_SubjectMark>[
    _SubjectMark('English Language', 78, 100),
    _SubjectMark('Mathematics', 84, 100),
    _SubjectMark('Integrated Science', 72, 100),
    _SubjectMark('Social Studies', 81, 100),
    _SubjectMark('ICT', 90, 100),
    _SubjectMark('Twi', 76, 100),
  ];

  static const _secondTerm = <_SubjectMark>[
    _SubjectMark('English Language', 82, 100),
    _SubjectMark('Mathematics', 79, 100),
    _SubjectMark('Integrated Science', 85, 100),
    _SubjectMark('Social Studies', 80, 100),
    _SubjectMark('ICT', 94, 100),
    _SubjectMark('Twi', 83, 100),
  ];

  static const _thirdTerm = <_SubjectMark>[
    _SubjectMark('English Language', 86, 100),
    _SubjectMark('Mathematics', 88, 100),
    _SubjectMark('Integrated Science', 87, 100),
    _SubjectMark('Social Studies', 84, 100),
    _SubjectMark('ICT', 96, 100),
    _SubjectMark('Twi', 85, 100),
  ];

  List<_SubjectMark> get _marks => switch (_term) {
        'Second Term' => _secondTerm,
        'Third Term' => _thirdTerm,
        _ => _firstTerm,
      };

  double get _average =>
      _marks.fold<double>(0, (sum, mark) => sum + mark.score) / _marks.length;

  String _grade(double score) {
    if (score >= 80) return 'A';
    if (score >= 70) return 'B';
    if (score >= 60) return 'C';
    if (score >= 50) return 'D';
    return 'E';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Student results')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            color: const Color(0xFFFFF4D6),
            elevation: 0,
            child: const Padding(
              padding: EdgeInsets.all(14),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.info_outline, color: Color(0xFF785600)),
                  SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'DEMO REPORT CARD — all names and marks below are fictional examples, not real school results.',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            elevation: 0,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('LION OF JUDAH INTERNATIONAL SCHOOL',
                      style: TextStyle(fontWeight: FontWeight.bold, letterSpacing: .3)),
                  const SizedBox(height: 14),
                  const Text('Sample Student', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 4),
                  const Text('Class: JHS 2  •  Admission No: DEMO-001'),
                  const SizedBox(height: 14),
                  DropdownButtonFormField<String>(
                    value: _term,
                    decoration: const InputDecoration(
                      labelText: 'Academic term',
                      border: OutlineInputBorder(),
                    ),
                    items: _terms.map((term) =>
                      DropdownMenuItem(value: term, child: Text(term))).toList(),
                    onChanged: (value) {
                      if (value != null) setState(() => _term = value);
                    },
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            elevation: 0,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Overall average'),
                        const SizedBox(height: 4),
                        Text('${_average.toStringAsFixed(1)}%',
                            style: const TextStyle(fontSize: 30, fontWeight: FontWeight.bold)),
                      ],
                    ),
                  ),
                  CircleAvatar(
                    radius: 28,
                    backgroundColor: const Color(0xFFE9EEF5),
                    child: Text(_grade(_average),
                        style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 6),
            child: Text('Subject performance',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          ),
          ..._marks.map((mark) => Card(
                elevation: 0,
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(child: Text(mark.subject,
                              style: const TextStyle(fontWeight: FontWeight.w600))),
                          Text('${mark.score}/${mark.maximum}  •  ${_grade(mark.score.toDouble())}',
                              style: const TextStyle(fontWeight: FontWeight.bold)),
                        ],
                      ),
                      const SizedBox(height: 9),
                      LinearProgressIndicator(value: mark.score / mark.maximum),
                    ],
                  ),
                ),
              )),
          const SizedBox(height: 12),
          const Card(
            elevation: 0,
            child: Padding(
              padding: EdgeInsets.all(14),
              child: Text(
                'In the live school system, only results approved and published by authorized teachers will appear here. Parents will see only their linked child’s published report.',
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SubjectMark {
  const _SubjectMark(this.subject, this.score, this.maximum);
  final String subject;
  final int score;
  final int maximum;
}
