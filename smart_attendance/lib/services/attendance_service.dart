import '../data/local_database.dart';
import '../models/attendance_record.dart';
import '../models/attendance_session.dart';
import '../models/qr_payload.dart';

sealed class MarkResult {
  const MarkResult();
}

class Marked extends MarkResult {
  const Marked(this.record);
  final AttendanceRecord record;
}

class AlreadyMarked extends MarkResult {
  const AlreadyMarked(this.session);
  final AttendanceSession session;
}

class SessionExpired extends MarkResult {
  const SessionExpired(this.session);
  final AttendanceSession session;
}

class SessionNotStarted extends MarkResult {
  const SessionNotStarted(this.session);
  final AttendanceSession session;
}

class InvalidQrCode extends MarkResult {
  const InvalidQrCode();
}

/// Turns a scanned QR code into an attendance record.
class AttendanceService {
  AttendanceService({
    required this.database,
    required this.studentId,
    this.onMarked,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final LocalDatabase database;
  final String studentId;

  /// Called after a new record is saved. The app uses it to start a sync.
  final void Function()? onMarked;
  final DateTime Function() _clock;

  /// The record is always written to SQLite first, online or not. It cannot be
  /// lost if the connection drops or the app closes during the upload.
  Future<MarkResult> markFromQr(String raw) async {
    final session = QrPayload.decode(raw);
    if (session == null) return const InvalidQrCode();

    final now = _clock();
    if (session.hasExpired(now)) return SessionExpired(session);
    if (session.isTooEarly(now)) return SessionNotStarted(session);

    final record = AttendanceRecord(
      studentId: studentId,
      session: session,
      markedTime: now,
    );
    if (!await database.insertRecord(record)) return AlreadyMarked(session);

    onMarked?.call();
    return Marked(record);
  }
}
