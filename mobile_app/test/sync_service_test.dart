import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:smart_attendance/models/attendance_record.dart';
import 'package:smart_attendance/services/sync_service.dart';

import 'support/fake_cloud.dart';
import 'support/test_data.dart';

void main() {
  late TestDatabase db;
  late FakeCloud cloud;
  late SyncService sync;

  SyncService newSync({bool autoRetry = false}) => SyncService(
    database: db.database,
    cloud: cloud,
    studentId: 'student1',
    uploadTimeout: const Duration(milliseconds: 100),
    firstRetryDelay: const Duration(milliseconds: 20),
    autoRetry: autoRetry,
  );

  AttendanceRecord record(int i, [String studentId = 'student1']) =>
      AttendanceRecord(
        studentId: studentId,
        session: session('s$i'),
        markedTime: start,
      );

  Future<void> addPending(int count) async {
    for (var i = 0; i < count; i++) {
      await db.database.insertRecord(record(i));
    }
  }

  Future<int> countOf(SyncStatus status) =>
      db.database.countRecords('student1', status);

  setUp(() async {
    db = await TestDatabase.create();
    cloud = FakeCloud();
    sync = newSync();
  });
  tearDown(() async {
    await sync.dispose();
    await db.dispose();
  });

  test('pending records are uploaded and marked as synced', () async {
    await addPending(25);
    final report = await sync.syncNow();
    expect(report.synced, 25);
    expect(report.remaining, 0);
    expect(cloud.records, hasLength(25));
    expect(cloud.maxActive, 4);
    expect(await countOf(SyncStatus.synced), 25);
  });

  test('a second run uploads nothing', () async {
    await addPending(3);
    await sync.syncNow();
    await sync.syncNow();
    expect(cloud.uploads, 3);
  });

  test('offline: every record stays on the phone', () async {
    await addPending(20);
    cloud.online = false;
    final report = await sync.syncNow();
    expect(report.synced, 0);
    expect(report.remaining, 20);
    expect(report.error, 'No connection');
    // It gave up early instead of trying all 20.
    expect(cloud.uploads, lessThanOrEqualTo(4));

    await db.reopen();
    expect(await countOf(SyncStatus.pending), 20);

    cloud.online = true;
    sync = newSync();
    expect((await sync.syncNow()).synced, 20);
    expect(cloud.records, hasLength(20));
  });

  test('Wi-Fi without internet: a silent server counts as offline', () async {
    await addPending(10);
    cloud.hangs = true;
    final report = await sync.syncNow();
    expect(report.remaining, 10);
    expect(report.duration, lessThan(const Duration(seconds: 2)));
  });

  test('a lost answer does not create a duplicate', () async {
    await addPending(1);
    cloud.lostAnswers = 1;
    expect((await sync.syncNow()).remaining, 1);
    expect((await sync.syncNow()).synced, 1);
    expect(cloud.uploads, 2);
    expect(cloud.records, hasLength(1));
  });

  test('a refused record is kept and does not block the others', () async {
    await addPending(5);
    cloud.rejectedSessions.add('s2');
    final report = await sync.syncNow();
    expect(report.synced, 4);
    expect(report.rejected, 1);
    final refused = await db.database.recordsOf(
      'student1',
      status: SyncStatus.rejected,
    );
    expect(refused.single.lastError, 'Refused');

    cloud.rejectedSessions.clear();
    await db.database.requeueRejected('student1');
    expect((await sync.syncNow()).synced, 1);
  });

  test('a failed sync repeats by itself until it works', () async {
    await sync.dispose();
    sync = newSync(autoRetry: true);
    await addPending(3);
    cloud.online = false;
    await sync.syncNow();
    cloud.online = true;
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(await countOf(SyncStatus.synced), 3);
  });

  test('coming back online starts a sync', () async {
    final online = StreamController<bool>();
    addTearDown(online.close);
    cloud.online = false;
    await addPending(3);
    sync.start(online.stream);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(await countOf(SyncStatus.pending), 3);
    cloud.online = true;
    online.add(true);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(await countOf(SyncStatus.synced), 3);
  });

  test('a record marked during a run is included', () async {
    await addPending(3);
    final first = sync.syncNow();
    await db.database.insertRecord(record(99));
    final second = sync.syncNow();
    expect(identical(first, second), isTrue);
    expect((await second).remaining, 0);
    expect(cloud.records, hasLength(4));
    expect(cloud.uploads, 4);
  });

  test("another student's records are left alone", () async {
    await db.database.insertRecord(record(1, 'student2'));
    await sync.syncNow();
    expect(cloud.uploads, 0);
  });

  test('history from the cloud is merged without duplicates', () async {
    await addPending(2);
    final downloaded = [
      for (final i in [1, 7])
        AttendanceRecord(
          studentId: 'student1',
          session: session('s$i'),
          markedTime: start,
          status: SyncStatus.synced,
        ),
    ];
    await db.database.mergeFromCloud(downloaded);
    await db.database.mergeFromCloud(downloaded);
    expect(await db.database.recordsOf('student1'), hasLength(3));
    expect(await countOf(SyncStatus.synced), 2);
    expect(await countOf(SyncStatus.pending), 1);
  });
}
