import 'dart:convert';

class PatientQrPayload {
  const PatientQrPayload({
    this.patientId,
    this.name,
    this.age,
    this.bloodGroup,
    this.scheme,
    this.eligibleSchemes = const [],
    this.appliedSchemes = const [],
  });

  final String? patientId;
  final String? name;
  final String? age;
  final String? bloodGroup;
  final String? scheme;
  final List<String> eligibleSchemes;
  final List<String> appliedSchemes;

  static PatientQrPayload parse(String rawValue) {
    final value = rawValue.trim();
    final decoded = value.startsWith('{')
        ? jsonDecode(value)
        : _decodeRoutePayload(value);
    if (decoded is! Map) {
      throw const FormatException('Patient card must contain a JSON object');
    }

    final values = <String, Object?>{
      for (final entry in decoded.entries)
        if (entry.key is String)
          (entry.key as String).trim().toLowerCase(): entry.value,
    };
    final payload = PatientQrPayload(
      patientId: _readText(values, const [
        'pid',
        'patientid',
        'patient_id',
        'id',
        'abhaid',
        'abha_id',
      ]),
      name: _readText(values, const [
        'n',
        'full_name',
        'name',
        'patientname',
        'patient_name',
      ]),
      age: _readText(values, const ['a', 'age']),
      bloodGroup: _readText(values, const [
        'bg',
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
      eligibleSchemes: _readList(values, const ['es', 'eligible_schemes']),
      appliedSchemes: _readList(values, const ['as', 'applied_schemes']),
    );
    if (payload.patientId == null &&
        payload.name == null &&
        payload.age == null &&
        payload.bloodGroup == null &&
        payload.scheme == null &&
        payload.eligibleSchemes.isEmpty &&
        payload.appliedSchemes.isEmpty) {
      throw const FormatException('Invalid or expired patient QR code');
    }
    return payload;
  }

  static Map<String, dynamic> _decodeRoutePayload(String raw) {
    final uri = Uri.tryParse(raw);
    if (uri == null || !uri.path.contains('/patient-card/')) {
      throw const FormatException('Unsupported patient QR format');
    }
    final segments = uri.pathSegments;
    final marker = segments.lastIndexOf('patient-card');
    if (marker < 0 || marker + 1 >= segments.length) {
      throw const FormatException('Patient ID is missing from QR route');
    }
    final encoded = uri.queryParameters['d'];
    if (encoded == null || encoded.trim().isEmpty) {
      throw const FormatException('Embedded patient data is missing');
    }
    // Uri.queryParameters decodes form-style '+' as a space. Restore it before
    // Base64 decoding; Base64url alphabets are accepted as well.
    var normalized = encoded
        .replaceAll(' ', '+')
        .replaceAll('-', '+')
        .replaceAll('_', '/');
    normalized = normalized.replaceAll(RegExp(r'\s'), '');
    normalized += '=' * ((4 - normalized.length % 4) % 4);
    try {
      final jsonText = utf8.decode(base64.decode(normalized));
      final payload = jsonDecode(jsonText);
      if (payload is! Map<String, dynamic>) {
        throw const FormatException('Embedded patient data is not an object');
      }
      final result = Map<String, dynamic>.from(payload);
      result.putIfAbsent('patient_id', () => segments[marker + 1]);
      return result;
    } on FormatException {
      rethrow;
    } on Object {
      throw const FormatException('Embedded patient data could not be decoded');
    }
  }
}

String? _readText(Map<String, Object?> values, List<String> keys) {
  for (final key in keys) {
    final value = values[key];
    if (value is String && value.trim().isNotEmpty) return value.trim();
    if (value is num) return value.toString();
    if (value is List) {
      final items = value
          .whereType<Object>()
          .map((item) => '$item'.trim())
          .where((item) => item.isNotEmpty)
          .toList(growable: false);
      if (items.isNotEmpty) return items.join(', ');
    }
  }
  return null;
}

List<String> _readList(Map<String, Object?> values, List<String> keys) {
  for (final key in keys) {
    final value = values[key];
    if (value is List) {
      return value
          .whereType<Object>()
          .map((item) => '$item'.trim())
          .where((item) => item.isNotEmpty)
          .toList(growable: false);
    }
    if (value is String && value.trim().isNotEmpty) {
      return value
          .split(',')
          .map((item) => item.trim())
          .where((item) => item.isNotEmpty)
          .toList(growable: false);
    }
  }
  return const [];
}
