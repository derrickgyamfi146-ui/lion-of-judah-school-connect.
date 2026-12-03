import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path/path.dart' as p;

/// Checkpoints let Android integration tests simulate a process stop after a
/// durable journal write or an atomic file rename.
enum PromotionCheckpoint {
  journalCommitted,
  originalMovedToBackup,
  encryptedFilePromoted,
}

typedef PromotionInterruptionHook =
    Future<void> Function(PromotionCheckpoint checkpoint);

/// Persistent storage boundary for the small promotion journal.
abstract interface class MigrationJournalStore {
  Future<String?> read();
  Future<void> write(String value);
}

/// Production-shaped adapter used only by this isolated POC package.
class FlutterSecureMigrationJournalStore implements MigrationJournalStore {
  FlutterSecureMigrationJournalStore({
    required FlutterSecureStorage storage,
    required String key,
  }) : _storage = storage,
       _key = key;

  final FlutterSecureStorage _storage;
  final String _key;

  @override
  Future<String?> read() => _storage.read(key: _key);

  @override
  Future<void> write(String value) => _storage.write(key: _key, value: value);

  Future<void> clear() => _storage.delete(key: _key);
}

/// Demonstrates recoverable same-directory file promotion after an encrypted
/// copy has already been created and independently verified.
///
/// This class does not create or encrypt databases. It tests only the dangerous
/// file-switch phase. Keep the plaintext backup; this POC never deletes it.
class CrashSafeFilePromotion {
  CrashSafeFilePromotion({
    required MigrationJournalStore journalStore,
    required Future<bool> Function(String path) verifyEncryptedFile,
    PromotionInterruptionHook? onCheckpoint,
  }) : _journalStore = journalStore,
       _verifyEncryptedFile = verifyEncryptedFile,
       _onCheckpoint = onCheckpoint;

  final MigrationJournalStore _journalStore;
  final Future<bool> Function(String path) _verifyEncryptedFile;
  final PromotionInterruptionHook? _onCheckpoint;

  static const _journalVersion = 1;
  static const _phasePromoting = 'promoting';
  static const _phaseComplete = 'complete';

  /// Begin promotion only after [stagedEncryptedPath] is closed and verified.
  ///
  /// The source, staged file, and backup must be distinct paths in one
  /// directory. Same-directory renames avoid cross-filesystem copy semantics.
  Future<void> promote({
    required String liveDatabasePath,
    required String stagedEncryptedPath,
    required String plaintextBackupPath,
  }) async {
    _validatePaths(
      liveDatabasePath,
      stagedEncryptedPath,
      plaintextBackupPath,
    );

    if (await _journalStore.read() != null) {
      throw StateError('A migration journal already exists; recover it first.');
    }

    final live = File(liveDatabasePath);
    final staged = File(stagedEncryptedPath);
    final backup = File(plaintextBackupPath);
    if (!await live.exists() || !await staged.exists()) {
      throw StateError('The source and verified staging files must both exist.');
    }
    if (await backup.exists()) {
      throw StateError('The plaintext backup path is already occupied.');
    }
    if (!await _verifyEncryptedFile(stagedEncryptedPath)) {
      throw StateError('The staged encrypted database did not verify.');
    }

    await _journalStore.write(jsonEncode({
      'version': _journalVersion,
      'phase': _phasePromoting,
      'live': liveDatabasePath,
      'staged': stagedEncryptedPath,
      'backup': plaintextBackupPath,
    }));
    await _checkpoint(PromotionCheckpoint.journalCommitted);
    await _advancePromotion(
      liveDatabasePath,
      stagedEncryptedPath,
      plaintextBackupPath,
    );
  }

  /// Resume a previously journaled promotion. No journal means no work.
  Future<bool> recover() async {
    final encoded = await _journalStore.read();
    if (encoded == null) return false;

    final decoded = jsonDecode(encoded);
    if (decoded is! Map<String, dynamic> ||
        decoded['version'] != _journalVersion ||
        decoded['live'] is! String ||
        decoded['staged'] is! String ||
        decoded['backup'] is! String ||
        decoded['phase'] is! String) {
      throw StateError('The migration journal is invalid; files were preserved.');
    }

    final livePath = decoded['live'] as String;
    final stagedPath = decoded['staged'] as String;
    final backupPath = decoded['backup'] as String;
    _validatePaths(livePath, stagedPath, backupPath);

    final phase = decoded['phase'] as String;
    if (phase == _phaseComplete) {
      final liveExists = await File(livePath).exists();
      final backupExists = await File(backupPath).exists();
      final stagedExists = await File(stagedPath).exists();
      if (!liveExists ||
          !backupExists ||
          stagedExists ||
          !await _verifyEncryptedFile(livePath)) {
        throw StateError(
          'Completed migration files failed verification; files were preserved.',
        );
      }
      return true;
    }
    if (phase != _phasePromoting) {
      throw StateError('The migration journal phase is unknown; files were preserved.');
    }

    await _advancePromotion(livePath, stagedPath, backupPath);
    return true;
  }

  Future<void> _advancePromotion(
    String livePath,
    String stagedPath,
    String backupPath,
  ) async {
    final live = File(livePath);
    final staged = File(stagedPath);
    final backup = File(backupPath);

    var liveExists = await live.exists();
    var stagedExists = await staged.exists();
    var backupExists = await backup.exists();

    // Initial state: original + verified staging, with no backup yet.
    if (liveExists && stagedExists && !backupExists) {
      if (!await _verifyEncryptedFile(stagedPath)) {
        throw StateError('The staged encrypted database did not verify.');
      }
      await live.rename(backupPath);
      liveExists = false;
      backupExists = true;
      await _checkpoint(PromotionCheckpoint.originalMovedToBackup);
    }

    // Recovery state after the first rename, or normal continuation.
    if (!liveExists && stagedExists && backupExists) {
      if (!await _verifyEncryptedFile(stagedPath)) {
        throw StateError(
          'The staged database key is missing or the encrypted file is invalid; '
          'the plaintext backup was preserved.',
        );
      }
      await staged.rename(livePath);
      liveExists = true;
      stagedExists = false;
      await _checkpoint(PromotionCheckpoint.encryptedFilePromoted);
    }

    // Recovery state after the second rename but before marking completion.
    if (liveExists && !stagedExists && backupExists) {
      if (!await _verifyEncryptedFile(livePath)) {
        // Roll back without deleting either copy. Move the failed candidate
        // back to its staging name, then restore the original database.
        await live.rename(stagedPath);
        await backup.rename(livePath);
        throw StateError(
          'The promoted database failed verification; the original was restored.',
        );
      }
      await _journalStore.write(jsonEncode({
        'version': _journalVersion,
        'phase': _phaseComplete,
        'live': livePath,
        'staged': stagedPath,
        'backup': backupPath,
      }));
      return;
    }

    throw StateError(
      'The database files are in an unexpected state. No files were deleted.',
    );
  }

  void _validatePaths(String live, String staged, String backup) {
    final normalized = [live, staged, backup].map(p.normalize).toSet();
    if (normalized.length != 3) {
      throw ArgumentError('Live, staging, and backup paths must be different.');
    }
    final directories = [live, staged, backup].map((path) => p.dirname(p.normalize(path))).toSet();
    if (directories.length != 1) {
      throw ArgumentError('All migration files must be in the same directory.');
    }
  }

  Future<void> _checkpoint(PromotionCheckpoint checkpoint) async {
    await _onCheckpoint?.call(checkpoint);
  }
}
