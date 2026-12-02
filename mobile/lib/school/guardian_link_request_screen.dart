// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../auth/school_api_client.dart';

/// Lets a signed-in guardian request a child link without searching the student
/// directory. The school must verify the relationship before records appear.
class GuardianLinkRequestScreen extends StatefulWidget {
  const GuardianLinkRequestScreen({
    super.key,
    required this.schoolId,
    required this.api,
  });

  final String schoolId;
  final SchoolApiClient api;

  @override
  State<GuardianLinkRequestScreen> createState() => _GuardianLinkRequestScreenState();
}

class _GuardianLinkRequestScreenState extends State<GuardianLinkRequestScreen> {
  final _formKey = GlobalKey<FormState>();
  final _admissionController = TextEditingController();
  final _nameController = TextEditingController();
  List<Map<String, Object?>> _requests = const [];
  bool _loading = true;
  bool _sending = false;
  String? _error;
  String? _notice;

  @override
  void initState() {
    super.initState();
    _loadRequests();
  }

  @override
  void dispose() {
    _admissionController.dispose();
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _loadRequests() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final requests = await widget.api.fetchGuardianLinkRequests(widget.schoolId);
      if (!mounted) return;
      setState(() {
        _requests = requests;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Could not load your requests. Check your connection and try again.';
      });
    }
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate() || _sending) return;
    setState(() {
      _sending = true;
      _notice = null;
      _error = null;
    });
    try {
      final result = await widget.api.createGuardianLinkRequest(
        schoolId: widget.schoolId,
        admissionNumber: _admissionController.text,
        learnerName: _nameController.text,
      );
      if (!mounted) return;
      _admissionController.clear();
      _nameController.clear();
      setState(() {
        _notice = result['message'] is String
            ? result['message'] as String
            : 'Your request was sent to the school for checking.';
      });
      await _loadRequests();
    } on SchoolApiException catch (error) {
      if (!mounted) return;
      setState(() => _error = error.statusCode == 401
          ? 'Your sign-in has expired. Sign in again.'
          : error.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _error = 'The request could not be sent. Check your details and internet connection.');
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  String _statusLabel(String status) {
    switch (status) {
      case 'verified':
        return 'Approved';
      case 'rejected':
        return 'Not approved';
      case 'expired':
        return 'Expired';
      default:
        return 'Waiting for school';
    }
  }

  Color _statusColor(BuildContext context, String status) {
    switch (status) {
      case 'verified':
        return Colors.green.shade700;
      case 'rejected':
      case 'expired':
        return Theme.of(context).colorScheme.error;
      default:
        return Colors.orange.shade800;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Request to link my child'),
        actions: [
          IconButton(
            tooltip: 'Refresh requests',
            onPressed: _loading ? null : _loadRequests,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'Enter the details shown on your child’s school records. The school office will check your request.',
          ),
          const SizedBox(height: 4),
          const Text(
            'Fa wo ba ho nsɛm a ɛwɔ sukuu kyerɛwtohɔ mu. Sukuu adwumayɛbea no bɛhwɛ wo adesrɛ no.',
          ),
          const SizedBox(height: 8),
          const Text(
            'Your child’s results, attendance and fees stay private until the school approves the link.',
          ),
          const SizedBox(height: 4),
          const Text(
            'Wo ba sukuu aba, adesua aba ne sika ho nsɛm bɛkɔ so ayɛ kokoam kosi sɛ sukuu no bɛpene so.',
          ),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextFormField(
                      controller: _admissionController,
                      textCapitalization: TextCapitalization.characters,
                      decoration: const InputDecoration(
                        labelText: 'Child’s admission number / Wo ba admission number',
                        hintText: 'Example: LOJ-001',
                        border: OutlineInputBorder(),
                      ),
                      validator: (value) => value == null || value.trim().isEmpty
                          ? 'Enter the admission number.'
                          : value.trim().length > 64
                              ? 'Admission number is too long.'
                              : null,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _nameController,
                      textCapitalization: TextCapitalization.words,
                      decoration: const InputDecoration(
                        labelText: 'Child’s full name / Wo ba din nyinaa',
                        border: OutlineInputBorder(),
                      ),
                      validator: (value) => value == null || value.trim().isEmpty
                          ? 'Enter your child’s full name.'
                          : value.trim().length > 160
                              ? 'Name is too long.'
                              : null,
                    ),
                    const SizedBox(height: 14),
                    FilledButton.icon(
                      onPressed: _sending ? null : _submit,
                      icon: _sending
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.send_outlined),
                      label: Text(_sending ? 'Sending…' : 'Send request'),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (_notice != null) ...[
            const SizedBox(height: 12),
            Card(
              child: ListTile(
                leading: const Icon(Icons.check_circle_outline, color: Colors.green),
                title: const Text('Request received'),
                subtitle: Text(_notice!),
              ),
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ],
          const SizedBox(height: 20),
          Text('My requests', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 8),
          if (_loading)
            const Center(child: Padding(
              padding: EdgeInsets.all(20),
              child: CircularProgressIndicator(),
            ))
          else if (_requests.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(16),
                child: Text('You have not sent any child-link requests yet.'),
              ),
            )
          else
            ..._requests.map((request) {
              final status = request['status'] as String;
              return Card(
                child: ListTile(
                  title: Text(request['learnerName'] as String),
                  subtitle: Text('Admission number / Admission nɔma: ${request['admissionNumber']}'),
                  trailing: Text(
                    _statusLabel(status),
                    style: TextStyle(
                      color: _statusColor(context, status),
                      fontWeight: FontWeight.w600,
                    ),
                    textAlign: TextAlign.end,
                  ),
                ),
              );
            }),
        ],
      ),
    );
  }
}
