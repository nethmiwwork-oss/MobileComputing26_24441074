import 'attendance_session.dart';

enum SyncStatus {
  /// Saved on this phone, not yet confirmed by the cloud.
  pending('Pending'),

  /// Confirmed by the cloud.
  synced('Synced'),

  /// The cloud refused the record (for example, the session does not exist).
  /// The record is kept on the phone so nothing is lost silently.
  rejected('Rejected');

  const SyncStatus(this.label);

  final String label;

  static SyncStatus parse(Object? value) =>
      values.firstWhere((s) => s.label == value, orElse: () => pending);
}

/// Attendance Records (attendance_id, student_id, session_id, marked_time,
/// sync_status), plus the bookkeeping the sync component needs.
class AttendanceRecord {
  AttendanceRecord({
    required this.studentId,
    required this.session,
    required this.markedTime,
    this.status = SyncStatus.pending,
    this.attempts = 0,
    this.lastError,
  }) : id = idFor(sessionId: session.id, studentId: studentId);

  /// Expects a row joined with its attendance session.
  factory AttendanceRecord.fromMap(Map<String, Object?> map) =>
      AttendanceRecord(
        studentId: map['student_id']! as String,
        session: AttendanceSession.fromMap(map),
        markedTime: DateTime.fromMillisecondsSinceEpoch(
          map['marked_time']! as int,
        ),
        status: SyncStatus.parse(map['sync_status']),
        attempts: map['sync_attempts']! as int,
        lastError: map['last_error'] as String?,
      );

  /// The same student and session always give the same id. It is the SQLite
  /// primary key and the Firestore document name, so uploading a record twice
  /// can never create a second one.
  static String idFor({required String sessionId, required String studentId}) =>
      '${sessionId}_$studentId';

  final String id;
  final String studentId;
  final AttendanceSession session;
  final DateTime markedTime;
  final SyncStatus status;
  final int attempts;
  final String? lastError;

  Map<String, Object?> toMap() => {
    'attendance_id': id,
    'student_id': studentId,
    'session_id': session.id,
    'marked_time': markedTime.millisecondsSinceEpoch,
    'sync_status': status.label,
    'sync_attempts': attempts,
    'last_error': lastError,
  };
}
