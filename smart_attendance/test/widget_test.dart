import 'package:flutter_test/flutter_test.dart';
import 'package:smart_attendance/screens/setup_screen.dart';

void main() {
  testWidgets('the app explains how to connect Firebase', (tester) async {
    await tester.pumpWidget(const SetupScreen());
    expect(find.text('Firebase is not connected yet'), findsOneWidget);
    expect(find.textContaining('flutterfire configure'), findsOneWidget);
  });
}
