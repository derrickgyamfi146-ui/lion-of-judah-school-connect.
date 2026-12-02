// ignore_for_file: deprecated_member_use

import 'package:flutter/material.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../data/local_database.dart';

/// Fictional bilingual communication examples and device-only message drafts.
class CommunicationPreviewScreen extends StatefulWidget {
  const CommunicationPreviewScreen({super.key});

  @override
  State<CommunicationPreviewScreen> createState() => _CommunicationPreviewScreenState();
}

class _CommunicationPreviewScreenState extends State<CommunicationPreviewScreen> {
  final _uuid = const Uuid();
  List<Map<String, Object?>> _items = [];
  bool _loading = true;
  String _language = 'English';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<Database> get _db async => LocalDatabase.instance.database;

  Future<void> _load() async {
    try {
      final db = await _db;
      final count = Sqflite.firstIntValue(await db.rawQuery(
        "SELECT COUNT(*) FROM preview_communication_items WHERE item_type = 'notice'",
      )) ?? 0;
      if (count == 0) {
        final now = DateTime.now().toIso8601String();
        await db.insert('preview_communication_items', {
          'id': _uuid.v4(), 'title': 'Parent meeting',
          'body': 'A parent meeting is planned for Friday at 2:00 pm. Please confirm the date with the school office.',
          'language': 'English', 'item_type': 'notice', 'created_at': now,
        });
        await db.insert('preview_communication_items', {
          'id': _uuid.v4(), 'title': 'Awofo nhyiam',
          'body': 'Wɔahyɛ awofo nhyiam ama Fida awia 2:00. Yɛsrɛ mo, monhwɛ da no mu den wɔ sukuu adwumayɛbea.',
          'language': 'Twi', 'item_type': 'notice', 'created_at': now,
        });
      }
      final rows = await db.query('preview_communication_items', orderBy: 'created_at DESC');
      if (!mounted) return;
      setState(() { _items = rows; _loading = false; });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _saveDraft() async {
    final title = TextEditingController();
    final body = TextEditingController();
    var language = _language;
    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, refresh) => AlertDialog(
          title: const Text('Save a message draft'),
          content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: title, decoration: const InputDecoration(labelText: 'Message title')),
            TextField(controller: body, minLines: 3, maxLines: 6,
              decoration: const InputDecoration(labelText: 'Message', alignLabelWithHint: true)),
            DropdownButtonFormField<String>(
              initialValue: language,
              decoration: const InputDecoration(labelText: 'Language'),
              items: const [
                DropdownMenuItem(value: 'English', child: Text('English')),
                DropdownMenuItem(value: 'Twi', child: Text('Twi')),
              ],
              onChanged: (value) => refresh(() => language = value ?? language),
            ),
          ])),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
            FilledButton(onPressed: () {
              if (title.text.trim().isEmpty || body.text.trim().isEmpty) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Enter a title and message.')),
                );
                return;
              }
              Navigator.pop(dialogContext, true);
            }, child: const Text('Save draft')),
          ],
        ),
      ),
    );
    if (result == true && mounted) {
      final db = await _db;
      await db.insert('preview_communication_items', {
        'id': _uuid.v4(), 'title': title.text.trim(), 'body': body.text.trim(),
        'language': language, 'item_type': 'draft',
        'created_at': DateTime.now().toIso8601String(),
      });
      title.dispose();
      body.dispose();
      await _load();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Draft saved on this device. It was not sent.')),
      );
    } else {
      title.dispose();
      body.dispose();
    }
  }

  Future<void> _deleteDraft(String id) async {
    final db = await _db;
    await db.delete('preview_communication_items',
      where: "id = ? AND item_type = 'draft'", whereArgs: [id]);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final visible = _items.where((item) =>
      item['language'] == _language || item['item_type'] == 'draft').toList();
    return Scaffold(
      appBar: AppBar(title: const Text('Communication')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _saveDraft, icon: const Icon(Icons.edit_outlined),
        label: const Text('Write message'),
      ),
      body: _loading ? const Center(child: CircularProgressIndicator()) : Column(children: [
        Container(width: double.infinity, color: const Color(0xFFFFF4D6),
          padding: const EdgeInsets.all(12),
          child: const Text('DEMO PREVIEW • Notices are fictional. Drafts stay on this device and are not sent.',
            textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.w600))),
        Padding(padding: const EdgeInsets.all(16), child: SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'English', label: Text('English')),
            ButtonSegment(value: 'Twi', label: Text('Twi')),
          ],
          selected: {_language},
          onSelectionChanged: (value) => setState(() => _language = value.first),
        )),
        Expanded(child: visible.isEmpty
          ? const Center(child: Text('No messages yet.'))
          : ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 88), children: [
            const Text('School notices and saved drafts',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            ...visible.map((item) {
              final draft = item['item_type'] == 'draft';
              final language = item['language'] as String;
              final titleText = item['title'] as String;
              final bodyText = item['body'] as String;
              final label = draft ? 'Saved draft' : 'Sample notice';
              return Card(child: ListTile(
                leading: Icon(draft ? Icons.drafts_outlined : Icons.campaign_outlined),
                title: Text(titleText),
                subtitle: Padding(padding: const EdgeInsets.only(top: 6),
                  child: Text('$language • $label\n$bodyText')),
                isThreeLine: true,
                trailing: draft ? IconButton(
                  tooltip: 'Delete draft', icon: const Icon(Icons.delete_outline),
                  onPressed: () => _deleteDraft(item['id'] as String),
                ) : null,
              ));
            }),
          ])),
      ]),
    );
  }
}
