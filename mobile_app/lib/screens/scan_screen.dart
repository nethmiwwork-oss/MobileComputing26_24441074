import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../data/local_database.dart';
import '../models/attendance_record.dart';
import '../services/attendance_service.dart';
import '../widgets/format.dart';
import '../widgets/messages.dart';

class ScanScreen extends StatefulWidget {
  const ScanScreen({
    required this.attendance,
    required this.database,
    super.key,
  });

  final AttendanceService attendance;
  final LocalDatabase database;

  @override
  State<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends State<ScanScreen> {
  bool _handling = false;
  MarkResult? _result;

  /// The camera reports the same code many times per second. Only the first
  /// one is handled.
  Future<void> _handle(String? code) async {
    if (code == null || _handling) return;
    _handling = true;
    final result = await widget.attendance.markFromQr(code);
    unawaited(HapticFeedback.mediumImpact());
    if (mounted) setState(() => _result = result);
  }

  void _scanAgain() => setState(() {
    _handling = false;
    _result = null;
  });

  Future<void> _pasteCode() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    await _handle(data?.text ?? '');
  }

  @override
  Widget build(BuildContext context) {
    final result = _result;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Scan QR code'),
        actions: [
          // Lets you test on an emulator, which has no real camera. Not
          // included in release builds.
          if (kDebugMode && result == null)
            TextButton(onPressed: _pasteCode, child: const Text('Paste code')),
        ],
      ),
      body: result == null
          ? MobileScanner(
              onDetect: (capture) =>
                  _handle(capture.barcodes.firstOrNull?.rawValue),
              errorBuilder: (_, error) => _CameraError(error),
            )
          : _ResultView(
              result: result,
              database: widget.database,
              onScanAgain: _scanAgain,
            ),
    );
  }
}

class _CameraError extends StatelessWidget {
  const _CameraError(this.error);

  final MobileScannerException error;

  @override
  Widget build(BuildContext context) =>
      error.errorCode == MobileScannerErrorCode.permissionDenied
      ? const CenteredMessage(
          icon: Icons.no_photography_outlined,
          title: 'Camera access is off',
          text:
              "Allow the camera for Smart Attendance in your phone's "
              'settings, then open this screen again.',
        )
      : const CenteredMessage(
          icon: Icons.no_photography_outlined,
          title: 'The camera could not start',
          text: 'Close other apps that use the camera and try again.',
        );
}

class _ResultView extends StatelessWidget {
  const _ResultView({
    required this.result,
    required this.database,
    required this.onScanAgain,
  });

  final MarkResult result;
  final LocalDatabase database;
  final VoidCallback onScanAgain;

  @override
  Widget build(BuildContext context) {
    final done = FilledButton(
      onPressed: () => Navigator.pop(context),
      child: const Text('Done'),
    );
    final again = FilledButton(
      onPressed: onScanAgain,
      child: const Text('Scan again'),
    );
    return switch (result) {
      Marked(:final record) => _MarkedView(
        record: record,
        database: database,
        action: done,
      ),
      AlreadyMarked(:final session) => CenteredMessage(
        icon: Icons.done_all,
        title: 'Already marked',
        text: 'Your attendance for ${session.subject} was saved earlier.',
        action: done,
      ),
      SessionExpired(:final session) => CenteredMessage(
        icon: Icons.timer_off_outlined,
        title: 'This session has ended',
        text:
            '${session.subject} closed on '
            '${formatDateTime(session.expiryTime)}. Ask your lecturer to '
            'record your attendance.',
        action: done,
      ),
      SessionNotStarted(:final session) => CenteredMessage(
        icon: Icons.schedule,
        title: 'This session has not started',
        text:
            '${session.subject} starts on '
            "${formatDateTime(session.sessionDate)}. If that is now, check "
            "your phone's clock.",
        action: again,
      ),
      InvalidQrCode() => CenteredMessage(
        icon: Icons.qr_code_2,
        title: 'Not an attendance code',
        text: "Scan the QR code shown in your lecturer's app.",
        action: again,
      ),
    };
  }
}

/// Follows the record, so "Pending" turns into "Synced" while the student
/// watches.
class _MarkedView extends StatefulWidget {
  const _MarkedView({
    required this.record,
    required this.database,
    required this.action,
  });

  final AttendanceRecord record;
  final LocalDatabase database;
  final Widget action;

  @override
  State<_MarkedView> createState() => _MarkedViewState();
}

class _MarkedViewState extends State<_MarkedView> {
  late AttendanceRecord _record = widget.record;
  late final StreamSubscription<void> _changes;

  @override
  void initState() {
    super.initState();
    _changes = widget.database.changes.listen((_) => _reload());
    unawaited(_reload());
  }

  @override
  void dispose() {
    unawaited(_changes.cancel());
    super.dispose();
  }

  Future<void> _reload() async {
    final records = await widget.database.recordsOf(widget.record.studentId);
    final record = records.where((r) => r.id == widget.record.id).firstOrNull;
    if (mounted && record != null) setState(() => _record = record);
  }

  @override
  Widget build(BuildContext context) {
    final subject = _record.session.subject;
    final time = formatTime(_record.markedTime);
    return switch (_record.status) {
      SyncStatus.synced => CenteredMessage(
        icon: Icons.cloud_done_outlined,
        title: 'Attendance marked',
        text: '$subject at $time. Synced with the cloud.',
        action: widget.action,
      ),
      SyncStatus.pending => CenteredMessage(
        icon: Icons.save_outlined,
        title: 'Attendance saved on this phone',
        text:
            '$subject at $time. Pending: it uploads by itself when the '
            'internet is available.',
        action: widget.action,
      ),
      SyncStatus.rejected => CenteredMessage(
        icon: Icons.error_outline,
        title: 'The server refused this record',
        text: '$subject at $time. Show this screen to your lecturer.',
        action: widget.action,
      ),
    };
  }
}
