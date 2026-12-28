import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../data/cloud_api.dart';
import '../models/attendance_session.dart';
import '../models/qr_payload.dart';
import '../widgets/format.dart';
import '../widgets/messages.dart';

/// The QR code and the live attendance list of one session.
class SessionScreen extends StatelessWidget {
  const SessionScreen({required this.session, required this.cloud, super.key});

  final AttendanceSession session;
  final SessionCloud cloud;

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 2,
    child: Scaffold(
      appBar: AppBar(
        title: Text(session.subject),
        bottom: const TabBar(
          tabs: [
            Tab(text: 'QR code'),
            Tab(text: 'Attendance'),
          ],
        ),
      ),
      body: TabBarView(
        children: [
          _QrTab(session),
          _AttendanceTab(session: session, cloud: cloud),
        ],
      ),
    ),
  );
}

class _QrTab extends StatelessWidget {
  const _QrTab(this.session);

  final AttendanceSession session;

  @override
  Widget build(BuildContext context) {
    final data = QrPayload.encode(session);
    final ended = session.hasExpired(DateTime.now());
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Center(
          child: Column(
            children: [
              // Always black on white, also in dark mode. Many scanners cannot
              // read inverted codes.
              Container(
                color: Colors.white,
                padding: const EdgeInsets.all(12),
                child: QrImageView(
                  data: data,
                  size: min(constraints.maxWidth - 72, 420),
                  semanticsLabel: 'Attendance QR code for ${session.subject}',
                ),
              ),
              const SizedBox(height: 24),
              Text(
                ended
                    ? 'This session has ended'
                    : 'Students can scan until '
                          '${formatTime(session.expiryTime)}',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 4),
              Text('Started ${formatDateTime(session.sessionDate)}'),
              if (kDebugMode) ...[
                const SizedBox(height: 16),
                TextButton(
                  onPressed: () => Clipboard.setData(ClipboardData(text: data)),
                  child: const Text('Copy code (debug only)'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _AttendanceTab extends StatefulWidget {
  const _AttendanceTab({required this.session, required this.cloud});

  final AttendanceSession session;
  final SessionCloud cloud;

  @override
  State<_AttendanceTab> createState() => _AttendanceTabState();
}

class _AttendanceTabState extends State<_AttendanceTab>
    with AutomaticKeepAliveClientMixin {
  late Stream<List<SessionAttendance>> _attendance = _watch();

  Stream<List<SessionAttendance>> _watch() =>
      widget.cloud.watchAttendance(widget.session);

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return StreamBuilder(
      stream: _attendance,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return CenteredMessage(
            icon: Icons.error_outline,
            title: 'Attendance could not be loaded',
            text: '${snapshot.error}',
            action: FilledButton(
              onPressed: () => setState(() => _attendance = _watch()),
              child: const Text('Try again'),
            ),
          );
        }
        final list = snapshot.data;
        if (list == null) {
          return const Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                CircularProgressIndicator(),
                SizedBox(height: 16),
                Text('Connecting to the cloud'),
              ],
            ),
          );
        }
        if (list.isEmpty) {
          return const CenteredMessage(
            icon: Icons.group_outlined,
            title: 'Nobody has synced yet',
            text:
                'Students appear here as soon as their records are uploaded. '
                'Those who scanned offline appear after they reconnect.',
          );
        }
        return ListView.builder(
          itemCount: list.length + 1,
          itemBuilder: (context, index) {
            if (index == 0) {
              return Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                child: Text(
                  '${count(list.length, 'student')} present',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              );
            }
            final row = list[index - 1];
            final uploaded = row.wasOffline
                ? '\nUploaded later, ${formatDateTime(row.uploadedTime!)}'
                : '';
            return ListTile(
              title: Text(row.studentName),
              subtitle: Text('${row.studentEmail}$uploaded'),
              trailing: Text(formatTime(row.markedTime)),
            );
          },
        );
      },
    );
  }
}
