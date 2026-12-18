import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_flutter/pranadrive/patient_qr_payload.dart';

void main() {
  const json =
      '{"pid":"PC-RAJESH-01","n":"Rajesh Kumar","a":62,'
      '"bg":"B+","es":["PMJAY","CMCHIS"],"as":["PMJAY"]}';

  test('parses compact PranaCare JSON keys', () {
    final payload = PatientQrPayload.parse(json);
    expect(payload.patientId, 'PC-RAJESH-01');
    expect(payload.name, 'Rajesh Kumar');
    expect(payload.age, '62');
    expect(payload.bloodGroup, 'B+');
    expect(payload.eligibleSchemes, ['PMJAY', 'CMCHIS']);
    expect(payload.appliedSchemes, ['PMJAY']);
  });

  test('parses a relative patient-card route with encoded Base64', () {
    final data = base64.encode(utf8.encode(json));
    final payload = PatientQrPayload.parse(
      '/patient-card/PC-RAJESH-01?d=${Uri.encodeQueryComponent(data)}',
    );
    expect(payload.patientId, 'PC-RAJESH-01');
    expect(payload.eligibleSchemes, ['PMJAY', 'CMCHIS']);
  });

  test('parses a full URL with unpadded Base64url data', () {
    final data = base64Url.encode(utf8.encode(json)).replaceAll('=', '');
    final payload = PatientQrPayload.parse(
      'https://care.example/patient-card/PC-RAJESH-01?d=$data',
    );
    expect(payload.name, 'Rajesh Kumar');
    expect(payload.appliedSchemes, ['PMJAY']);
  });

  test('rejects malformed and unsupported QR values', () {
    expect(
      () => PatientQrPayload.parse('/patient-card/id?d=%%%'),
      throwsFormatException,
    );
    expect(
      () => PatientQrPayload.parse('{"unrelated":true}'),
      throwsFormatException,
    );
  });
}
