import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqlcipher_android_poc/crash_safe_file_promotion.dart';

void main() {
  group('Crash-safe encrypted database file promotion', () {
    const journalKey = 'sqlcipher_poc.file_promotion_journal.v1';
    const encryptedMarker = 'synthetic-encrypted-database-v1';
    late Directory directory;
    late String livePath;
    late String stagedPath;
    late String backupPath;
    late FlutterSecureStorage storage;

    setUp(() async {
      directory = await Directory.systemTemp.createTemp('sqlcipher-promotion-');
      livePath = p.join(directory.path, 'school.db');
      stagedPath = p.join(directory.path, 'school.db.encrypted.tmp');
      backupPath = p.join(directory.path, 'school.db.plaintext.bak');
      storage = FlutterSecureStorage(
        aOptions: AndroidOptions(resetOnError: false),
      );
      await storage.delete(key: journalKey);
      await File(livePath).writeAsString('synthetic-plaintext-original');
      await File(stagedPath).writeAsString(encryptedMarker);
    });

    tearDown(() async {
      await storage.delete(key: journalKey);
      if (await directory.exists()) {
        await directory.delete(recursive: true);
      }
    });

    CrashSafeFilePromotion coordinator({
      PromotionInterruptionHook? onCheckpoint,
      Future<bool> Function(String path)? verify,
    }) {
      return CrashSafeFilePromotion(
        journalStore: FlutterSecureMigrationJournalStore(
          storage: FlutterSecureStorage(
            aOptions: AndroidOptions(resetOnError: false),
          ),
          key: journalKey,
        ),
        verifyEncryptedFile: verify ??
            (path) async =>
                await File(path).exists() &&
                await File(path).readAsString() == encryptedMarker,
        onCheckpoint: onCheckpoint,
      );
    }

    Future<void> expectOriginalAndCandidatePreserved() async {
      expect(await File(livePath).readAsString(), 'synthetic-plaintext-original');
      expect(await File(stagedPath).readAsString(), encryptedMarker);
      expect(await File(backupPath).exists(), isFalse);
    }

    testWidgets('promotes verified file and retains plaintext backup', (_) async {
      final migration = coordinator();

      await migration.promote(
        liveDatabasePath: livePath,
        stagedEncryptedPath: stagedPath,
        plaintextBackupPath: backupPath,
      );

      expect(await File(livePath).readAsString(), encryptedMarker);
      expect(await File(backupPath).readAsString(), 'synthetic-plaintext-original');
      expect(await File(stagedPath).exists(), isFalse);

      // A second recovery is idempotent and still keeps the original backup.
      final recovered = await coordinator().recover();
      expect(recovered, isTrue);
      expect(await File(backupPath).readAsString(), 'synthetic-plaintext-original');
    });

    testWidgets('recovers if the process stops immediately after journaling', (_) async {
      final migration = coordinator(
        onCheckpoint: (checkpoint) async {
          if (checkpoint == PromotionCheckpoint.journalCommitted) {
            throw const SimulatedProcessStop();
          }
        },
      );

      await expectLater(
        migration.promote(
          liveDatabasePath: livePath,
          stagedEncryptedPath: stagedPath,
          plaintextBackupPath: backupPath,
        ),
        throwsA(isA<SimulatedProcessStop>()),
      );
      await expectOriginalAndCandidatePreserved();

      // A fresh storage adapter represents a new process reading the journal.
      final recovered = await coordinator().recover();
      expect(recovered, isTrue);
      expect(await File(livePath).readAsString(), encryptedMarker);
      expect(await File(backupPath).readAsString(), 'synthetic-plaintext-original');
      expect(await File(stagedPath).exists(), isFalse);
    });

    testWidgets('recovers if the process stops after moving the source to backup', (_) async {
      final migration = coordinator(
        onCheckpoint: (checkpoint) async {
          if (checkpoint == PromotionCheckpoint.originalMovedToBackup) {
            throw const SimulatedProcessStop();
          }
        },
      );

      await expectLater(
        migration.promote(
          liveDatabasePath: livePath,
          stagedEncryptedPath: stagedPath,
          plaintextBackupPath: backupPath,
        ),
        throwsA(isA<SimulatedProcessStop>()),
      );
      expect(await File(livePath).exists(), isFalse);
      expect(await File(backupPath).readAsString(), 'synthetic-plaintext-original');
      expect(await File(stagedPath).readAsString(), encryptedMarker);

      final recovered = await coordinator().recover();
      expect(recovered, isTrue);
      expect(await File(livePath).readAsString(), encryptedMarker);
      expect(await File(backupPath).readAsString(), 'synthetic-plaintext-original');
    });

    testWidgets('recovers if the process stops after promoting the encrypted file', (_) async {
      final migration = coordinator(
        onCheckpoint: (checkpoint) async {
          if (checkpoint == PromotionCheckpoint.encryptedFilePromoted) {
            throw const SimulatedProcessStop();
          }
        },
      );

      await expectLater(
        migration.promote(
          liveDatabasePath: livePath,
          stagedEncryptedPath: stagedPath,
          plaintextBackupPath: backupPath,
        ),
        throwsA(isA<SimulatedProcessStop>()),
      );
      expect(await File(livePath).readAsString(), encryptedMarker);
      expect(await File(backupPath).readAsString(), 'synthetic-plaintext-original');
      expect(await File(stagedPath).exists(), isFalse);

      final recovered = await coordinator().recover();
      expect(recovered, isTrue);
      expect(await File(livePath).readAsString(), encryptedMarker);
      expect(await File(backupPath).readAsString(), 'synthetic-plaintext-original');
    });

    testWidgets('does not move the original when the staging file will not verify', (_) async {
      final migration = coordinator(verify: (_) async => false);

      await expectLater(
        migration.promote(
          liveDatabasePath: livePath,
          stagedEncryptedPath: stagedPath,
          plaintextBackupPath: backupPath,
        ),
        throwsA(isA<StateError>()),
      );

      await expectOriginalAndCandidatePreserved();
      expect(await storage.read(key: journalKey), isNull);
    });

    testWidgets('fails closed when the key is unavailable during recovery', (_) async {
      final migration = coordinator(
        onCheckpoint: (checkpoint) async {
          if (checkpoint == PromotionCheckpoint.journalCommitted) {
            throw const SimulatedProcessStop();
          }
        },
      );

      await expectLater(
        migration.promote(
          liveDatabasePath: livePath,
          stagedEncryptedPath: stagedPath,
          plaintextBackupPath: backupPath,
        ),
        throwsA(isA<SimulatedProcessStop>()),
      );

      await expectLater(
        coordinator(verify: (_) async => false).recover(),
        throwsA(isA<StateError>()),
      );

      await expectOriginalAndCandidatePreserved();
      expect(await storage.read(key: journalKey), isNotNull);
    });

    testWidgets('rolls back to the original if post-rename verification fails', (_) async {
      var verificationCount = 0;
      final migration = coordinator(
        verify: (path) async {
          verificationCount++;
          // The first three checks validate the staged copy. Fail the fourth,
          // which checks it after it has been promoted to the live filename.
          return verificationCount < 4 &&
              await File(path).exists() &&
              await File(path).readAsString() == encryptedMarker;
        },
      );

      await expectLater(
        migration.promote(
          liveDatabasePath: livePath,
          stagedEncryptedPath: stagedPath,
          plaintextBackupPath: backupPath,
        ),
        throwsA(isA<StateError>()),
      );

      expect(await File(livePath).readAsString(), 'synthetic-plaintext-original');
      expect(await File(stagedPath).readAsString(), encryptedMarker);
      expect(await File(backupPath).exists(), isFalse);
      expect(await storage.read(key: journalKey), isNull);
    });

    testWidgets('resumes rollback if the process stops after rollback is journaled', (_) async {
      var verificationCount = 0;
      final migration = coordinator(
        verify: (path) async {
          verificationCount++;
          return verificationCount < 4 &&
              await File(path).exists() &&
              await File(path).readAsString() == encryptedMarker;
        },
        onCheckpoint: (checkpoint) async {
          if (checkpoint == PromotionCheckpoint.rollbackJournalCommitted) {
            throw const SimulatedProcessStop();
          }
        },
      );

      await expectLater(
        migration.promote(
          liveDatabasePath: livePath,
          stagedEncryptedPath: stagedPath,
          plaintextBackupPath: backupPath,
        ),
        throwsA(isA<SimulatedProcessStop>()),
      );
      expect(await File(livePath).readAsString(), encryptedMarker);
      expect(await File(backupPath).readAsString(), 'synthetic-plaintext-original');
      expect(await File(stagedPath).exists(), isFalse);
      expect(await storage.read(key: journalKey), contains('rollback_pending'));

      final recovered = await coordinator().recover();
      expect(recovered, isTrue);
      expect(await File(livePath).readAsString(), 'synthetic-plaintext-original');
      expect(await File(stagedPath).readAsString(), encryptedMarker);
      expect(await File(backupPath).exists(), isFalse);
      expect(await storage.read(key: journalKey), isNull);
    });

    testWidgets('clears rollback journal if process stops just after original restore', (_) async {
      var verificationCount = 0;
      final migration = coordinator(
        verify: (path) async {
          verificationCount++;
          return verificationCount < 4 &&
              await File(path).exists() &&
              await File(path).readAsString() == encryptedMarker;
        },
        onCheckpoint: (checkpoint) async {
          if (checkpoint == PromotionCheckpoint.originalRestored) {
            throw const SimulatedProcessStop();
          }
        },
      );

      await expectLater(
        migration.promote(
          liveDatabasePath: livePath,
          stagedEncryptedPath: stagedPath,
          plaintextBackupPath: backupPath,
        ),
        throwsA(isA<SimulatedProcessStop>()),
      );

      // The original is already back at the live path; only journal cleanup
      // was interrupted. Recovery must recognise this completed rollback.
      expect(await File(livePath).readAsString(), 'synthetic-plaintext-original');
      expect(await File(stagedPath).readAsString(), encryptedMarker);
      expect(await File(backupPath).exists(), isFalse);
      expect(await storage.read(key: journalKey), contains('rollback_pending'));

      final recovered = await coordinator().recover();
      expect(recovered, isTrue);
      expect(await File(livePath).readAsString(), 'synthetic-plaintext-original');
      expect(await File(stagedPath).readAsString(), encryptedMarker);
      expect(await File(backupPath).exists(), isFalse);
      expect(await storage.read(key: journalKey), isNull);
    });

    testWidgets('rejects file paths on different directories before changing anything', (_) async {
      final otherDirectory = await Directory.systemTemp.createTemp('sqlcipher-other-');
      addTearDown(() => otherDirectory.delete(recursive: true));

      await expectLater(
        coordinator().promote(
          liveDatabasePath: livePath,
          stagedEncryptedPath: stagedPath,
          plaintextBackupPath: p.join(otherDirectory.path, 'school.db.bak'),
        ),
        throwsA(isA<ArgumentError>()),
      );

      await expectOriginalAndCandidatePreserved();
    });
  });
}

class SimulatedProcessStop implements Exception {
  const SimulatedProcessStop();
}
