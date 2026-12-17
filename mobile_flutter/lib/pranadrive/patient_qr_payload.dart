import 'dart:convert';

class PatientQrPayload {
  const PatientQrPayload({
    this.patientId,
    this.name,
    this.bloodGroup,
    this.scheme,
  });

  final String? patientId;
  final String? name;
  final String? bloodGroup;
  final String? scheme;

  static PatientQrPayload parse(String rawValue) {
    final decoded = jsonDecode(rawValue);
    if (decoded is! Map) {
      throw const FormatException('Patient card must contain a JSON object');
    }

    final values = <String, Object?>{
      for (final entry in decoded.entries)
        if (entry.key is String)
          (entry.key as String).trim().toLowerCase(): entry.value,
    };
    return PatientQrPayload(
      patientId: _readText(values, const [
        'patientid',
        'patient_id',
        'id',
        'abhaid',
        'abha_id',
      ]),
      name: _readText(values, const ['name', 'patientname', 'patient_name']),
      bloodGroup: _readText(values, const [
        'bloodgroup',
        'blood_group',
        'blood',
      ]),
      scheme: _readText(values, const [
        'scheme',
        'card',
        'payment',
        'paymentcard',
      ]),
    );
  }
}

String? _readText(Map<String, Object?> values, List<String> keys) {
  for (final key in keys) {
    final value = values[key];
    if (value is String && value.trim().isNotEmpty) return value.trim();
    if (value is num) return value.toString();
  }
  return null;
}
