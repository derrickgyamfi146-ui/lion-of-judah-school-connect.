// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../data/attendance_sync_coordinator.dart';

typedef AttendanceSyncAction = Future<AttendanceSyncSummary> Function();

/// A manual, data-conscious sync action for the currently selected class.
/// Nothing is uploaded until the teacher taps this tile.
class AttendanceSyncTile extends StatefulWidget {
  const AttendanceSyncTile({
    super.key,
    required this.onSync,
  });

  final AttendanceSyncAction onSync;

  @override
  State<AttendanceSyncTile> createState() => _AttendanceSyncTileState();
}

class _AttendanceSyncTileState extends State<AttendanceSyncTile> {
  bool _syncing = false;

  Future<void> _sync() async {
    if (_syncing) return;
    setState(() => _syncing = true);
    try {
      final result = await widget.onSync();
      if (!mounted) return;

      final message = result.submitted == 0
          ? 'No saved attendance is waiting to sync.'
          : 'Sync finished: ${result.synced} synced, '
              '${result.rejected} rejected, '
              '${result.conflicted} conflicts. '
              'Review any items that need attention.';

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(message),
          duration: const Duration(seconds: 5),
        ),
      );
    } on AttendanceSyncException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${error.message} Your saved attendance remains on this phone.',
          ),
          duration: const Duration(seconds: 5),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Could not connect to the school service. Your saved attendance remains on this phone.',
          ),
          duration: Duration(seconds: 5),
        ),
      );
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      child: ListTile(
        leading: const CircleAvatar(
          child: Icon(Icons.cloud_upload_outlined),
        ),
        title: const Text('Sync saved attendance'),
        subtitle: const Text(
          'Uses internet data only when you tap here to send saved registers.',
        ),
        trailing: _syncing
            ? const SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(Icons.sync),
        onTap: _syncing ? null : _sync,
      ),
    );
  }
}
