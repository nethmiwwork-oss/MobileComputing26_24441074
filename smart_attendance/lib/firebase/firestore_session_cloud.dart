import 'package:cloud_firestore/cloud_firestore.dart';

import '../data/cloud_api.dart';
import '../models/attendance_session.dart';
import 'firestore_errors.dart';

class FirestoreSessionCloud implements SessionCloud {
  FirestoreSessionCloud(this._firestore);

  static const _timeout = Duration(seconds: 15);
  static const _noAnswer = CloudException(
    CloudFailure.unavailable,
    'No connection to the cloud',
  );

  final FirebaseFirestore _firestore;
  final _users = <String, ({String name, String email})>{};

  @override
  Future<AttendanceSession> createSession({
    required String subject,
    required String lecturerId,
    required DateTime sessionDate,
    required DateTime expiryTime,
  }) async {
    // The QR code and SQLite hold milliseconds. The cloud copy must match them
    // exactly, because the rules compare the two when a record is uploaded.
    sessionDate = _wholeMilliseconds(sessionDate);
    expiryTime = _wholeMilliseconds(expiryTime);
    final document = _firestore.collection('attendance_sessions').doc();
    try {
      await document
          .set({
            'session_id': document.id,
            'subject': subject,
            'lecturer_id': lecturerId,
            'session_date': Timestamp.fromDate(sessionDate),
            'expiry_time': Timestamp.fromDate(expiryTime),
          })
          .timeout(_timeout, onTimeout: () => throw _noAnswer);
    } on FirebaseException catch (e) {
      throw toCloudException(e);
    }
    return AttendanceSession(
      id: document.id,
      subject: subject,
      lecturerId: lecturerId,
      sessionDate: sessionDate,
      expiryTime: expiryTime,
    );
  }

  static DateTime _wholeMilliseconds(DateTime time) =>
      DateTime.fromMillisecondsSinceEpoch(time.millisecondsSinceEpoch);

  @override
  Future<List<AttendanceSession>> sessionsOf(String lecturerId) async {
    try {
      final result = await _firestore
          .collection('attendance_sessions')
          .where('lecturer_id', isEqualTo: lecturerId)
          .get(const GetOptions(source: Source.server))
          .timeout(_timeout, onTimeout: () => throw _noAnswer);
      return [
        for (final doc in result.docs)
          AttendanceSession(
            id: doc.id,
            subject: doc['subject'] as String,
            lecturerId: doc['lecturer_id'] as String,
            sessionDate: (doc['session_date'] as Timestamp).toDate(),
            expiryTime: (doc['expiry_time'] as Timestamp).toDate(),
          ),
      ];
    } on FirebaseException catch (e) {
      throw toCloudException(e);
    }
  }

  @override
  Stream<List<SessionAttendance>> watchAttendance(
    AttendanceSession session,
  ) async* {
    // lecturer_id is part of the query because the rules only let a lecturer
    // read records that belong to their own sessions.
    final snapshots = _firestore
        .collection('attendance_records')
        .where('lecturer_id', isEqualTo: session.lecturerId)
        .where('session_id', isEqualTo: session.id)
        .snapshots(includeMetadataChanges: true);
    try {
      await for (final snapshot in snapshots) {
        // With no connection Firestore reports an empty list from its cache.
        // Showing that would look as if nobody had attended.
        if (snapshot.metadata.isFromCache && snapshot.docs.isEmpty) {
          continue;
        }
        await _loadUsers({
          for (final doc in snapshot.docs) doc['student_id'] as String,
        });
        yield [
          for (final doc in snapshot.docs)
            SessionAttendance(
              studentName: _users[doc['student_id']]?.name ?? 'Unknown student',
              studentEmail: _users[doc['student_id']]?.email ?? '',
              markedTime: (doc['marked_time'] as Timestamp).toDate(),
              uploadedTime: (doc['uploaded_time'] as Timestamp?)?.toDate(),
            ),
        ]..sort((a, b) => a.markedTime.compareTo(b.markedTime));
      }
    } on FirebaseException catch (e) {
      throw toCloudException(e);
    }
  }

  Future<void> _loadUsers(Set<String> ids) async {
    final missing = ids.difference(_users.keys.toSet()).toList();
    // Firestore accepts at most 30 values in a whereIn filter.
    for (var i = 0; i < missing.length; i += 30) {
      final result = await _firestore
          .collection('users')
          .where(
            FieldPath.documentId,
            whereIn: missing.skip(i).take(30).toList(),
          )
          .get();
      for (final doc in result.docs) {
        _users[doc.id] = (
          name: doc['name'] as String,
          email: doc['email'] as String,
        );
      }
    }
  }
}
