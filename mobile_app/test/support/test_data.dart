import 'dart:io';

import 'package:smart_attendance/data/local_database.dart';
import 'package:smart_attendance/models/attendance_session.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

final start = DateTime(2027, 1, 11, 9);

AttendanceSession session([String id = 's1']) => AttendanceSession(
  id: id,
  subject: 'Mobile Computing',
  lecturerId: 'lecturer1',
  sessionDate: start,
  expiryTime: start.add(const Duration(minutes: 15)),
);

/// A real SQLite database in a temporary file.
class TestDatabase {
  TestDatabase._(this._folder, this.database);

  static Future<TestDatabase> create() async {
    sqfliteFfiInit();
    final folder = await Directory.systemTemp.createTemp('attendance_test');
    return TestDatabase._(folder, await _open(folder));
  }

  static Future<LocalDatabase> _open(Directory folder) =>
      LocalDatabase.open(databaseFactoryFfi, '${folder.path}/test.db');

  final Directory _folder;
  LocalDatabase database;

  String get experimentPath => '${_folder.path}/experiments.db';

  /// What happens when the app is closed and opened again.
  Future<void> reopen() async {
    await database.close();
    database = await _open(_folder);
  }

  Future<void> dispose() async {
    await database.close();
    await _folder.delete(recursive: true);
  }
}
