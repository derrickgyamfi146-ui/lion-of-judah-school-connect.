import 'local_database.dart';

/// Coordinates sign-out cleanup without destroying locally queued work.
///
/// Cached server snapshots are disposable and are cleared on sign-out. Drafts
/// and their sync-outbox records are deliberately preserved so a user never
/// loses work merely by signing out or changing accounts.
class LocalDataLifecycleRepository {
  LocalDataLifecycleRepository({LocalDatabase? database})
      : _database = database ?? LocalDatabase.instance;

  final LocalDatabase _database;

  /// Counts queued, failed, and conflicted operations belonging to this user.
  Future<int> outstandingWorkCount({required String userId}) async {
    _requireUserId(userId);
    final db = await _database.database;
    final rows = await db.rawQuery(
      """SELECT COUNT(*) AS total
         FROM sync_outbox
         WHERE actor_user_id = ?
           AND sync_state IN ('pending', 'failed', 'conflict')""",
      [userId],
    );
    final encryptedDraftRows = await db.rawQuery(
      """SELECT COUNT(*) AS total
         FROM encrypted_student_registration_drafts
         WHERE actor_user_id = ?
           AND sync_state = 'pending'""",
      [userId],
    );
    return ((rows.first['total'] as int?) ?? 0) +
        ((encryptedDraftRows.first['total'] as int?) ?? 0);
  }

  /// Removes cached server snapshots but keeps drafts and sync history.
  ///
  /// School-level caches are cleared too because they are not partitioned by
  /// user. This prevents a subsequent account from inheriting another
  /// account's previously downloaded roster or invoice snapshot.
  Future<void> clearCachedData() async {
    final db = await _database.database;
    await db.transaction((txn) async {
      await txn.delete('cached_students');
      await txn.delete('cached_classes');
      await txn.delete('cached_fee_invoices');
      await txn.delete('cached_communications');
      await txn.delete('cached_guardian_data');
      await txn.delete('cached_result_entry_options');
    });
  }

  static void _requireUserId(String userId) {
    if (userId.trim().isEmpty) {
      throw ArgumentError.value(userId, 'userId', 'Must not be empty.');
    }
  }
}
