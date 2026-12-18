import 'dart:convert';

/// Core patient emergency & baseline health profile.
class PatientProfile {
  final String abhaId;
  final String fullName;
  final int age;
  final String sex; // MALE, FEMALE, OTHER
  final String bloodGroup; // O+, O-, A+, A-, B+, B-, AB+, AB-, UNKNOWN
  final List<String> allergies;
  final List<String> chronicConditions;
  final List<String> medications;
  final String emergencyContactName;
  final String emergencyPhone;
  final String scheme; // CMCHIS, PM_JAY, PRIVATE_CASHLESS, SELF_PAY
  final String policyNo;
  final bool shareInEmergency;
  final bool unconsciousMode;

  const PatientProfile({
    required this.abhaId,
    required this.fullName,
    required this.age,
    required this.sex,
    required this.bloodGroup,
    required this.allergies,
    required this.chronicConditions,
    required this.medications,
    required this.emergencyContactName,
    required this.emergencyPhone,
    required this.scheme,
    required this.policyNo,
    this.shareInEmergency = true,
    this.unconsciousMode = false,
  });

  /// Returns a lightweight, URL-safe route link with compact offline JSON
  /// fallback (`?d=...`). Never embeds raw government IDs, passwords, or DB keys.
  String toPatientCardQrPayload({
    required String patientId,
    required List<String> eligibleSchemes,
    required List<AppliedScheme> appliedSchemes,
  }) {
    final effectiveBlood = unconsciousMode ? 'UNKNOWN' : bloodGroup;
    final compact = <String, dynamic>{
      'pid': unconsciousMode ? 'UNKNOWN' : patientId,
      'n': fullName,
      'a': age,
      'bg': effectiveBlood,
      'es': eligibleSchemes,
      'as': appliedSchemes.map((s) => s.toCompactJson()).toList(),
    };
    final encoded = base64UrlEncode(utf8.encode(jsonEncode(compact)));
    final safeId = Uri.encodeComponent(unconsciousMode ? 'UNKNOWN' : patientId);
    return '/patient-card/$safeId?d=$encoded';
  }

  /// Backward-compatible alias for emergency QR generation.
  String toEmergencyQrJson() => toPatientCardQrPayload(
        patientId: 'PC-${fullName.split(' ').first.toUpperCase()}-01',
        eligibleSchemes: [scheme],
        appliedSchemes: const [],
      );

  PatientProfile copyWith({
    String? abhaId,
    String? fullName,
    int? age,
    String? sex,
    String? bloodGroup,
    List<String>? allergies,
    List<String>? chronicConditions,
    List<String>? medications,
    String? emergencyContactName,
    String? emergencyPhone,
    String? scheme,
    String? policyNo,
    bool? shareInEmergency,
    bool? unconsciousMode,
  }) {
    return PatientProfile(
      abhaId: abhaId ?? this.abhaId,
      fullName: fullName ?? this.fullName,
      age: age ?? this.age,
      sex: sex ?? this.sex,
      bloodGroup: bloodGroup ?? this.bloodGroup,
      allergies: allergies ?? this.allergies,
      chronicConditions: chronicConditions ?? this.chronicConditions,
      medications: medications ?? this.medications,
      emergencyContactName: emergencyContactName ?? this.emergencyContactName,
      emergencyPhone: emergencyPhone ?? this.emergencyPhone,
      scheme: scheme ?? this.scheme,
      policyNo: policyNo ?? this.policyNo,
      shareInEmergency: shareInEmergency ?? this.shareInEmergency,
      unconsciousMode: unconsciousMode ?? this.unconsciousMode,
    );
  }

  Map<String, dynamic> toJson() => {
        'abha_id': abhaId,
        'full_name': fullName,
        'age': age,
        'sex': sex,
        'blood_group': unconsciousMode ? 'UNKNOWN' : bloodGroup,
        'scheme': scheme,
        'policy_no': policyNo,
        'allergies': allergies,
        'chronic_conditions': chronicConditions,
        'medications': medications,
        'emergency_contact_name': emergencyContactName,
        'emergency_phone': emergencyPhone,
        'unconscious_flag': unconsciousMode,
      };

  factory PatientProfile.fromJson(Map<String, dynamic> json) {
    return PatientProfile(
      abhaId: (json['abha_id'] ?? '91-4820-1194-3302').toString(),
      fullName: (json['full_name'] ?? 'Rajesh Kumar').toString(),
      age: (json['age'] is num) ? (json['age'] as num).toInt() : 34,
      sex: (json['sex'] ?? 'MALE').toString(),
      bloodGroup: (json['blood_group'] ?? 'O-').toString(),
      allergies: List<String>.from(json['allergies'] ?? const ['Penicillin']),
      chronicConditions: List<String>.from(json['chronic_conditions'] ?? const ['Asthma']),
      medications: List<String>.from(json['medications'] ?? const ['Salbutamol Inhaler']),
      emergencyContactName: (json['emergency_contact_name'] ?? 'Meena K. (Spouse)').toString(),
      emergencyPhone: (json['emergency_phone'] ?? '+91 98400 12345').toString(),
      scheme: (json['scheme'] ?? 'CMCHIS').toString(),
      policyNo: (json['policy_no'] ?? 'Policy #TN-88412 • Valid till 2027').toString(),
      unconsciousMode: json['crossmatch_required'] == true || json['unconscious_flag'] == true,
    );
  }
}

/// Attached health document metadata.
class HealthDocument {
  final String docId;
  final String docType; // PRESCRIPTION, INSURANCE_CARD, LAB_REPORT, DISCHARGE_SUMMARY, ALLERGY_CARD
  final String displayName;
  final String mimeType;
  final int sizeBytes;
  final String note;
  final bool synced;
  final String uploadedAt;

  const HealthDocument({
    required this.docId,
    required this.docType,
    required this.displayName,
    required this.mimeType,
    required this.sizeBytes,
    this.note = '',
    this.synced = true,
    required this.uploadedAt,
  });

  String get formattedSize {
    if (sizeBytes >= 1024 * 1024) {
      return '${(sizeBytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    final kb = (sizeBytes / 1024).round();
    return '$kb KB';
  }

  HealthDocument copyWith({bool? synced}) {
    return HealthDocument(
      docId: docId,
      docType: docType,
      displayName: displayName,
      mimeType: mimeType,
      sizeBytes: sizeBytes,
      note: note,
      synced: synced ?? this.synced,
      uploadedAt: uploadedAt,
    );
  }

  factory HealthDocument.fromJson(Map<String, dynamic> json) {
    return HealthDocument(
      docId: (json['doc_id'] ?? '').toString(),
      docType: (json['doc_type'] ?? 'PRESCRIPTION').toString(),
      displayName: (json['display_name'] ?? 'document.jpg').toString(),
      mimeType: (json['mime_type'] ?? 'image/jpeg').toString(),
      sizeBytes: (json['size_bytes'] is num) ? (json['size_bytes'] as num).toInt() : 102400,
      note: (json['note'] ?? '').toString(),
      synced: true,
      uploadedAt: (json['uploaded_at'] ?? '').toString(),
    );
  }
}

/// Insurance scheme summary for the Scheme Wallet tab.
class InsuranceScheme {
  final String code; // CMCHIS, PM_JAY, PRIVATE_CASHLESS, SELF_PAY
  final String title;
  final String policySubtitle;
  final bool verified;
  final String? linkedDocName;

  const InsuranceScheme({
    required this.code,
    required this.title,
    required this.policySubtitle,
    required this.verified,
    this.linkedDocName,
  });

  InsuranceScheme copyWith({
    String? code,
    String? title,
    String? policySubtitle,
    bool? verified,
    String? linkedDocName,
  }) {
    return InsuranceScheme(
      code: code ?? this.code,
      title: title ?? this.title,
      policySubtitle: policySubtitle ?? this.policySubtitle,
      verified: verified ?? this.verified,
      linkedDocName: linkedDocName ?? this.linkedDocName,
    );
  }
}

/// DPDP Act compliant consent & data access audit entry.
class ConsentReceipt {
  final String consentId;
  final String requester;
  final String timestampLabel;
  final String purpose;
  final String sharedScope;
  final String? expiryLabel;

  const ConsentReceipt({
    required this.consentId,
    required this.requester,
    required this.timestampLabel,
    required this.purpose,
    required this.sharedScope,
    this.expiryLabel,
  });

  factory ConsentReceipt.fromJson(Map<String, dynamic> json) {
    final scopeList = json['scope'];
    final scopeStr = scopeList is List ? scopeList.join(', ') : (json['shared_scope'] ?? 'Blood, Allergies').toString();
    return ConsentReceipt(
      consentId: (json['consent_id'] ?? 'CR-2026-0099').toString(),
      requester: (json['requester_role'] ?? 'System').toString(),
      timestampLabel: (json['granted_at'] ?? 'Just now').toString(),
      purpose: (json['purpose'] ?? 'Emergency Triage Match').toString(),
      sharedScope: scopeStr,
      expiryLabel: json['expires_at'] != null ? 'Expires in 60 min' : null,
    );
  }
}

/// Result of evaluating NBTC blood donor eligibility rules.
class DonorEligibility {
  final bool eligible;
  final int requiredCooldownDays;
  final DateTime nextEligibleDate;
  final List<String> reasons;

  const DonorEligibility({
    required this.eligible,
    required this.requiredCooldownDays,
    required this.nextEligibleDate,
    required this.reasons,
  });
}

/// Incoming urgent blood bank replenishment request.
class BloodRequest {
  final String alertId;
  final String centreName;
  final String bloodGroup;
  final String coarseZone;
  final String transferRef;
  final bool respondedYes;
  final bool dismissed;

  const BloodRequest({
    required this.alertId,
    required this.centreName,
    required this.bloodGroup,
    required this.coarseZone,
    required this.transferRef,
    this.respondedYes = false,
    this.dismissed = false,
  });

  BloodRequest copyWith({bool? respondedYes, bool? dismissed}) {
    return BloodRequest(
      alertId: alertId,
      centreName: centreName,
      bloodGroup: bloodGroup,
      coarseZone: coarseZone,
      transferRef: transferRef,
      respondedYes: respondedYes ?? this.respondedYes,
      dismissed: dismissed ?? this.dismissed,
    );
  }
}

/// Healthcare scheme application record displayed on the scanned Patient Card.
class AppliedScheme {
  final String name;
  final String status; // Applied, Pending, Approved
  final String? date;

  const AppliedScheme({
    required this.name,
    required this.status,
    this.date,
  });

  Map<String, dynamic> toCompactJson() => {
        'n': name,
        's': status,
        if (date != null) 'd': date,
      };

  factory AppliedScheme.fromJson(Map<String, dynamic> json) {
    return AppliedScheme(
      name: (json['n'] ?? json['name'] ?? '').toString(),
      status: (json['s'] ?? json['status'] ?? 'Applied').toString(),
      date: (json['d'] ?? json['date'])?.toString(),
    );
  }
}

/// Decoded patient card summary shown after scanning a QR code or opening `/patient-card/<id>`.
class PatientCardData {
  final String patientId;
  final String fullName;
  final int age;
  final String bloodGroup;
  final List<String> eligibleSchemes;
  final List<AppliedScheme> appliedSchemes;
  final bool isFromFallback;

  const PatientCardData({
    required this.patientId,
    required this.fullName,
    required this.age,
    required this.bloodGroup,
    required this.eligibleSchemes,
    required this.appliedSchemes,
    this.isFromFallback = false,
  });

  /// Parses `/patient-card/<id>?d=<base64url>`, full URLs, or compact JSON.
  /// Returns `null` if the payload is invalid or empty.
  static PatientCardData? parseQrPayload(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;

    // 1. Try route or URL format: `/patient-card/<id>?d=<base64url>`
    if (trimmed.contains('/patient-card/')) {
      final uri = Uri.tryParse(trimmed);
      if (uri == null) return null;
      final segments = uri.pathSegments;
      final idx = segments.indexOf('patient-card');
      if (idx == -1 || idx + 1 >= segments.length) return null;
      final pid = Uri.decodeComponent(segments[idx + 1]).trim();
      if (pid.isEmpty) return null;

      final encodedData = uri.queryParameters['d'];
      if (encodedData != null && encodedData.isNotEmpty) {
        try {
          final jsonStr = utf8.decode(base64Url.decode(encodedData));
          final decoded = jsonDecode(jsonStr);
          if (decoded is Map<String, dynamic>) {
            return _fromCompactMap(decoded, fallbackPid: pid);
          }
        } catch (_) {
          // Malformed embedded fallback; still allow fetching by patientId
        }
      }

      return PatientCardData(
        patientId: pid,
        fullName: '',
        age: 0,
        bloodGroup: 'UNKNOWN',
        eligibleSchemes: const [],
        appliedSchemes: const [],
        isFromFallback: false,
      );
    }

    // 2. Try raw JSON format
    if (trimmed.startsWith('{')) {
      try {
        final decoded = jsonDecode(trimmed);
        if (decoded is Map<String, dynamic>) {
          return _fromCompactMap(decoded);
        }
      } catch (_) {
        return null;
      }
    }

    return null;
  }

  static PatientCardData? _fromCompactMap(
    Map<String, dynamic> map, {
    String? fallbackPid,
  }) {
    final pid = (map['pid'] ?? map['patient_id'] ?? fallbackPid ?? '').toString().trim();
    final name = (map['n'] ?? map['full_name'] ?? map['name'] ?? '').toString().trim();
    if (pid.isEmpty && name.isEmpty) return null;

    final rawAge = map['a'] ?? map['age'] ?? 0;
    final age = rawAge is num ? rawAge.toInt() : (int.tryParse(rawAge.toString()) ?? 0);
    final bg = (map['bg'] ?? map['blood_group'] ?? 'UNKNOWN').toString();

    final rawEligible = map['es'] ?? map['eligible_schemes'];
    final eligible = rawEligible is List
        ? rawEligible.map((e) => e.toString()).where((e) => e.isNotEmpty).toList()
        : (map['scheme'] != null ? [map['scheme'].toString()] : <String>[]);

    final rawApplied = map['as'] ?? map['applied_schemes'];
    final applied = rawApplied is List
        ? rawApplied
            .whereType<Map>()
            .map((e) => AppliedScheme.fromJson(Map<String, dynamic>.from(e)))
            .where((s) => s.name.isNotEmpty)
            .toList()
        : <AppliedScheme>[];

    return PatientCardData(
      patientId: pid.isEmpty ? 'UNKNOWN' : pid,
      fullName: name.isEmpty ? 'Patient ($pid)' : name,
      age: age,
      bloodGroup: bg,
      eligibleSchemes: eligible,
      appliedSchemes: applied,
      isFromFallback: true,
    );
  }
}
