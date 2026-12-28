import 'package:flutter_test/flutter_test.dart';
import 'package:smart_attendance/models/attendance_record.dart';
import 'package:smart_attendance/models/qr_payload.dart';
import 'package:smart_attendance/services/attendance_service.dart';

import 'support/test_data.dart';

void main() {
  late TestDatabase db;
  late DateTime now;
  late int notified;

  AttendanceService service([String studentId = 'student1']) =>
      AttendanceService(
        database: db.database,
        studentId: studentId,
        onMarked: () => notified++,
        clock: () => now,
      );
  final code = QrPayload.encode(session());

  setUp(() async {
    db = await TestDatabase.create();
    now = start.add(const Duration(minutes: 5));
    notified = 0;
  });
  tearDown(() => db.dispose());

  test('a scan is saved as pending and asks for a sync', () async {
    expect(await service().markFromQr(code), isA<Marked>());
    final record = (await db.database.recordsOf('student1')).single;
    expect(record.status, SyncStatus.pending);
    expect(record.markedTime, now);
    expect(record.session.subject, 'Mobile Computing');
    expect(notified, 1);
  });

  test('a second scan is refused, also after a restart', () async {
    await service().markFromQr(code);
    expect(await service().markFromQr(code), isA<AlreadyMarked>());
    await db.reopen();
    expect(await service().markFromQr(code), isA<AlreadyMarked>());
    expect(await db.database.recordsOf('student1'), hasLength(1));
    expect(notified, 1);
  });

  test('scans at the same moment save one record', () async {
    final results = await Future.wait([
      for (var i = 0; i < 5; i++) service().markFromQr(code),
    ]);
    expect(results.whereType<Marked>(), hasLength(1));
    expect(await db.database.recordsOf('student1'), hasLength(1));
  });

  test('two students on one phone each get a record', () async {
    expect(await service().markFromQr(code), isA<Marked>());
    expect(await service('student2').markFromQr(code), isA<Marked>());
    expect(await db.database.recordsOf('student1'), hasLength(1));
  });

  test('an expired session is refused', () async {
    now = start.add(const Duration(minutes: 15));
    expect(await service().markFromQr(code), isA<Marked>());
    now = start.add(const Duration(minutes: 15, seconds: 1));
    expect(await service('student2').markFromQr(code), isA<SessionExpired>());
    expect(await db.database.recordsOf('student2'), isEmpty);
  });

  test('a session can be scanned at most 5 minutes early', () async {
    now = start.subtract(const Duration(minutes: 6));
    expect(await service().markFromQr(code), isA<SessionNotStarted>());
    now = start.subtract(const Duration(minutes: 4));
    expect(await service().markFromQr(code), isA<Marked>());
  });

  test('an invalid code is refused', () async {
    expect(await service().markFromQr('hello'), isA<InvalidQrCode>());
    expect(notified, 0);
  });
}
