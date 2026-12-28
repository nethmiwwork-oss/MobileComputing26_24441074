import 'dart:async';

import 'package:sqflite_common/sqlite_api.dart';

import '../models/app_user.dart';
import '../models/attendance_record.dart';
import '../models/attendance_session.dart';

/// The SQLite database on the phone.
class LocalDatabase {
  LocalDatabase._(this.db);

  static Future<LocalDatabase> open(
    DatabaseFactory factory,
    String path,
  ) async {
    final db = await factory.openDatabase(
      path,
      options: OpenDatabaseOptions(version: 1, onCreate: _create),
    );
    return LocalDatabase._(db);
  }

  static Future<void> _create(Database db, int version) async {
    await db.execute('''
      CREATE TABLE users (
        user_id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        email TEXT NOT NULL,
        role TEXT NOT NULL
      )''');
    await db.execute('''
      CREATE TABLE attendance_sessions (
        session_id TEXT PRIMARY KEY,
        subject TEXT NOT NULL,
        lecturer_id TEXT NOT NULL,
        session_date INTEGER NOT NULL,
        expiry_time INTEGER NOT NULL
      )''');
    await db.execute('''
      CREATE TABLE attendance_records (
        attendance_id TEXT PRIMARY KEY,
        student_id TEXT NOT NULL,
        session_id TEXT NOT NULL REFERENCES attendance_sessions (session_id),
        marked_time INTEGER NOT NULL,
        sync_status TEXT NOT NULL,
        sync_attempts INTEGER NOT NULL DEFAULT 0,
        last_error TEXT,
        UNIQUE (student_id, session_id)
      )''');
    await db.execute('''
      CREATE INDEX idx_records_student_status
      ON attendance_records (student_id, sync_status)''');
    await db.execute('''
      CREATE TABLE experiment_results (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        experiment TEXT NOT NULL,
        condition TEXT NOT NULL,
        records INTEGER NOT NULL,
        trial INTEGER NOT NULL,
        time_ms REAL,
        retained INTEGER NOT NULL,
        duplicates INTEGER NOT NULL,
        measured_at TEXT NOT NULL
      )''');
  }

  static const _selectRecords = '''
    SELECT r.*, s.subject, s.lecturer_id, s.session_date, s.expiry_time
    FROM attendance_records r
    JOIN attendance_sessions s ON s.session_id = r.session_id''';

  final Database db;
  final _changes = StreamController<void>.broadcast();

  /// Fires after any attendance record or session changes.
  Stream<void> get changes => _changes.stream;

  void _notify() {
    if (!_changes.isClosed) _changes.add(null);
  }

  Future<void> close() async {
    await _changes.close();
    await db.close();
  }

  // ---- Users ---------------------------------------------------------------

  Future<void> saveUser(AppUser user) => db.insert(
    'users',
    user.toMap(),
    conflictAlgorithm: ConflictAlgorithm.replace,
  );

  Future<AppUser?> findUser(String userId) async {
    final rows = await db.query(
      'users',
      where: 'user_id = ?',
      whereArgs: [userId],
    );
    return rows.isEmpty ? null : AppUser.fromMap(rows.first);
  }

  // ---- Sessions ------------------------------------------------------------

  Future<void> saveSessions(Iterable<AttendanceSession> sessions) async {
    await db.transaction((txn) async {
      for (final session in sessions) {
        await txn.insert(
          'attendance_sessions',
          session.toMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
    });
    _notify();
  }

  Future<List<AttendanceSession>> sessionsOf(String lecturerId) async {
    final rows = await db.query(
      'attendance_sessions',
      where: 'lecturer_id = ?',
      whereArgs: [lecturerId],
      orderBy: 'session_date DESC',
    );
    return rows.map(AttendanceSession.fromMap).toList();
  }

  // ---- Attendance records --------------------------------------------------

  /// Saves a new record. Returns false, and changes nothing, if this student
  /// already has a record for the session.
  Future<bool> insertRecord(AttendanceRecord record) async {
    final inserted = await db.transaction((txn) async {
      if (await _statusOf(txn, record.id) != null) return false;
      await txn.insert(
        'attendance_sessions',
        record.session.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      await txn.insert('attendance_records', record.toMap());
      return true;
    });
    if (inserted) _notify();
    return inserted;
  }

  /// Adds records downloaded from the cloud, for example after the app was
  /// reinstalled. A local copy of the same record is marked as synced.
  Future<void> mergeFromCloud(Iterable<AttendanceRecord> records) async {
    await db.transaction((txn) async {
      for (final record in records) {
        final status = await _statusOf(txn, record.id);
        if (status == null) {
          await txn.insert(
            'attendance_sessions',
            record.session.toMap(),
            conflictAlgorithm: ConflictAlgorithm.ignore,
          );
          await txn.insert('attendance_records', record.toMap());
        } else if (status != SyncStatus.synced) {
          await _setStatus(txn, record.id, SyncStatus.synced, null);
        }
      }
    });
    _notify();
  }

  Future<List<AttendanceRecord>> recordsOf(
    String studentId, {
    SyncStatus? status,
  }) async {
    final rows = await db.rawQuery(
      '$_selectRecords WHERE r.student_id = ?'
      '${status == null ? '' : ' AND r.sync_status = ?'}'
      ' ORDER BY r.marked_time DESC',
      [studentId, if (status != null) status.label],
    );
    return rows.map(AttendanceRecord.fromMap).toList();
  }

  Future<int> countRecords(String studentId, SyncStatus status) async {
    final rows = await db.rawQuery(
      'SELECT COUNT(*) AS n FROM attendance_records '
      'WHERE student_id = ? AND sync_status = ?',
      [studentId, status.label],
    );
    return rows.first['n']! as int;
  }

  Future<void> markSynced(String attendanceId) async {
    await _setStatus(db, attendanceId, SyncStatus.synced, null);
    _notify();
  }

  Future<void> markRejected(String attendanceId, String reason) async {
    await _setStatus(db, attendanceId, SyncStatus.rejected, reason);
    _notify();
  }

  /// Notes a failed attempt. The record stays pending and is tried again.
  Future<void> noteFailure(String attendanceId, String reason) async {
    await _setStatus(db, attendanceId, SyncStatus.pending, reason);
    _notify();
  }

  /// Puts rejected records back in the queue for another try.
  Future<void> requeueRejected(String studentId) async {
    await db.update(
      'attendance_records',
      {'sync_status': SyncStatus.pending.label},
      where: 'student_id = ? AND sync_status = ?',
      whereArgs: [studentId, SyncStatus.rejected.label],
    );
    _notify();
  }

  /// Used by the experiments between trials.
  Future<void> clearRecords() async {
    await db.delete('attendance_records');
    await db.delete('attendance_sessions');
    _notify();
  }

  Future<SyncStatus?> _statusOf(DatabaseExecutor executor, String id) async {
    final rows = await executor.query(
      'attendance_records',
      columns: ['sync_status'],
      where: 'attendance_id = ?',
      whereArgs: [id],
    );
    return rows.isEmpty ? null : SyncStatus.parse(rows.first['sync_status']);
  }

  Future<void> _setStatus(
    DatabaseExecutor executor,
    String id,
    SyncStatus status,
    String? error,
  ) => executor.rawUpdate(
    'UPDATE attendance_records SET sync_status = ?, last_error = ?, '
    'sync_attempts = sync_attempts + 1 WHERE attendance_id = ?',
    [status.label, error, id],
  );
}
