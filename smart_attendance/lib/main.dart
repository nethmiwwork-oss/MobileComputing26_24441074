import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:sqflite/sqflite.dart' show databaseFactory;

import 'app.dart';
import 'data/local_database.dart';
import 'firebase/auth_service.dart';
import 'firebase_options.dart';
import 'screens/setup_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final options = DefaultFirebaseOptions.currentPlatform;
  if (options.apiKey == 'NOT_CONFIGURED') {
    runApp(const SetupScreen());
    return;
  }

  await Firebase.initializeApp(options: options);
  final firestore = FirebaseFirestore.instance;
  // SQLite is the only offline store. With Firestore's own cache switched on
  // there would be two queues, and the measurements would mix them up.
  firestore.settings = const Settings(persistenceEnabled: false);

  final database = await LocalDatabase.open(
    databaseFactory,
    'smart_attendance.db',
  );
  runApp(
    SmartAttendanceApp(
      database: database,
      firestore: firestore,
      auth: AuthService(FirebaseAuth.instance, firestore, database),
    ),
  );
}
