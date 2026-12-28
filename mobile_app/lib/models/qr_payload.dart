import 'dart:convert';

import 'attendance_session.dart';

/// Converts a session to and from the text inside the QR code.
///
/// The code carries everything needed to validate a scan without internet.
class QrPayload {
  static const _type = 'smart_attendance';
  static const _version = 1;

  static String encode(AttendanceSession session) => jsonEncode({
    't': _type,
    'v': _version,
    'id': session.id,
    'sub': session.subject,
    'lec': session.lecturerId,
    'start': session.sessionDate.millisecondsSinceEpoch,
    'exp': session.expiryTime.millisecondsSinceEpoch,
  });

  /// Returns null when [raw] is not one of our QR codes.
  static AttendanceSession? decode(String raw) {
    try {
      final json = jsonDecode(raw);
      if (json is! Map || json['t'] != _type || json['v'] != _version) {
        return null;
      }
      final {
        'id': String id,
        'sub': String subject,
        'lec': String lecturerId,
        'start': int start,
        'exp': int expiry,
      } = json;
      // A slash would change the Firestore document path.
      if (id.isEmpty || id.contains('/') || lecturerId.isEmpty) return null;
      if (subject.trim().isEmpty || expiry <= start) return null;
      return AttendanceSession(
        id: id,
        subject: subject,
        lecturerId: lecturerId,
        sessionDate: DateTime.fromMillisecondsSinceEpoch(start),
        expiryTime: DateTime.fromMillisecondsSinceEpoch(expiry),
      );
    } on FormatException {
      return null; // Not JSON.
    } on StateError {
      return null; // JSON, but a field is missing or has the wrong type.
    } on ArgumentError {
      return null; // A date outside the supported range.
    }
  }
}
