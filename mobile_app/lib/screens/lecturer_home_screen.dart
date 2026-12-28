import 'dart:async';

import 'package:flutter/material.dart';

import '../data/cloud_api.dart';
import '../data/local_database.dart';
import '../models/app_user.dart';
import '../models/attendance_session.dart';
import '../widgets/format.dart';
import '../widgets/messages.dart';
import 'create_session_screen.dart';
import 'session_screen.dart';

/// The lecturer's sessions, newest first.
class LecturerHomeScreen extends StatefulWidget {
  const LecturerHomeScreen({
    required this.user,
    required this.database,
    required this.cloud,
    required this.onSignOut,
    super.key,
  });

  final AppUser user;
  final LocalDatabase database;
  final SessionCloud cloud;
  final Future<void> Function() onSignOut;

  @override
  State<LecturerHomeScreen> createState() => _LecturerHomeScreenState();
}

class _LecturerHomeScreenState extends State<LecturerHomeScreen> {
  List<AttendanceSession>? _sessions;
  bool _offline = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    await _showLocal();
    await _refresh();
  }

  Future<void> _showLocal() async {
    final sessions = await widget.database.sessionsOf(widget.user.id);
    if (mounted) setState(() => _sessions = sessions);
  }

  /// Sessions are kept in SQLite too, so an existing QR code can be shown
  /// without internet.
  Future<void> _refresh() async {
    try {
      final sessions = await widget.cloud.sessionsOf(widget.user.id);
      await widget.database.saveSessions(sessions);
      _offline = false;
    } on CloudException {
      _offline = true;
    }
    await _showLocal();
  }

  Future<void> _create() async {
    final session = await Navigator.of(context).push(
      MaterialPageRoute<AttendanceSession>(
        builder: (_) => CreateSessionScreen(
          lecturerId: widget.user.id,
          cloud: widget.cloud,
        ),
      ),
    );
    if (session == null) return;
    await widget.database.saveSessions([session]);
    await _showLocal();
    if (mounted) await _open(session);
  }

  Future<void> _open(AttendanceSession session) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => SessionScreen(session: session, cloud: widget.cloud),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final sessions = _sessions;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Attendance sessions'),
        actions: [
          IconButton(
            onPressed: widget.onSignOut,
            icon: const Icon(Icons.logout),
            tooltip: 'Log out',
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _create,
        icon: const Icon(Icons.add),
        label: const Text('New session'),
      ),
      body: Column(
        children: [
          if (_offline)
            Material(
              color: Theme.of(context).colorScheme.tertiaryContainer,
              child: ListTile(
                leading: const Icon(Icons.cloud_off_outlined),
                title: const Text('Offline. Showing sessions saved here.'),
                trailing: TextButton(
                  onPressed: _refresh,
                  child: const Text('Try again'),
                ),
              ),
            ),
          Expanded(
            child: switch (sessions) {
              null => const Center(child: CircularProgressIndicator()),
              [] => const CenteredMessage(
                icon: Icons.qr_code_2,
                title: 'No sessions yet',
                text:
                    'Create a session at the start of a lecture and show its '
                    'QR code to your students.',
              ),
              _ => RefreshIndicator(
                onRefresh: _refresh,
                child: ListView.builder(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.only(bottom: 96),
                  itemCount: sessions.length,
                  itemBuilder: (_, index) {
                    final session = sessions[index];
                    final now = DateTime.now();
                    return ListTile(
                      title: Text(session.subject),
                      subtitle: Text(formatDateTime(session.sessionDate)),
                      trailing: Text(
                        session.hasExpired(now)
                            ? 'Ended'
                            : now.isBefore(session.sessionDate)
                            ? 'Upcoming'
                            : 'Open',
                      ),
                      onTap: () => _open(session),
                    );
                  },
                ),
              ),
            },
          ),
        ],
      ),
    );
  }
}
