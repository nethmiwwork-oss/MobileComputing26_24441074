import 'dart:async';

import 'package:flutter/material.dart';
import 'package:sqflite/sqflite.dart' show databaseFactory;

import '../data/cloud_api.dart';
import '../data/local_database.dart';
import '../experiments/experiment_runner.dart';
import '../models/app_user.dart';
import '../models/attendance_record.dart';
import '../services/attendance_service.dart';
import '../services/connectivity_monitor.dart';
import '../services/sync_service.dart';
import '../widgets/format.dart';
import '../widgets/messages.dart';
import 'experiments_screen.dart';
import 'scan_screen.dart';

/// Scan button, synchronization status and attendance history.
class StudentHomeScreen extends StatefulWidget {
  const StudentHomeScreen({
    required this.user,
    required this.database,
    required this.cloud,
    required this.benchmarkCloud,
    required this.connectivity,
    required this.onSignOut,
    super.key,
  });

  final AppUser user;
  final LocalDatabase database;
  final AttendanceCloud cloud;
  final BenchmarkCloud benchmarkCloud;
  final ConnectivityMonitor connectivity;
  final Future<void> Function() onSignOut;

  @override
  State<StudentHomeScreen> createState() => _StudentHomeScreenState();
}

class _StudentHomeScreenState extends State<StudentHomeScreen> {
  late final SyncService _sync = SyncService(
    database: widget.database,
    cloud: widget.cloud,
    studentId: widget.user.id,
  );
  late final AttendanceService _attendance = AttendanceService(
    database: widget.database,
    studentId: widget.user.id,
    onMarked: () => unawaited(_sync.syncNow()),
  );
  late final AppLifecycleListener _lifecycle;
  final _subscriptions = <StreamSubscription<Object?>>[];

  List<AttendanceRecord>? _records;
  bool _online = true;

  @override
  void initState() {
    super.initState();
    final online = widget.connectivity.online;
    _subscriptions
      ..add(widget.database.changes.listen((_) => _loadRecords()))
      ..add(_sync.running.listen((_) => _rebuild()))
      ..add(
        online.listen((value) {
          _online = value;
          _rebuild();
        }),
      );
    _lifecycle = AppLifecycleListener(
      onResume: () => unawaited(_sync.syncNow()),
    );
    _sync.start(online);
    unawaited(_loadRecords());
    unawaited(_downloadHistory());
    unawaited(
      widget.connectivity.isOnline().then((value) {
        _online = value;
        _rebuild();
      }),
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    unawaited(_sync.dispose());
    super.dispose();
  }

  void _rebuild() {
    if (mounted) setState(() {});
  }

  Future<void> _loadRecords() async {
    final records = await widget.database.recordsOf(widget.user.id);
    if (mounted) setState(() => _records = records);
  }

  /// Fetches earlier records, which matters after a reinstall or a new phone.
  Future<void> _downloadHistory() async {
    try {
      final records = await widget.cloud
          .recordsOf(widget.user.id)
          .timeout(const Duration(seconds: 15));
      await widget.database.mergeFromCloud(records);
    } on Exception {
      // Offline. The local history is still shown.
    }
  }

  /// Pull to refresh and the "Sync now" button.
  Future<void> _syncNow() async {
    await widget.database.requeueRejected(widget.user.id);
    final report = await _sync.syncNow();
    if (report.remaining == 0) await _downloadHistory();
    if (!mounted) return;
    final message = report.remaining > 0
        ? '${count(report.remaining, 'record')} still waiting. '
              '${report.error ?? 'No connection'}. '
              'The app will try again by itself.'
        : report.rejected > 0
        ? '${count(report.rejected, 'record')} refused by the server.'
        : 'Everything is synced.';
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _scan() => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) =>
          ScanScreen(attendance: _attendance, database: widget.database),
    ),
  );

  Future<void> _openExperiments() => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => ExperimentsScreen(
        connectivity: widget.connectivity,
        runner: ExperimentRunner(
          factory: databaseFactory,
          path: 'experiments.db',
          cloud: widget.benchmarkCloud,
          studentId: widget.user.id,
        ),
      ),
    ),
  );

  Future<void> _signOut() async {
    final pending = _countOf(SyncStatus.pending);
    if (pending > 0) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Log out with unsynced attendance?'),
          content: Text(
            '${count(pending, 'record')} will stay on this phone and will '
            'be uploaded the next time you log in here.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Stay logged in'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Log out'),
            ),
          ],
        ),
      );
      if (confirmed != true) return;
    }
    await widget.onSignOut();
  }

  int _countOf(SyncStatus status) =>
      _records?.where((record) => record.status == status).length ?? 0;

  @override
  Widget build(BuildContext context) {
    final records = _records;
    return Scaffold(
      appBar: AppBar(
        title: const Text('My attendance'),
        actions: [
          PopupMenuButton<VoidCallback>(
            onSelected: (action) => action(),
            itemBuilder: (_) => [
              PopupMenuItem(
                value: _openExperiments,
                child: const Text('Experiments'),
              ),
              PopupMenuItem(value: _signOut, child: const Text('Log out')),
            ],
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _scan,
        icon: const Icon(Icons.qr_code_scanner),
        label: const Text('Scan QR code'),
      ),
      body: Column(
        children: [
          _SyncBanner(
            online: _online,
            syncing: _sync.isRunning,
            pending: _countOf(SyncStatus.pending),
            rejected: _countOf(SyncStatus.rejected),
            onSync: _syncNow,
          ),
          Expanded(
            child: switch (records) {
              null => const Center(child: CircularProgressIndicator()),
              [] => const CenteredMessage(
                icon: Icons.event_available_outlined,
                title: 'No attendance yet',
                text:
                    "Scan the QR code on your lecturer's screen. It also "
                    'works without internet.',
              ),
              _ => RefreshIndicator(
                onRefresh: _syncNow,
                child: ListView.builder(
                  physics: const AlwaysScrollableScrollPhysics(),
                  // Room for the scan button below the last row.
                  padding: const EdgeInsets.only(bottom: 96),
                  itemCount: records.length,
                  itemBuilder: (_, index) => _RecordTile(records[index]),
                ),
              ),
            },
          ),
        ],
      ),
    );
  }
}

class _SyncBanner extends StatelessWidget {
  const _SyncBanner({
    required this.online,
    required this.syncing,
    required this.pending,
    required this.rejected,
    required this.onSync,
  });

  final bool online;
  final bool syncing;
  final int pending;
  final int rejected;
  final VoidCallback onSync;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final waiting = '${count(pending, 'record')} waiting to sync';
    final (icon, text) = switch ((online, pending, rejected)) {
      (false, 0, _) => (Icons.cloud_off_outlined, 'Offline'),
      (false, _, _) => (Icons.cloud_off_outlined, 'Offline. $waiting'),
      (true, 0, 0) => (Icons.cloud_done_outlined, 'Everything is synced'),
      (true, 0, _) => (
        Icons.error_outline,
        '${count(rejected, 'record')} refused by the server',
      ),
      (true, _, _) => (Icons.cloud_upload_outlined, waiting),
    };
    return Material(
      color: pending + rejected > 0
          ? scheme.tertiaryContainer
          : scheme.surfaceContainerHigh,
      child: ListTile(
        leading: Icon(icon),
        title: Text(text),
        trailing: syncing
            ? const SizedBox.square(
                dimension: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : TextButton(onPressed: onSync, child: const Text('Sync now')),
      ),
    );
  }
}

class _RecordTile extends StatelessWidget {
  const _RecordTile(this.record);

  final AttendanceRecord record;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (icon, color) = switch (record.status) {
      SyncStatus.synced => (Icons.cloud_done_outlined, scheme.primary),
      SyncStatus.pending => (Icons.schedule, scheme.tertiary),
      SyncStatus.rejected => (Icons.error_outline, scheme.error),
    };
    final error = record.status == SyncStatus.rejected
        ? '\n${record.lastError}'
        : '';
    return ListTile(
      title: Text(record.session.subject),
      subtitle: Text('${formatDateTime(record.markedTime)}$error'),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(record.status.label),
          const SizedBox(width: 8),
          Icon(icon, color: color, size: 20),
        ],
      ),
    );
  }
}
