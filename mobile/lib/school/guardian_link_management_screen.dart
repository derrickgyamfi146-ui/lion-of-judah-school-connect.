// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../auth/school_api_client.dart';

/// School-administrator queue for reviewing pending guardian-child links.
/// IDs are shown explicitly because names are not returned by this endpoint.
class GuardianLinkManagementScreen extends StatefulWidget {
  const GuardianLinkManagementScreen({
    super.key,
    required this.schoolId,
    required this.api,
  });

  final String schoolId;
  final SchoolApiClient api;

  @override
  State<GuardianLinkManagementScreen> createState() =>
      _GuardianLinkManagementScreenState();
}

class _GuardianLinkManagementScreenState
    extends State<GuardianLinkManagementScreen> {
  late Future<List<Map<String, Object?>>> _pending;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _pending = widget.api.fetchPendingGuardianLinks(widget.schoolId);
  }

  Future<void> _refresh() async {
    setState(() {
      _pending = widget.api.fetchPendingGuardianLinks(widget.schoolId);
    });
    await _pending;
  }

  Future<void> _decide(Map<String, Object?> item, String decision) async {
    final linkId = item['linkId'] as String;
    final guardianId = item['guardianUserId'] as String;
    final studentId = item['studentId'] as String;
    final approved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(decision == 'verified' ? 'Verify guardian link?' : 'Reject guardian link?'),
        content: Text(
          'Guardian ID: $guardianId\nStudent ID: $studentId\n\n'
          'Only continue after checking these IDs against the school’s official records.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(decision == 'verified' ? 'Verify' : 'Reject'),
          ),
        ],
      ),
    );
    if (approved != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await widget.api.decideGuardianLink(
        schoolId: widget.schoolId,
        linkId: linkId,
        decision: decision,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(decision == 'verified' ? 'Guardian link verified.' : 'Guardian link rejected.')),
      );
      setState(() {
        _pending = widget.api.fetchPendingGuardianLinks(widget.schoolId);
      });
    } catch (error) {
      if (!mounted) return;
      final message = error is SchoolApiException
          ? error.message
          : 'The request could not be updated. Please try again.';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Guardian verification'),
        actions: [
          IconButton(
            tooltip: 'Refresh requests',
            onPressed: _busy ? null : () => _refresh(),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: FutureBuilder<List<Map<String, Object?>>>(
        future: _pending,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            final message = snapshot.error is SchoolApiException
                ? (snapshot.error as SchoolApiException).message
                : 'Could not load guardian requests. Check your connection and try again.';
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(message, textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    OutlinedButton(onPressed: _refresh, child: const Text('Try again')),
                  ],
                ),
              ),
            );
          }
          final items = snapshot.data ?? const <Map<String, Object?>>[];
          if (items.isEmpty) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text('There are no pending guardian requests.', textAlign: TextAlign.center),
              ),
            );
          }
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              const Text(
                'Check each guardian and student ID against official school records before making a decision. A verified link allows that guardian to see the child’s authorized information.',
              ),
              const SizedBox(height: 12),
              ...items.map((item) => Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Pending request', style: TextStyle(fontWeight: FontWeight.bold)),
                      const SizedBox(height: 8),
                      SelectableText('Guardian ID: ${item['guardianUserId']}'),
                      SelectableText('Student ID: ${item['studentId']}'),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        children: [
                          OutlinedButton(
                            onPressed: _busy ? null : () => _decide(item, 'rejected'),
                            child: const Text('Reject'),
                          ),
                          FilledButton(
                            onPressed: _busy ? null : () => _decide(item, 'verified'),
                            child: const Text('Verify'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              )),
            ],
          );
        },
      ),
    );
  }
}
