import 'package:cloud_firestore/cloud_firestore.dart';

import '../data/cloud_api.dart';
import '../models/attendance_record.dart';
import '../models/attendance_session.dart';
import 'firestore_errors.dart';

class FirestoreAttendanceCloud implements BenchmarkCloud {
  /// Real attendance.
  FirestoreAttendanceCloud(this._firestore)
    : _records = _firestore.collection('attendance_records');

  /// Records made by the experiments. They go to a separate collection so they
  /// never appear in a lecturer's list.
  FirestoreAttendanceCloud.benchmark(this._firestore)
    : _records = _firestore.collection('benchmark_records');

  static const _server = GetOptions(source: Source.server);

  final FirebaseFirestore _firestore;
  final CollectionReference<Map<String, dynamic>> _records;

  @override
  Future<void> upload(AttendanceRecord record) async {
    final document = _records.doc(record.id);
    try {
      // The future completes when the server confirms the write.
      await document.set({
        'attendance_id': record.id,
        'student_id': record.studentId,
        'session_id': record.session.id,
        'lecturer_id': record.session.lecturerId,
        'subject': record.session.subject,
        'session_date': Timestamp.fromDate(record.session.sessionDate),
        'expiry_time': Timestamp.fromDate(record.session.expiryTime),
        'marked_time': Timestamp.fromDate(record.markedTime),
        'uploaded_time': FieldValue.serverTimestamp(),
      });
    } on FirebaseException catch (e) {
      final failure = toCloudException(e);
      // The rules also refuse to overwrite a record that was marked on another
      // phone. In that case the attendance is already in the cloud.
      if (failure.failure == CloudFailure.rejected && await _exists(document)) {
        return;
      }
      throw failure;
    }
  }

  Future<bool> _exists(DocumentReference<Map<String, dynamic>> document) async {
    try {
      return (await document.get(_server)).exists;
    } on FirebaseException catch (e) {
      final failure = toCloudException(e);
      if (failure.failure == CloudFailure.rejected) return false;
      throw failure;
    }
  }

  @override
  Future<List<AttendanceRecord>> recordsOf(String studentId) async {
    try {
      final result = await _records
          .where('student_id', isEqualTo: studentId)
          .get(_server);
      return [for (final doc in result.docs) _fromCloud(doc.data())];
    } on FirebaseException catch (e) {
      throw toCloudException(e);
    }
  }

  AttendanceRecord _fromCloud(Map<String, dynamic> data) => AttendanceRecord(
    studentId: data['student_id'] as String,
    session: AttendanceSession(
      id: data['session_id'] as String,
      subject: data['subject'] as String,
      lecturerId: data['lecturer_id'] as String,
      sessionDate: (data['session_date'] as Timestamp).toDate(),
      expiryTime: (data['expiry_time'] as Timestamp).toDate(),
    ),
    markedTime: (data['marked_time'] as Timestamp).toDate(),
    status: SyncStatus.synced,
  );

  @override
  Future<void> deleteRecordsOf(String studentId) async {
    try {
      final result = await _records
          .where('student_id', isEqualTo: studentId)
          .get(_server);
      for (var i = 0; i < result.docs.length; i += 100) {
        final batch = _firestore.batch();
        for (final doc in result.docs.skip(i).take(100)) {
          batch.delete(doc.reference);
        }
        await batch.commit();
      }
    } on FirebaseException catch (e) {
      throw toCloudException(e);
    }
  }

  @override
  Future<void> setNetworkEnabled(bool enabled) =>
      enabled ? _firestore.enableNetwork() : _firestore.disableNetwork();
}
