import 'dart:async';

import 'package:sqflite_common/sqlite_api.dart';

import '../data/cloud_api.dart';
import '../data/local_database.dart';
import '../models/attendance_record.dart';
import '../models/attendance_session.dart';
import '../models/qr_payload.dart';
import '../services/attendance_service.dart';
import '../services/sync_service.dart';
import 'experiment_result.dart';

class ExperimentException implements Exception {
  const ExperimentException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Runs the experiments of sections 7 and 8 of the project report.
///
/// They use the same SQLite, sync and upload code as real attendance, but with
/// their own database file and their own Firestore collection.
class ExperimentRunner {
  ExperimentRunner({
    required this.factory,
    required this.path,
    required this.cloud,
    required this.studentId,
    this.outageTimeout = const Duration(seconds: 5),
  });

  static const recordCounts = [10, 20, 50, 100];
  static const trials = 3;
  static const reliabilityAttempts = 20;

  final DatabaseFactory factory;
  final String path;
  final BenchmarkCloud cloud;
  final String studentId;

  /// How long a sync may wait for the server during the simulated outage.
  final Duration outageTimeout;

  LocalDatabase? _database;
  int _sessionCounter = 0;

  Future<LocalDatabase> _open() async =>
      _database ??= await LocalDatabase.open(factory, path);

  Future<void> close() async {
    await _database?.close();
    _database = null;
  }

  Future<List<ExperimentResult>> results() async {
    final rows = await (await _open()).db.query(
      'experiment_results',
      orderBy: 'id',
    );
    return rows.map(ExperimentResult.fromMap).toList();
  }

  Future<void> clearResults() async =>
      (await _open()).db.delete('experiment_results');

  Future<void> _save(ExperimentResult result) async =>
      (await _open()).db.insert('experiment_results', result.toMap());

  /// 8.1 Synchronization time for 10, 20, 50 and 100 pending records.
  Future<void> runSyncTime(
    String condition,
    void Function(String) onProgress,
  ) async {
    final previous = await _trialsSoFar(ExperimentResult.syncTime, condition);
    try {
      await _warmUp();
      for (var trial = 1; trial <= trials; trial++) {
        for (final count in recordCounts) {
          onProgress('Trial $trial of $trials: $count records');
          await _reset();
          await _markMany(count);
          final report = await _syncService().syncNow();
          if (report.synced != count) {
            throw ExperimentException(
              'Only ${report.synced} of $count records were uploaded '
              '(${report.error ?? 'some were refused'}). This trial was not '
              'saved. Check the connection and run it again.',
            );
          }
          await _save(
            ExperimentResult(
              experiment: ExperimentResult.syncTime,
              condition: condition,
              records: count,
              trial: previous + trial,
              timeMs: report.duration.inMicroseconds / 1000,
              retained: report.synced,
              measuredAt: DateTime.now(),
            ),
          );
        }
      }
    } on CloudException catch (e) {
      throw ExperimentException(e.message);
    } finally {
      await _cleanUp();
    }
  }

  /// 8.2 Time from sending one attendance record to the server's confirmation.
  Future<void> runLatency(
    String condition,
    void Function(String) onProgress,
  ) async {
    final previous = await _trialsSoFar(ExperimentResult.latency, condition);
    try {
      await _warmUp();
      for (var trial = 1; trial <= trials; trial++) {
        onProgress('Trial $trial of $trials');
        final record = AttendanceRecord(
          studentId: studentId,
          session: _newSession(),
          markedTime: DateTime.now(),
        );
        final stopwatch = Stopwatch()..start();
        await _upload(record);
        stopwatch.stop();
        await _save(
          ExperimentResult(
            experiment: ExperimentResult.latency,
            condition: condition,
            records: 1,
            trial: previous + trial,
            timeMs: stopwatch.elapsedMicroseconds / 1000,
            retained: 1,
            measuredAt: DateTime.now(),
          ),
        );
      }
    } on CloudException catch (e) {
      throw ExperimentException(e.message);
    } finally {
      await _cleanUp();
    }
  }

  /// 8.3 Offline reliability: normal connection, no connection, and
  /// reconnection. The outage is simulated by switching Firestore's network
  /// off, so the phone looks connected but the server cannot be reached.
  Future<void> runReliability(void Function(String) onProgress) async {
    const attempts = reliabilityAttempts;
    final previous = await _trialsSoFar(
      ExperimentResult.reliability,
      'Normal connectivity',
    );
    final trial = previous + 1;
    try {
      onProgress('Normal connectivity');
      await _reset();
      final online = await _markMany(attempts);
      await _syncService().syncNow();
      await _saveReliability('Normal connectivity', trial, online);

      onProgress('No connectivity');
      await _reset();
      await cloud.setNetworkEnabled(false);
      final offline = await _markMany(attempts);
      await _syncService(timeout: outageTimeout).syncNow();
      // Closing and opening the file proves the records are on disk.
      await close();
      final stored = (await (await _open()).recordsOf(
        studentId,
        status: SyncStatus.pending,
      )).map((record) => record.id).toList();
      await _save(
        ExperimentResult(
          experiment: ExperimentResult.reliability,
          condition: 'No connectivity',
          records: attempts,
          trial: trial,
          retained: stored.toSet().intersection(offline).length,
          duplicates: stored.length - stored.toSet().length,
          measuredAt: DateTime.now(),
        ),
      );

      onProgress('Reconnection and synchronization');
      await cloud.setNetworkEnabled(true);
      await _syncService().syncNow();
      await _saveReliability(
        'Reconnection and synchronization',
        trial,
        offline,
      );
    } on CloudException catch (e) {
      throw ExperimentException(e.message);
    } finally {
      await cloud.setNetworkEnabled(true);
      await _cleanUp();
    }
  }

  /// Compares what the server holds with what was marked.
  Future<void> _saveReliability(
    String condition,
    int trial,
    Set<String> expected,
  ) async {
    final onServer = (await _withTimeout(
      cloud.recordsOf(studentId),
    )).map((record) => '${record.session.id}_${record.studentId}').toList();
    await _save(
      ExperimentResult(
        experiment: ExperimentResult.reliability,
        condition: condition,
        records: expected.length,
        trial: trial,
        retained: onServer.toSet().intersection(expected).length,
        duplicates: onServer.length - onServer.toSet().length,
        measuredAt: DateTime.now(),
      ),
    );
  }

  /// Marks attendance for [count] made-up sessions through the normal scan
  /// path. Every code is scanned twice, and the second scan must be refused.
  Future<Set<String>> _markMany(int count) async {
    final service = AttendanceService(
      database: await _open(),
      studentId: studentId,
    );
    final ids = <String>{};
    for (var i = 0; i < count; i++) {
      final code = QrPayload.encode(_newSession());
      final first = await service.markFromQr(code);
      final second = await service.markFromQr(code);
      if (first is! Marked || second is! AlreadyMarked) {
        throw const ExperimentException('A scan gave an unexpected result.');
      }
      ids.add(first.record.id);
    }
    return ids;
  }

  AttendanceSession _newSession() {
    final now = DateTime.now();
    return AttendanceSession(
      id: 'bench-${now.microsecondsSinceEpoch}-${_sessionCounter++}',
      subject: 'Benchmark',
      lecturerId: 'benchmark',
      sessionDate: now,
      expiryTime: now.add(const Duration(hours: 1)),
    );
  }

  SyncService _syncService({Duration? timeout}) => SyncService(
    database: _database!,
    cloud: cloud,
    studentId: studentId,
    uploadTimeout: timeout ?? const Duration(seconds: 10),
    autoRetry: false,
  );

  /// One upload that is not measured, so that the first trial does not include
  /// the time needed to open the connection.
  Future<void> _warmUp() async => _upload(
    AttendanceRecord(
      studentId: studentId,
      session: _newSession(),
      markedTime: DateTime.now(),
    ),
  );

  Future<void> _upload(AttendanceRecord record) =>
      _withTimeout(cloud.upload(record));

  Future<T> _withTimeout<T>(Future<T> future) => future.timeout(
    const Duration(seconds: 20),
    onTimeout: () => throw const ExperimentException(
      'The cloud did not answer. Check the connection and try again.',
    ),
  );

  Future<void> _reset() async {
    await (await _open()).clearRecords();
    await _withTimeout(cloud.deleteRecordsOf(studentId));
  }

  Future<void> _cleanUp() async {
    try {
      await _reset();
    } on Exception {
      // Leftovers are removed before the next run.
    }
  }

  Future<int> _trialsSoFar(String experiment, String condition) async {
    final rows = await (await _open()).db.rawQuery(
      'SELECT MAX(trial) AS n FROM experiment_results '
      'WHERE experiment = ? AND condition = ?',
      [experiment, condition],
    );
    return rows.first['n'] as int? ?? 0;
  }
}
