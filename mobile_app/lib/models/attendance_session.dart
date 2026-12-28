/// Attendance Sessions (session_id, subject, lecturer_id, session_date,
/// expiry_time)
class AttendanceSession {
  const AttendanceSession({
    required this.id,
    required this.subject,
    required this.lecturerId,
    required this.sessionDate,
    required this.expiryTime,
  });

  factory AttendanceSession.fromMap(Map<String, Object?> map) =>
      AttendanceSession(
        id: map['session_id']! as String,
        subject: map['subject']! as String,
        lecturerId: map['lecturer_id']! as String,
        sessionDate: DateTime.fromMillisecondsSinceEpoch(
          map['session_date']! as int,
        ),
        expiryTime: DateTime.fromMillisecondsSinceEpoch(
          map['expiry_time']! as int,
        ),
      );

  /// Clocks on two phones are never identical, so a student may scan up to
  /// this long before the start time. The security rules allow the same gap.
  static const clockTolerance = Duration(minutes: 5);

  final String id;
  final String subject;
  final String lecturerId;
  final DateTime sessionDate;
  final DateTime expiryTime;

  bool hasExpired(DateTime now) => now.isAfter(expiryTime);

  bool isTooEarly(DateTime now) =>
      now.isBefore(sessionDate.subtract(clockTolerance));

  /// SQLite row. Dates are stored as milliseconds since the epoch.
  Map<String, Object?> toMap() => {
    'session_id': id,
    'subject': subject,
    'lecturer_id': lecturerId,
    'session_date': sessionDate.millisecondsSinceEpoch,
    'expiry_time': expiryTime.millisecondsSinceEpoch,
  };
}
