// ignore_for_file: deprecated_member_use
import 'package:flutter/material.dart';

/// Empty homework area. Assignments appear only after approved school data
/// is connected; this screen creates no sample assignments.
class HomeworkPreviewScreen extends StatelessWidget {
  const HomeworkPreviewScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Homework')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.menu_book_outlined, size: 52),
              const SizedBox(height: 14),
              Text(
                'No homework available',
                style: Theme.of(context).textTheme.titleLarge,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              const Text(
                'Homework will appear here when authorised teachers '
                'add and publish real assignments for the correct class.',
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
