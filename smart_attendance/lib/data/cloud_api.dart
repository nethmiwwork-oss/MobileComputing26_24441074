import '../models/attendance_record.dart';
import '../models/attendance_session.dart';

/// What the app needs from the cloud. The real implementation is in
/// `firebase/`; tests use an in-memory one.

enum CloudFailure {
  /// No connection, or the server did not answer. Worth trying again.
  unavailable,

  /// The server answered and refused. Trying again will not help.
  rejected,

  /// Anything else, such as an exceeded quota. Tried again later.
  other,
}

class CloudException implements Exception {
  const CloudException(this.failure, this.message);

  final CloudFailure failure;
  final String message;

  @override
  String toString() => message;
}

abstract interface class AttendanceCloud {
  /// Completes only after the server has confirmed the record. Uploading the
  /// same record again is safe and leaves a single copy.
  Future<void> upload(AttendanceRecord record);

  /// All records of [studentId], read from the server.
  Future<List<AttendanceRecord>> recordsOf(String studentId);
}

/// Adds the two operations that only the experiments need.
abstract interface class BenchmarkCloud implements AttendanceCloud {
  Future<void> deleteRecordsOf(String studentId);

  /// Cuts or restores the connection to the cloud, to simulate an outage.
  Future<void> setNetworkEnabled(bool enabled);
}

/// One row of the lecturer's attendance list.
class SessionAttendance {
  const SessionAttendance({
    required this.studentName,
    required this.studentEmail,
    required this.markedTime,
    required this.uploadedTime,
  });

  final String studentName;
  final String studentEmail;
  final DateTime markedTime;
  final DateTime? uploadedTime;

  /// True when the record was uploaded well after it was marked.
  bool get wasOffline =>
      uploadedTime != null &&
      uploadedTime!.difference(markedTime) > const Duration(minutes: 1);
}

abstract interface class SessionCloud {
  Future<AttendanceSession> createSession({
    required String subject,
    required String lecturerId,
    required DateTime sessionDate,
    required DateTime expiryTime,
  });

  Future<List<AttendanceSession>> sessionsOf(String lecturerId);

  /// Live attendance list for one of the lecturer's sessions.
  Stream<List<SessionAttendance>> watchAttendance(AttendanceSession session);
}
