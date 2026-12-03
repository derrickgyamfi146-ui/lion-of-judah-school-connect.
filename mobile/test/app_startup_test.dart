import 'package:flutter_test/flutter_test.dart';
import 'package:lion_of_judah_school_connect/main.dart';

void main() {
  testWidgets('setup opens the paper-first school office workspace',
      (tester) async {
    await tester.pumpWidget(const SchoolSetupApp(
      message: 'The shared school service is not connected yet.',
      detail: 'Office-first setup information.',
    ));

    expect(find.text('School office'), findsOneWidget);
    expect(find.text('Lion of Judah\nSchool Connect'), findsOneWidget);
    expect(find.text('Student registration'), findsOneWidget);
    expect(find.text('Classes and subjects'), findsOneWidget);
    expect(find.text('Attendance'), findsOneWidget);
    expect(find.text('Results'), findsOneWidget);
    expect(find.text('School fees'), findsOneWidget);
    expect(find.text('Parent communication'), findsOneWidget);
  });

  testWidgets('setup clearly says that records are not live yet',
      (tester) async {
    await tester.pumpWidget(const SchoolSetupApp(
      message: 'Secure services are not configured.',
      detail: 'The school service is required.',
    ));

    expect(find.text('Secure shared school database'), findsOneWidget);
    expect(find.text('Not connected'), findsOneWidget);
    expect(find.text('Real school records'), findsOneWidget);
    expect(find.text('Not loaded'), findsOneWidget);
    expect(find.textContaining('No student or parent records are stored here'),
        findsOneWidget);
    expect(find.text('Sign in'), findsNothing);
  });
}
