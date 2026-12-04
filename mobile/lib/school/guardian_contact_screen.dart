// This screen uses Flutter's standard Material widgets; keep this import until
// the replacement Material UI package is adopted across the app.
// ignore_for_file: deprecated_member_use

import 'package:flutter/material.dart';

import '../auth/school_api_client.dart';
import '../voice/voice_assistant.dart';
import '../voice/voice_assist_widgets.dart';

/// A guardian can send a private in-app request to the school and read its reply.
class GuardianContactScreen extends StatefulWidget {
  const GuardianContactScreen({
    super.key,
    required this.schoolId,
    required this.api,
  });

  final String schoolId;
  final SchoolApiClient api;

  @override
  State<GuardianContactScreen> createState() => _GuardianContactScreenState();
}

class _GuardianContactScreenState extends State<GuardianContactScreen> {
  final _formKey = GlobalKey<FormState>();
  final _subject = TextEditingController();
  final _message = TextEditingController();
  late Future<List<Map<String, Object?>>> _requests;
  bool _sending = false;
  VoiceLanguageChoice _voiceLanguage = VoiceLanguageChoice.english;

  @override
  void initState() {
    super.initState();
    _requests = widget.api.fetchGuardianContactRequests(widget.schoolId);
  }

  @override
  void dispose() {
    _subject.dispose();
    _message.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (!_formKey.currentState!.validate() || _sending) return;
    setState(() => _sending = true);
    try {
      await widget.api.createGuardianContactRequest(
        schoolId: widget.schoolId,
        subject: _subject.text.trim(),
        message: _message.text.trim(),
      );
      if (!mounted) return;
      _subject.clear();
      _message.clear();
      setState(() {
        _requests = widget.api.fetchGuardianContactRequests(widget.schoolId);
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Your message has been sent to the school.')),
      );
    } on SchoolApiException catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.message)));
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not send. Check your internet connection and try again.')),
      );
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Contact the school')),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Card(child: Padding(
          padding: EdgeInsets.all(16),
          child: Text(
            'Send a private message to the school office. The school will reply here. '
            'This uses internet data, but it does not send SMS. / Fa data na fa nkra kɔ sukuu adwumayɛbea hɔ; ɛnyɛ SMS. '
            'Sukuu no bɛsan akyerɛw wo wɔ ha.',
          ),
        )),
        const SizedBox(height: 12),
        VoiceLanguagePicker(
          value: _voiceLanguage,
          onChanged: (value) => setState(() => _voiceLanguage = value),
        ),
        const SizedBox(height: 8),
        const Text(
          'Use the microphone to dictate. Check the words before sending. / Fa makrofon no ka kasa kyerɛw; hwɛ nsɛm no ansa na wode akɔ.',
          style: TextStyle(color: Colors.black54),
        ),
        const SizedBox(height: 8),
        Form(
          key: _formKey,
          child: Column(
            children: [
              TextFormField(
                controller: _subject,
                maxLength: 120,
                decoration: InputDecoration(
                  labelText: 'What is this about? / Asɛm no fa ho',
                  suffixIcon: VoiceDictationButton(
                    controller: _subject,
                    language: _voiceLanguage,
                    tooltip: 'Speak subject',
                  ),
                ),
                validator: (value) => value == null || value.trim().isEmpty ? 'Enter a subject.' : null,
              ),
              TextFormField(
                controller: _message,
                maxLength: 4000,
                minLines: 3,
                maxLines: 6,
                decoration: InputDecoration(
                  labelText: 'Your message / Wo nkra',
                  suffixIcon: VoiceDictationButton(
                    controller: _message,
                    language: _voiceLanguage,
                    tooltip: 'Speak message',
                  ),
                ),
                validator: (value) => value == null || value.trim().isEmpty ? 'Enter your message.' : null,
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _sending ? null : _send,
                  icon: const Icon(Icons.send_outlined),
                  label: Text(_sending ? 'Sending…' : 'Send to school'),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),
        Text('Your messages / Wo nkra', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 8),
        FutureBuilder<List<Map<String, Object?>>>(
          future: _requests,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) return const LinearProgressIndicator();
            if (snapshot.hasError) {
              return Card(child: ListTile(
                title: const Text('Could not load messages.'),
                trailing: IconButton(
                  tooltip: 'Retry',
                  icon: const Icon(Icons.refresh),
                  onPressed: () => setState(() => _requests = widget.api.fetchGuardianContactRequests(widget.schoolId)),
                ),
              ));
            }
            final items = snapshot.data ?? const [];
            if (items.isEmpty) return const Text('You have not sent a message yet.');
            return Column(
              children: items.map((item) => Card(
                child: ListTile(
                  title: Text(item['subject'] as String),
                  subtitle: Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(item['message'] as String),
                        const SizedBox(height: 8),
                        Text('Status: ${item['status']}'),
                        if (item['staffReply'] is String) ...[
                          const Divider(),
                          const Text('School reply', style: TextStyle(fontWeight: FontWeight.bold)),
                          Text(item['staffReply'] as String),
                        ],
                      ],
                    ),
                  ),
                  isThreeLine: true,
                  trailing: VoiceReadAloudButton(
                    text: '${item['subject']} . ${item['message']} . ${item['staffReply'] ?? ''}',
                    language: _voiceLanguage,
                  ),
                ),
              )).toList(),
            );
          },
        ),
      ],
    ),
  );
}

/// School administrators can review parent requests and send replies in-app.
class SchoolContactInboxScreen extends StatefulWidget {
  const SchoolContactInboxScreen({
    super.key,
    required this.schoolId,
    required this.api,
  });

  final String schoolId;
  final SchoolApiClient api;

  @override
  State<SchoolContactInboxScreen> createState() => _SchoolContactInboxScreenState();
}

class _SchoolContactInboxScreenState extends State<SchoolContactInboxScreen> {
  late Future<List<Map<String, Object?>>> _requests;
  bool _busy = false;
  VoiceLanguageChoice _voiceLanguage = VoiceLanguageChoice.english;

  @override
  void initState() {
    super.initState();
    _requests = widget.api.fetchGuardianContactRequests(widget.schoolId);
  }

  Future<void> _reply(Map<String, Object?> item) async {
    final controller = TextEditingController();
    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Reply to parent'),
        content: TextField(
          controller: controller,
          autofocus: true,
          minLines: 3,
          maxLines: 6,
          maxLength: 4000,
          decoration: InputDecoration(
            labelText: 'School reply',
            suffixIcon: VoiceDictationButton(
              controller: controller,
              language: _voiceLanguage,
              tooltip: 'Speak school reply',
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: const Text('Send reply'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (result == null || result.isEmpty || !mounted || _busy) return;
    setState(() => _busy = true);
    try {
      await widget.api.replyToGuardianContactRequest(
        schoolId: widget.schoolId,
        requestId: item['requestId'] as String,
        staffReply: result,
      );
      if (!mounted) return;
      setState(() => _requests = widget.api.fetchGuardianContactRequests(widget.schoolId));
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Reply sent to parent.')));
    } on SchoolApiException catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.message)));
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Could not send the reply.')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Parent contact inbox'),
      actions: [
        PopupMenuButton<VoiceLanguageChoice>(
          tooltip: 'Read-aloud language',
          onSelected: (value) => setState(() => _voiceLanguage = value),
          itemBuilder: (_) => const [
            PopupMenuItem(
              value: VoiceLanguageChoice.english,
              child: Text('Read aloud in English'),
            ),
            PopupMenuItem(
              value: VoiceLanguageChoice.twi,
              child: Text('Read aloud in Twi'),
            ),
          ],
        ),
        IconButton(
          tooltip: 'Refresh',
          onPressed: () => setState(() => _requests = widget.api.fetchGuardianContactRequests(widget.schoolId)),
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: FutureBuilder<List<Map<String, Object?>>>(
      future: _requests,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator());
        if (snapshot.hasError) return const Center(child: Text('Could not load the parent inbox.'));
        final items = snapshot.data ?? const [];
        if (items.isEmpty) return const Center(child: Text('There are no parent messages yet.'));
        return ListView.builder(
          padding: const EdgeInsets.all(12),
          itemCount: items.length,
          itemBuilder: (context, index) {
            final item = items[index];
            final open = item['status'] == 'open';
            return Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(item['subject'] as String, style: Theme.of(context).textTheme.titleMedium),
                    Text('From: ${item['guardianName'] ?? 'Parent'}'),
                    const SizedBox(height: 8),
                    Text(item['message'] as String),
                    const SizedBox(height: 8),
                    Text('Status: ${item['status']}'),
                    if (item['staffReply'] is String) ...[
                      const Divider(),
                      const Text('Previous reply', style: TextStyle(fontWeight: FontWeight.bold)),
                      Text(item['staffReply'] as String),
                    ],
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        VoiceReadAloudButton(
                          text: '${item['subject']} . ${item['message']} . ${item['staffReply'] ?? ''}',
                          language: _voiceLanguage,
                        ),
                        if (open)
                          Align(
                            alignment: Alignment.centerRight,
                            child: FilledButton.icon(
                          onPressed: _busy ? null : () => _reply(item),
                          icon: const Icon(Icons.reply),
                              label: const Text('Reply'),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    ),
  );
}