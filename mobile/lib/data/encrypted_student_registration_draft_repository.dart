import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../auth/session_token_store.dart';
import 'local_database.dart';

class StudentRegistrationDraft {
  const StudentRegistrationDraft({
    required this.id, required this.schoolId, required this.actorUserId,
    required this.operationId, required this.admissionNumber, required this.displayName,
    this.classId, required this.createdAt,
  });
  final String id;
  final String schoolId;
  final String actorUserId;
  final String operationId;
  final String admissionNumber;
  final String displayName;
  final String? classId;
  final DateTime createdAt;
}

/// AES-GCM encrypted, account-scoped offline drafts. These are not official records.
class EncryptedStudentRegistrationDraftRepository {
  EncryptedStudentRegistrationDraftRepository({
    required LocalDatabase localDatabase,
    required SecureKeyValueStorage secureStorage,
    Uuid uuid = const Uuid(),
    AesGcm? cipher,
  }) : _localDatabase = localDatabase,
       _secureStorage = secureStorage,
       _uuid = uuid,
       _cipher = cipher ?? AesGcm.with256bits();

  static const _keyName = 'lion_school.student_drafts.aes256.v1';
  final LocalDatabase _localDatabase;
  final SecureKeyValueStorage _secureStorage;
  final Uuid _uuid;
  final AesGcm _cipher;
  final Random _random = Random.secure();

  Future<SecretKey> _encryptionKey({required bool createIfMissing}) async {
    final stored = await _secureStorage.read(key: _keyName);
    if (stored != null) {
      final bytes = base64Decode(stored);
      if (bytes.length != 32) {
        throw StateError('The local encryption key is invalid. Drafts are locked.');
      }
      return SecretKey(bytes);
    }
    if (!createIfMissing) {
      throw StateError('The local encryption key is missing. Drafts are locked.');
    }
    final bytes = List<int>.generate(32, (_) => _random.nextInt(256));
    await _secureStorage.write(key: _keyName, value: base64Encode(bytes));
    return SecretKey(bytes);
  }

  Future<void> saveDraft({
    required String schoolId, required String actorUserId,
    required String admissionNumber, required String displayName,
    String? classId,
  }) async {
    final school = schoolId.trim();
    final actor = actorUserId.trim();
    final admission = admissionNumber.trim().toUpperCase();
    final name = displayName.trim();
    final classValue = classId?.trim();
    if (school.isEmpty || actor.isEmpty) {
      throw ArgumentError('A signed-in staff account and school are required.');
    }
    if (admission.isEmpty || name.isEmpty) {
      throw ArgumentError('Admission number and student name are required.');
    }
    if (admission.length > 40 || name.length > 160) {
      throw ArgumentError('The entered details are too long.');
    }
    final id = _uuid.v4();
    final operationId = _uuid.v4();
    final createdAt = DateTime.now().toUtc();
    final payload = <String, Object?>{
      'admissionNumber': admission, 'displayName': name,
      'classId': classValue == null || classValue.isEmpty ? null : classValue,
    };
    final db = await _localDatabase.database;
    final existing = Sqflite.firstIntValue(await db.rawQuery(
      'SELECT COUNT(*) FROM encrypted_student_registration_drafts',
    )) ?? 0;
    final key = await _encryptionKey(createIfMissing: existing == 0);
    final box = await _cipher.encrypt(
      utf8.encode(jsonEncode(payload)),
      secretKey: key,
      nonce: _randomBytes(12),
      aad: utf8.encode('$school:$actor'),
    );
    await db.insert('encrypted_student_registration_drafts', {
      'id': id, 'school_id': school, 'actor_user_id': actor,
      'operation_id': operationId,
      'encrypted_payload': base64Encode(box.cipherText),
      'nonce': base64Encode(box.nonce), 'mac': base64Encode(box.mac.bytes),
      'created_at': createdAt.toIso8601String(), 'sync_state': 'pending',
    });
  }

  Future<List<StudentRegistrationDraft>> pendingDrafts({
    required String schoolId, required String actorUserId,
  }) async {
    final db = await _localDatabase.database;
    final rows = await db.query(
      'encrypted_student_registration_drafts',
      where: 'school_id = ? AND actor_user_id = ? AND sync_state = ?',
      whereArgs: [schoolId, actorUserId, 'pending'],
      orderBy: 'created_at ASC',
    );
    final drafts = <StudentRegistrationDraft>[];
    if (rows.isEmpty) return drafts;
    final key = await _encryptionKey(createIfMissing: false);
    for (final row in rows) {
      final box = SecretBox(
        base64Decode(row['encrypted_payload']! as String),
        nonce: base64Decode(row['nonce']! as String),
        mac: Mac(base64Decode(row['mac']! as String)),
      );
      final aad = row['school_id'].toString() + ':' + row['actor_user_id'].toString();
      final clear = await _cipher.decrypt(box, secretKey: key, aad: utf8.encode(aad));
      final payload = jsonDecode(utf8.decode(clear)) as Map<String, dynamic>;
      drafts.add(StudentRegistrationDraft(
        id: row['id']! as String, schoolId: row['school_id']! as String,
        actorUserId: row['actor_user_id']! as String,
        operationId: row['operation_id']! as String,
        admissionNumber: payload['admissionNumber'] as String,
        displayName: payload['displayName'] as String,
        classId: payload['classId'] as String?,
        createdAt: DateTime.parse(row['created_at']! as String),
      ));
    }
    return drafts;
  }

  /// Marks a server-accepted draft as complete without deleting its encrypted audit trail.
  /// Repeating this operation is safe when the server accepted the draft but the
  /// app was interrupted before the local state update completed.
  Future<void> markAccepted({
    required String schoolId,
    required String actorUserId,
    required String operationId,
  }) async {
    final db = await _localDatabase.database;
    final where = 'school_id = ? AND actor_user_id = ? AND operation_id = ?';
    final whereArgs = [schoolId, actorUserId, operationId];
    final existing = await db.query(
      'encrypted_student_registration_drafts',
      columns: ['id'],
      where: where,
      whereArgs: whereArgs,
      limit: 1,
    );
    if (existing.isEmpty) {
      throw StateError('The saved admission draft could not be found on this phone.');
    }
    await db.update(
      'encrypted_student_registration_drafts',
      {'sync_state': 'accepted'},
      where: where,
      whereArgs: whereArgs,
    );
  }

  List<int> _randomBytes(int length) =>
      List<int>.generate(length, (_) => _random.nextInt(256));
}