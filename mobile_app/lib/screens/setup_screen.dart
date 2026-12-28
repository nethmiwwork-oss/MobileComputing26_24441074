import 'package:flutter/material.dart';

import '../theme.dart';
import '../widgets/messages.dart';

/// Shown until the app is connected to a Firebase project.
class SetupScreen extends StatelessWidget {
  const SetupScreen({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Smart Attendance',
    theme: buildTheme(Brightness.light),
    darkTheme: buildTheme(Brightness.dark),
    home: const Scaffold(
      body: SafeArea(
        child: CenteredMessage(
          icon: Icons.cloud_off_outlined,
          title: 'Firebase is not connected yet',
          text:
              'Run "flutterfire configure" in the project folder, then start '
              'the app again. README.md, step 3, explains how.',
        ),
      ),
    ),
  );
}
