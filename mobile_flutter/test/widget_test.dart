import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_flutter/main.dart';
import 'package:mobile_flutter/pranacare/models/pranacare_models.dart';
import 'package:mobile_flutter/pranacare/state/pranacare_controller.dart';

void main() {
  testWidgets('PranaCareApp launches login screen', (WidgetTester tester) async {
    await tester.pumpWidget(const PranaCareApp());
    expect(find.text('PranaCare'), findsOneWidget);
  });

  test('Patient QR payload encodes and decodes profile + schemes cleanly', () {
    final controller = PranaCareController();
    final payload = controller.buildPatientQrPayload();

    expect(payload.startsWith('/patient-card/PC-RAJESH-01?d='), isTrue);
    // Ensure no raw ABHA/Aadhaar government ID is embedded in QR payload
    expect(payload.contains('91-4820-1194-3302'), isFalse);

    final decoded = PatientCardData.parseQrPayload(payload);
    expect(decoded, isNotNull);
    expect(decoded!.fullName, 'Rajesh Kumar');
    expect(decoded.age, 34);
    expect(decoded.bloodGroup, 'O-');
    expect(decoded.eligibleSchemes, isNotEmpty);
    expect(decoded.appliedSchemes.length, 2);
    expect(decoded.appliedSchemes.first.status, 'Approved');
    expect(PatientCardData.parseQrPayload('invalid-qr-text'), isNull);

    controller.dispose();
  });
}
