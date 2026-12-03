import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqlcipher_android_poc/crash_safe_file_promotion.dart';

void main() {
  testWidgets(
    'restores the original if the encryption key is unavailable after backup rename',
    (_) async {
      const journalKey = 'sqlcipher_poc.key_loss_after_backup.v1';
      const encryptedMarker = 'synthetic-encrypted-database-v1';
      final directory = await Directory.systemTemp.createTemp('sqlcipher-key-loss-');
      final livePath = p.join(directory.path, 'school.db');
      final stagedPath = p.join(directory.path, 'school.db.encrypted.tmp');
      final backupPath = p.join(directory.path, 'school.db.plaintext.bak');
      final cleanupStorage = FlutterSecureStorage(
        aOptions: AndroidOptions(resetOnError: false),
      );

      Future<CrashSafeFilePromotion> coordinator({
        bool keyAvailable = true,
        PromotionInterruptionHook? onCheckpoint,
      }) async {
        return CrashSafeFilePromotion(
          journalStore: FlutterSecureMigrationJournalStore(
            storage: FlutterSecureStorage(
              aOptions: AndroidOptions(resetOnError: false),
            ),
            key: journalKey,
          ),
          verifyEncryptedFile: (path) async =>
              keyAvailable &&
              await File(path).exists() &&
              await File(path).readAsString() == encryptedMarker,
          onCheckpoint: onCheckpoint,
        );
      }

      try {
        await cleanupStorage.delete(key: journalKey);
        await File(livePath).writeAsString('synthetic-original-with-unsent-work');
        await File(stagedPath).writeAsString(encryptedMarker);

        final firstProcess = await coordinator(
          onCheckpoint: (checkpoint) async {
            if (checkpoint == PromotionCheckpoint.originalMovedToBackup) {
              throw const SimulatedProcessStop();
            }
          },
        );

        await expectLater(
          firstProcess.promote(
            liveDatabasePath: livePath,
            stagedEncryptedPath: stagedPath,
            plaintextBackupPath: backupPath,
          ),
          throwsA(isA<SimulatedProcessStop>()),
        );

        expect(await File(livePath).exists(), isFalse);
        expect(
          await File(backupPath).readAsString(),
          'synthetic-original-with-unsent-work',
        );
        expect(await File(stagedPath).readAsString(), encryptedMarker);

        // Simulate a restart on which the key cannot be read anymore.
        final restartedProcess = await coordinator(keyAvailable: false);
        await expectLater(
          restartedProcess.recover(),
          throwsA(isA<StateError>()),
        );

        // The plaintext database must be restored to its normal path. The
        // candidate is preserved for inspection and the stale journal cleared.
        expect(
          await File(livePath).readAsString(),
          'synthetic-original-with-unsent-work',
        );
        expect(await File(stagedPath).readAsString(), encryptedMarker);
        expect(await File(backupPath).exists(), isFalse);
        expect(await cleanupStorage.read(key: journalKey), isNull);
      } finally {
        await cleanupStorage.delete(key: journalKey);
        if (await directory.exists()) {
          await directory.delete(recursive: true);
        }
      }
    },
  );
}

class SimulatedProcessStop implements Exception {
  const SimulatedProcessStop();
}
