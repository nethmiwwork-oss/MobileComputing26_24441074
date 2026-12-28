import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import 'data/local_database.dart';
import 'firebase/auth_service.dart';
import 'firebase/firestore_attendance_cloud.dart';
import 'firebase/firestore_session_cloud.dart';
import 'models/app_user.dart';
import 'screens/lecturer_home_screen.dart';
import 'screens/login_screen.dart';
import 'screens/student_home_screen.dart';
import 'services/connectivity_monitor.dart';
import 'theme.dart';

class SmartAttendanceApp extends StatelessWidget {
  const SmartAttendanceApp({
    required this.database,
    required this.firestore,
    required this.auth,
    super.key,
  });

  final LocalDatabase database;
  final FirebaseFirestore firestore;
  final AuthService auth;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Smart Attendance',
    theme: buildTheme(Brightness.light),
    darkTheme: buildTheme(Brightness.dark),
    home: AuthGate(database: database, firestore: firestore, auth: auth),
  );
}

/// Shows the login screen, or the home screen that matches the user's role.
class AuthGate extends StatefulWidget {
  const AuthGate({
    required this.database,
    required this.firestore,
    required this.auth,
    super.key,
  });

  final LocalDatabase database;
  final FirebaseFirestore firestore;
  final AuthService auth;

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  final _connectivity = ConnectivityMonitor();
  late final _sessionCloud = FirestoreSessionCloud(widget.firestore);
  bool _loading = true;
  AppUser? _user;

  @override
  void initState() {
    super.initState();
    unawaited(_restore());
  }

  Future<void> _restore() async {
    final user = await widget.auth.restore();
    if (!mounted) return;
    setState(() {
      _user = user;
      _loading = false;
    });
    if (user == null) return;
    // Open with the saved profile, then check if the role has changed.
    final fresh = await widget.auth.refreshProfile();
    if (mounted && fresh != null && _user?.id == fresh.id) {
      setState(() => _user = fresh);
    }
  }

  Future<void> _signOut() async {
    await widget.auth.signOut();
    if (mounted) setState(() => _user = null);
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final user = _user;
    if (user == null) {
      return LoginScreen(
        auth: widget.auth,
        onSignedIn: (user) => setState(() => _user = user),
      );
    }
    return switch (user.role) {
      UserRole.student => StudentHomeScreen(
        key: ValueKey(user.id),
        user: user,
        database: widget.database,
        cloud: FirestoreAttendanceCloud(widget.firestore),
        benchmarkCloud: FirestoreAttendanceCloud.benchmark(widget.firestore),
        connectivity: _connectivity,
        onSignOut: _signOut,
      ),
      UserRole.lecturer => LecturerHomeScreen(
        key: ValueKey(user.id),
        user: user,
        database: widget.database,
        cloud: _sessionCloud,
        onSignOut: _signOut,
      ),
    };
  }
}
