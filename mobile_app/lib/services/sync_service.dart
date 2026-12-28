import 'dart:async';
import 'dart:math';

import '../data/cloud_api.dart';
import '../data/local_database.dart';
import '../models/attendance_record.dart';

/// Result of one synchronization run.
class SyncReport {
  const SyncReport({
    required this.synced,
    required this.rejected,
    required this.remaining,
    required this.duration,
    this.error,
  });

  final int synced;
  final int rejected;

  /// Records still pending after the run.
  final int remaining;

  /// Synchronization Completion Time - Synchronization Start Time.
  final Duration duration;

  /// Why records remain, if any do.
  final String? error;
}

/// Uploads pending attendance records.
///
/// A run starts when the app opens, a record is marked, the connection comes
/// back, or the user asks for it. Connectivity events alone are not trusted: a
/// phone can be on Wi-Fi with no internet. Only a confirmed upload marks a
/// record as synced, and failed runs are repeated with a growing delay.
class SyncService {
  SyncService({
    required this.database,
    required this.cloud,
    required this.studentId,
    this.parallelUploads = 4,
    this.uploadTimeout = const Duration(seconds: 10),
    this.firstRetryDelay = const Duration(seconds: 5),
    this.maxRetryDelay = const Duration(minutes: 5),
    this.autoRetry = true,
  });

  final LocalDatabase database;
  final AttendanceCloud cloud;
  final String studentId;
  final int parallelUploads;
  final Duration uploadTimeout;
  final Duration firstRetryDelay;
  final Duration maxRetryDelay;
  final bool autoRetry;

  final _states = StreamController<bool>.broadcast();
  StreamSubscription<bool>? _connectivity;
  Future<SyncReport>? _current;
  Timer? _retryTimer;
  bool _runAgain = false;
  bool _disposed = false;
  int _failedRuns = 0;

  /// True while a run is in progress, false when it ends.
  Stream<bool> get running => _states.stream;
  bool get isRunning => _current != null;

  SyncReport? lastReport;

  /// Starts automatic synchronization. [online] emits on connection changes.
  void start(Stream<bool> online) {
    _connectivity = online.listen((isOnline) {
      if (!isOnline) return;
      _failedRuns = 0;
      unawaited(syncNow());
    });
    unawaited(syncNow());
  }

  Future<void> dispose() async {
    _disposed = true;
    _retryTimer?.cancel();
    await _connectivity?.cancel();
    // Let a run in progress finish before the caller closes the database.
    await _current?.then((_) {}, onError: (_) {});
    await _states.close();
  }

  /// Uploads everything that is pending. Only one run happens at a time; a
  /// call during a run makes that run check once more before it ends.
  Future<SyncReport> syncNow() {
    if (_current case final current?) {
      _runAgain = true;
      return current;
    }
    _retryTimer?.cancel();
    if (!_disposed) _states.add(true);
    return _current = _run().whenComplete(() {
      _current = null;
      if (!_disposed) _states.add(false);
    });
  }

  Future<SyncReport> _run() async {
    final stopwatch = Stopwatch()..start();
    var synced = 0;
    var rejected = 0;
    String? error;

    do {
      _runAgain = false;
      error = null;
      final queue = await database.recordsOf(
        studentId,
        status: SyncStatus.pending,
      );
      var next = 0;
      var connectionLost = false;

      Future<void> worker() async {
        while (next < queue.length && !connectionLost && !_disposed) {
          final record = queue[next++];
          try {
            await cloud
                .upload(record)
                .timeout(
                  uploadTimeout,
                  onTimeout: () => throw const CloudException(
                    CloudFailure.unavailable,
                    'The server did not answer in time',
                  ),
                );
            await database.markSynced(record.id);
            synced++;
          } on CloudException catch (e) {
            if (e.failure == CloudFailure.rejected) {
              await database.markRejected(record.id, e.message);
              rejected++;
            } else {
              await database.noteFailure(record.id, e.message);
              error = e.message;
              // No point in waiting for every other record to time out too.
              if (e.failure == CloudFailure.unavailable) connectionLost = true;
            }
          } on Exception catch (e) {
            // Unexpected, but one bad record must not stop the others.
            await database.noteFailure(record.id, '$e');
            error = '$e';
          }
        }
      }

      await Future.wait([
        for (var i = 0; i < min(parallelUploads, queue.length); i++) worker(),
      ]);
    } while (_runAgain && !_disposed);

    stopwatch.stop();
    final report = SyncReport(
      synced: synced,
      rejected: rejected,
      remaining: await database.countRecords(studentId, SyncStatus.pending),
      duration: stopwatch.elapsed,
      error: error,
    );
    lastReport = report;
    _planRetry(report);
    return report;
  }

  void _planRetry(SyncReport report) {
    if (report.remaining == 0) {
      _failedRuns = 0;
      return;
    }
    if (!autoRetry || _disposed) return;
    // 5 s, 10 s, 20 s, ... up to the maximum.
    final factor = pow(2, min(_failedRuns, 16)).toInt();
    final delay = firstRetryDelay * factor;
    _failedRuns++;
    _retryTimer = Timer(
      delay < maxRetryDelay ? delay : maxRetryDelay,
      () => unawaited(syncNow()),
    );
  }
}
