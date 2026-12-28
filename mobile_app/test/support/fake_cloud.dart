import 'dart:async';

import 'package:smart_attendance/data/cloud_api.dart';
import 'package:smart_attendance/models/attendance_record.dart';

/// An in-memory cloud that can lose its connection or refuse records.
class FakeCloud implements BenchmarkCloud {
  final records = <String, AttendanceRecord>{};
  final rejectedSessions = <String>{};
  bool online = true;

  /// When set, uploads never finish, like a phone on Wi-Fi without internet.
  bool hangs = false;

  /// Stores the record but loses the server's answer this many times.
  int lostAnswers = 0;
  int uploads = 0;
  int active = 0;
  int maxActive = 0;

  @override
  Future<void> upload(AttendanceRecord record) async {
    uploads++;
    active++;
    if (active > maxActive) maxActive = active;
    try {
      await Future<void>.delayed(const Duration(milliseconds: 1));
      if (hangs) await Completer<void>().future;
      if (!online) {
        throw const CloudException(CloudFailure.unavailable, 'No connection');
      }
      if (rejectedSessions.contains(record.session.id)) {
        throw const CloudException(CloudFailure.rejected, 'Refused');
      }
      records[record.id] = record;
      if (lostAnswers > 0) {
        lostAnswers--;
        throw const CloudException(CloudFailure.unavailable, 'Answer lost');
      }
    } finally {
      active--;
    }
  }

  @override
  Future<List<AttendanceRecord>> recordsOf(String studentId) async => [
    for (final record in records.values)
      if (record.studentId == studentId)
        AttendanceRecord(
          studentId: record.studentId,
          session: record.session,
          markedTime: record.markedTime,
          status: SyncStatus.synced,
        ),
  ];

  @override
  Future<void> deleteRecordsOf(String studentId) async =>
      records.removeWhere((_, record) => record.studentId == studentId);

  @override
  Future<void> setNetworkEnabled(bool enabled) async => online = enabled;
}
