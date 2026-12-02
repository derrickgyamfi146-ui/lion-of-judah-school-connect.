// ignore_for_file: deprecated_member_use
import 'package:flutter/material.dart';

/// Empty results area. No fictional student, subjects, marks or grades.
class ResultsReportPreviewScreen extends StatelessWidget {
  const ResultsReportPreviewScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Student results')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.assessment_outlined, size: 52),
              const SizedBox(height: 14),
              Text(
                'No results available',
                style: Theme.of(context).textTheme.titleLarge,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              const Text(
                'A parent will see results only after an authorised teacher '
                'enters and publishes the real report for their linked child.',
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
