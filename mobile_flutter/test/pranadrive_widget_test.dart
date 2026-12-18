import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_flutter/pranadrive/pranadrive_app.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets(
    'system back returns to the previous screen without losing state',
    (tester) async {
      await tester.pumpWidget(const PranaDriveApp());
      await tester.tap(find.text('TN-01-G-1084'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('CHECK AMBULANCE'));
      await tester.pumpAndSettle();

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('CHECK AMBULANCE'), findsOneWidget);

      await tester.tap(find.text('CHECK AMBULANCE'));
      await tester.pumpAndSettle();
      expect(find.text('Ambulance: TN-01-G-1084'), findsOneWidget);
    },
  );

  testWidgets('vehicle pairing and language changes use local state', (
    tester,
  ) async {
    await tester.pumpWidget(const PranaDriveApp());

    expect(find.text('PranaDrive'), findsOneWidget);
    await tester.tap(find.text('TN-01-G-1084'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('CHECK AMBULANCE'));
    await tester.pumpAndSettle();
    expect(find.text('Ambulance: TN-01-G-1084'), findsOneWidget);
    expect(find.text('Karthik R.'), findsOneWidget);

    await tester.ensureVisible(find.text('தமிழ்'));
    await tester.tap(find.text('தமிழ்'));
    await tester.pumpAndSettle();

    expect(find.text('உங்கள் பெயரைத் தேர்ந்தெடுக்கவும்'), findsOneWidget);
    expect(find.text('பணியைத் தொடங்கவும்'), findsOneWidget);
  });

  testWidgets('Bluetooth tap immediately opens the sensor picker', (
    tester,
  ) async {
    await tester.pumpWidget(const PranaDriveApp());
    await tester.tap(find.text('TN-01-G-1084'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('CHECK AMBULANCE'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Karthik R.'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('START DUTY'));
    await tester.tap(find.text('START DUTY'));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Sensor: Off'));
    await tester.tap(find.text('Sensor: Off'));
    await tester.pump();

    expect(find.text('Choose the sensor to connect'), findsOneWidget);
    expect(find.text('Retry Scan'), findsOneWidget);
  });

  testWidgets('active shift exposes a cancellable End Shift action', (
    tester,
  ) async {
    await tester.pumpWidget(const PranaDriveApp());
    await tester.tap(find.text('TN-01-G-1084'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('CHECK AMBULANCE'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Karthik R.'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('START DUTY'));
    await tester.tap(find.text('START DUTY'));
    await tester.pumpAndSettle();

    expect(find.text('End Shift'), findsOneWidget);
    await tester.tap(find.text('End Shift'));
    await tester.pumpAndSettle();
    expect(
      find.text('End this shift and clear the active driver session?'),
      findsOneWidget,
    );

    await tester.tap(find.text('Stay'));
    await tester.pumpAndSettle();
    expect(find.text('End Shift'), findsOneWidget);
    expect(find.text('YOU ARE READY'), findsOneWidget);
  });
}
