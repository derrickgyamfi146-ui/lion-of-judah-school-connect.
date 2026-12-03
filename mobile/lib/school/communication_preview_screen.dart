// ignore_for_file: deprecated_member_use
import 'package:flutter/material.dart';

/// Empty communication area. No example notices or invented messages.
class CommunicationPreviewScreen extends StatelessWidget {
  const CommunicationPreviewScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Communication')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.campaign_outlined, size: 52),
              const SizedBox(height: 14),
              Text(
                'No school messages yet',
                style: Theme.of(context).textTheme.titleLarge,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              const Text(
                'Official notices and messages will appear here after '
                'the school connects and approves its communication records.',
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
