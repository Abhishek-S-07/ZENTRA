import 'dart:async';
import 'dart:typed_data';
import 'package:material_ui/material_ui.dart';
import '../models/pranacare_models.dart';
import '../pranacare_config.dart';
import '../pranacare_l10n.dart';
import '../services/pranacare_api.dart';
import '../services/tts_service.dart';

/// Central state controller for PranaCare (`ChangeNotifier`).
///
/// Holds patient profile, attached documents, scheme wallet, DPDP consent
/// audit history, blood donor eligibility state, and offline-first sync status.
class PranaCareController extends ChangeNotifier {
  final PranaCareApi api = PranaCareApi();
  final TtsService tts = TtsService();
  StreamSubscription<Map<String, dynamic>>? _wsSub;
  bool _disposed = false;

  String langCode = 'en';
  bool isOnline = false;
  bool offlineMockMode = false;
  bool isLoggedIn = false;
  bool isProfileDeleted = false;
  int currentTabIndex = 0;

  late PatientProfile profile;
  late List<HealthDocument> documents;
  late InsuranceScheme primaryScheme;
  late InsuranceScheme secondaryScheme;
  late List<AppliedScheme> appliedSchemes;
  late List<ConsentReceipt> consentReceipts;
  late BloodRequest urgentRequest;

  // Donor form state
  bool willingToDonate = true;
  String donorBloodGroup = 'O-';
  String donorSex = 'MALE';
  DateTime donorDob = DateTime(1992, 6, 14);
  DateTime? donorLastDonation = DateTime(2026, 7, 10);
  bool donorNeverDonated = false;
  String donorZone = 'ANNA_UNIV_GUINDY';
  bool noEmergencyShift24h = true;
  bool donorDpdpConsent = false; // Unticked by default per DPDP
  bool donorOptedIn = false;

  static const List<Map<String, String>> chennaiZones = [
    {'code': 'ANNA_UNIV_GUINDY', 'label': 'Guindy / Anna Univ'},
    {'code': 'ADYAR', 'label': 'Adyar / Besant Nagar'},
    {'code': 'T_NAGAR', 'label': 'T. Nagar / Saidapet'},
    {'code': 'VELACHERY', 'label': 'Velachery / Pallikaranai'},
    {'code': 'EGMORE', 'label': 'Egmore / RGGGH'},
  ];

  PranaCareController() {
    _seedDemoData();
    _initBackend();
  }

  String tr(String key) => PranaCareL10n.t(langCode, key);

  void _seedDemoData() {
    isProfileDeleted = false;
    profile = const PatientProfile(
      abhaId: PranaCareConfig.defaultAbhaId,
      fullName: 'Rajesh Kumar',
      age: 34,
      sex: 'MALE',
      bloodGroup: 'O-',
      allergies: ['Penicillin'],
      chronicConditions: ['Asthma'],
      medications: ['Salbutamol Inhaler'],
      emergencyContactName: 'Meena K. (Spouse)',
      emergencyPhone: '+91 98400 12345',
      scheme: 'CMCHIS',
      policyNo: 'Policy #TN-88412 • Valid till 2027',
      shareInEmergency: true,
      unconsciousMode: false,
    );

    documents = [
      const HealthDocument(
        docId: 'doc-rx-01',
        docType: 'PRESCRIPTION',
        displayName: 'rx_checkup.jpg',
        mimeType: 'image/jpeg',
        sizeBytes: 320 * 1024,
        note: 'Pulmonology follow-up',
        synced: true,
        uploadedAt: 'Today, 10:02 AM',
      ),
      const HealthDocument(
        docId: 'doc-ins-02',
        docType: 'INSURANCE_CARD',
        displayName: 'cmchis_card.pdf',
        mimeType: 'application/pdf',
        sizeBytes: 1126 * 1024,
        note: 'Tamil Nadu CMCHIS card',
        synced: true,
        uploadedAt: 'Today, 09:55 AM',
      ),
    ];

    primaryScheme = const InsuranceScheme(
      code: 'CMCHIS',
      title: 'CMCHIS — Tamil Nadu Health Insurance',
      policySubtitle: 'Policy #TN-88412 • Valid till 2027',
      verified: true,
      linkedDocName: 'cmchis_card.pdf',
    );

    secondaryScheme = const InsuranceScheme(
      code: 'PM_JAY',
      title: 'PM-JAY / Private Insurance',
      policySubtitle: 'Not linked yet',
      verified: false,
    );

    appliedSchemes = const [
      AppliedScheme(
        name: 'CMCHIS — Tamil Nadu Health Insurance',
        status: 'Approved',
        date: '12 Nov 2026',
      ),
      AppliedScheme(
        name: 'PM-JAY (Ayushman Bharat)',
        status: 'Pending',
        date: '05 Dec 2026',
      ),
    ];

    consentReceipts = [
      const ConsentReceipt(
        consentId: 'CR-2026-0091',
        requester: 'Ambulance A1 • Today, 10:14 AM',
        timestampLabel: 'Today, 10:14 AM',
        purpose: 'Emergency Triage Match',
        sharedScope: 'Blood, Allergies, Scheme',
        expiryLabel: 'Expires in 60 min',
      ),
      const ConsentReceipt(
        consentId: 'CR-2026-0088',
        requester: 'Self Sync • Today, 09:50 AM',
        timestampLabel: 'Today, 09:50 AM',
        purpose: 'ABHA Profile Lookup',
        sharedScope: 'Profile Summary',
      ),
    ];

    urgentRequest = const BloodRequest(
      alertId: 'ALT-104',
      centreName: 'Anna Univ Centre',
      bloodGroup: 'O-Negative',
      coarseZone: 'Guindy / Anna Univ',
      transferRef: 'XFER-204',
    );
  }

  Future<void> _initBackend() async {
    isOnline = await api.checkHealth();
    if (isOnline) {
      api.connectWebSocket();
      _wsSub?.cancel();
      _wsSub = api.liveEvents.listen(_handleWsEvent);
    }
    notifyListeners();
  }

  void _handleWsEvent(Map<String, dynamic> event) {
    final type = event['event']?.toString();
    final payload = event['payload'];
    if (type == 'DONOR_REPLENISHMENT_ALERT' && payload is Map<String, dynamic>) {
      urgentRequest = BloodRequest(
        alertId: (payload['alert_id'] ?? 'ALT-LIVE').toString(),
        centreName: (payload['facility_hint'] ?? 'Anna Univ Centre').toString(),
        bloodGroup: (payload['blood_group'] ?? 'O-').toString(),
        coarseZone: (payload['coarse_zone'] ?? 'Guindy / Anna Univ').toString(),
        transferRef: (payload['transfer_ref'] ?? 'XFER-204').toString(),
      );
      notifyListeners();
    } else if (type == 'CONSENT_RECEIPT_CREATED' && payload is Map<String, dynamic>) {
      consentReceipts.insert(0, ConsentReceipt.fromJson(payload));
      notifyListeners();
    }
  }

  void setLanguage(String code) {
    if (!PranaCareL10n.supportedCodes.contains(code)) return;
    langCode = code;
    notifyListeners();
  }

  void setTab(int index) {
    currentTabIndex = index;
    notifyListeners();
  }

  /// Speaks [text] in the currently selected language; invokes [onUnavailable]
  /// if TTS fails on web or missing device voice packs.
  Future<void> speakText(String text, {VoidCallback? onUnavailable}) async {
    final ok = await tts.speak(text, langCode);
    if (!ok && onUnavailable != null) {
      onUnavailable();
    }
  }

  String get patientCardId =>
      'PC-${profile.fullName.split(' ').first.toUpperCase()}-01';

  List<String> get eligibleSchemeNames => [
        if (primaryScheme.verified) primaryScheme.title,
        if (secondaryScheme.verified) secondaryScheme.title,
        if (!primaryScheme.verified && !secondaryScheme.verified)
          profile.scheme,
      ];

  String buildPatientQrPayload() => profile.toPatientCardQrPayload(
        patientId: patientCardId,
        eligibleSchemes: eligibleSchemeNames,
        appliedSchemes: appliedSchemes,
      );

  PatientCardData buildLocalPatientCard() => PatientCardData(
        patientId: profile.unconsciousMode ? 'UNKNOWN' : patientCardId,
        fullName: profile.fullName,
        age: profile.age,
        bloodGroup: profile.unconsciousMode ? 'UNKNOWN' : profile.bloodGroup,
        eligibleSchemes: eligibleSchemeNames,
        appliedSchemes: appliedSchemes,
        isFromFallback: true,
      );

  String buildProfileSpeechSummary() {
    final blood = profile.unconsciousMode ? 'UNKNOWN' : profile.bloodGroup;
    final allergies = profile.allergies.isEmpty ? 'None' : profile.allergies.join(', ');
    return '${profile.fullName}, ${profile.age} years. Blood group $blood. '
        'Allergies: $allergies. Scheme: ${profile.scheme}. '
        'Emergency contact: ${profile.emergencyContactName}, ${profile.emergencyPhone}.';
  }

  // --- Login & Onboarding ---

  Future<void> loginWithAbha(String abhaId) async {
    final cleanId = abhaId.trim().isEmpty ? PranaCareConfig.defaultAbhaId : abhaId.trim();
    final fetched = await api.lookupAbha(cleanId);
    if (fetched != null) {
      profile = fetched;
      isOnline = true;
    } else {
      profile = profile.copyWith(abhaId: cleanId);
    }
    isProfileDeleted = false;
    isLoggedIn = true;
    _appendReceipt(
      requester: 'ABDM Sandbox • Just now',
      purpose: 'ABHA Profile Lookup',
      sharedScope: 'ABHA ID, Blood Group, Scheme',
    );
    notifyListeners();
  }

  /// Simulates Aadhaar-linked OTP verification.
  /// The 12-digit number is validated in memory only and NEVER stored or logged.
  void loginWithSandboxOtp() {
    profile = profile.copyWith(abhaId: PranaCareConfig.defaultAbhaId);
    isProfileDeleted = false;
    isLoggedIn = true;
    _appendReceipt(
      requester: 'ABDM Sandbox • Just now',
      purpose: 'ABDM Sandbox Login • Consent Verified',
      sharedScope: 'Mock ABHA Token (${PranaCareConfig.defaultAbhaId})',
    );
    notifyListeners();
  }

  void skipEmergencyAccess() {
    isProfileDeleted = false;
    isLoggedIn = true;
    currentTabIndex = 0;
    notifyListeners();
  }

  // --- Profile & Documents ---

  /// Dynamic readiness score out of 4 based on profile completeness & documents.
  int get readinessScore {
    if (isProfileDeleted) return 0;
    int score = 0;
    if (profile.fullName.isNotEmpty && profile.bloodGroup.isNotEmpty) score++;
    if (profile.emergencyPhone.isNotEmpty) score++;
    if (documents.any((d) => d.docType != 'INSURANCE_CARD')) score++;
    if (documents.any(
      (d) =>
          d.docType == 'LAB_REPORT' ||
          d.docType == 'DISCHARGE_SUMMARY' ||
          d.docType == 'ALLERGY_CARD',
    )) {
      score++;
    }
    return score.clamp(0, 4);
  }

  Future<void> toggleUnconsciousMode(bool value) async {
    profile = profile.copyWith(unconsciousMode: value);
    _appendReceipt(
      requester: 'Emergency Toggle • Just now',
      purpose: value ? 'Unconscious ER Cross-Match Flag' : 'Emergency Mode Cleared',
      sharedScope: value ? 'Blood: UNKNOWN, Allergies, ICE' : 'Standard Profile',
    );
    await api.upsertProfile(profile);
    notifyListeners();
  }

  void toggleShareInEmergency(bool value) {
    profile = profile.copyWith(shareInEmergency: value);
    _appendReceipt(
      requester: 'Patient Control • Just now',
      purpose: value ? 'Emergency Sharing Enabled' : 'Emergency Sharing Paused',
      sharedScope: value ? 'Blood, Allergies, Scheme, ICE' : 'Restricted',
    );
    notifyListeners();
  }

  void deleteLocalProfile() {
    isProfileDeleted = true;
    documents = [];
    isLoggedIn = false;
    notifyListeners();
  }

  void restoreDemoProfile() {
    _seedDemoData();
    isLoggedIn = true;
    notifyListeners();
  }

  Future<void> updateHealthProfile(PatientProfile updated) async {
    profile = updated;
    final synced = await api.upsertProfile(profile);
    if (synced) isOnline = true;
    _appendReceipt(
      requester: 'Self Update • Just now',
      purpose: 'Health Profile Updated',
      sharedScope: 'Blood, Allergies, Conditions, ICE',
    );
    notifyListeners();
  }

  Future<void> attachDocument({
    required String docType,
    required String filename,
    required String mimeType,
    required Uint8List bytes,
    String note = '',
  }) async {
    final uploaded = await api.uploadDocumentBytes(
      abhaId: profile.abhaId,
      bytes: bytes,
      filename: filename,
      docType: docType,
      note: note,
    );

    final doc = uploaded ??
        HealthDocument(
          docId: 'local-${DateTime.now().millisecondsSinceEpoch}',
          docType: docType,
          displayName: filename,
          mimeType: mimeType,
          sizeBytes: bytes.length,
          note: note,
          synced: false,
          uploadedAt: 'Just now',
        );

    documents.insert(0, doc);

    if (docType == 'INSURANCE_CARD') {
      secondaryScheme = secondaryScheme.copyWith(
        verified: true,
        policySubtitle: 'Card uploaded: $filename',
        linkedDocName: filename,
      );
    }

    _appendReceipt(
      requester: 'Document Vault • Just now',
      purpose: 'Document Attached ($docType)',
      sharedScope: filename,
    );
    notifyListeners();
  }

  // --- Scheme Wallet & Consent ---

  Future<void> updatePrimaryScheme({
    required String code,
    required String title,
    required String policySubtitle,
  }) async {
    primaryScheme = primaryScheme.copyWith(
      code: code,
      title: title,
      policySubtitle: policySubtitle,
      verified: code != 'SELF_PAY',
    );
    profile = profile.copyWith(scheme: code, policyNo: policySubtitle);
    await api.upsertProfile(profile);
    _appendReceipt(
      requester: 'Scheme Wallet • Just now',
      purpose: 'Insurance Scheme Updated',
      sharedScope: '$code ($policySubtitle)',
    );
    notifyListeners();
  }

  void withdrawConsentAccess() {
    profile = profile.copyWith(shareInEmergency: false);
    _appendReceipt(
      requester: 'DPDP Withdrawal • Just now',
      purpose: 'Emergency Data Access Withdrawn',
      sharedScope: 'Future dispatches paused by patient',
    );
    notifyListeners();
  }

  // --- Blood Donor & NBTC Eligibility ---

  int get donorAge {
    final now = DateTime.now();
    int age = now.year - donorDob.year;
    if (now.month < donorDob.month ||
        (now.month == donorDob.month && now.day < donorDob.day)) {
      age--;
    }
    return age;
  }

  DonorEligibility evaluateEligibility() {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final reasons = <String>[];
    final age = donorAge;

    if (age < 18 || age > 65) {
      reasons.add('Eligible donor age is 18 to 65 years.');
    } else if (donorNeverDonated && age > 60) {
      reasons.add('First-time donors must be 60 years or younger (NBTC rule).');
    }

    if (!noEmergencyShift24h) {
      reasons.add('24-hour rest required after emergency-response shift.');
    }

    final cooldownDays = donorSex == 'FEMALE' ? 120 : 90;
    DateTime nextDate = today;

    if (!donorNeverDonated && donorLastDonation != null) {
      final last = DateTime(
        donorLastDonation!.year,
        donorLastDonation!.month,
        donorLastDonation!.day,
      );
      final daysSince = today.difference(last).inDays;
      if (daysSince < cooldownDays) {
        nextDate = last.add(Duration(days: cooldownDays));
        reasons.add('Cooldown active ($cooldownDays days required).');
      }
    }

    return DonorEligibility(
      eligible: reasons.isEmpty,
      requiredCooldownDays: cooldownDays,
      nextEligibleDate: nextDate,
      reasons: reasons,
    );
  }

  Future<bool> submitDonorOptIn() async {
    final result = evaluateEligibility();
    if (!result.eligible || !donorDpdpConsent) return false;

    final ok = await api.submitDonorOptIn(
      bloodGroup: donorBloodGroup,
      age: donorAge,
      sex: donorSex,
      lastDonationDate: donorNeverDonated ? null : donorLastDonation,
      workedEmergency24h: !noEmergencyShift24h,
      coarseZone: donorZone,
      preferredLang: langCode,
      consentAccepted: donorDpdpConsent,
    );
    if (ok) isOnline = true;
    donorOptedIn = true;
    _appendReceipt(
      requester: 'Blood Donor Registry • Just now',
      purpose: 'Voluntary Donor Opt-In',
      sharedScope: 'Blood: $donorBloodGroup, Coarse Zone: $donorZone',
    );
    notifyListeners();
    return true;
  }

  void respondToUrgentRequest({required bool accepted}) {
    urgentRequest = urgentRequest.copyWith(
      respondedYes: accepted,
      dismissed: !accepted,
    );
    if (accepted) {
      _appendReceipt(
        requester: 'Blood Bank (${urgentRequest.centreName})',
        purpose: 'Replenishment Response (${urgentRequest.transferRef})',
        sharedScope: 'Donor Availability Confirmed',
      );
    }
    notifyListeners();
  }

  // --- Settings & Helpers ---

  Future<void> updateSettings({
    required bool offlineMock,
    required String newBaseUrl,
  }) async {
    offlineMockMode = offlineMock;
    api.offlineMockMode = offlineMock;
    final cleanUrl = newBaseUrl.trim();
    if (cleanUrl.isNotEmpty) {
      api.baseUrl = cleanUrl;
      final wsBase = cleanUrl
          .replaceFirst('https://', 'wss://')
          .replaceFirst('http://', 'ws://');
      api.wsUrl = '$wsBase/ws/alerts';
    }
    if (offlineMock) {
      isOnline = false;
      api.disconnectWebSocket();
    } else {
      isOnline = await api.checkHealth();
      if (isOnline) {
        api.connectWebSocket();
      }
    }
    notifyListeners();
  }

  void resetDemoData() {
    _seedDemoData();
    notifyListeners();
  }

  void _appendReceipt({
    required String requester,
    required String purpose,
    required String sharedScope,
  }) {
    final nextNum = 92 + consentReceipts.length;
    consentReceipts.insert(
      0,
      ConsentReceipt(
        consentId: 'CR-2026-0$nextNum',
        requester: requester,
        timestampLabel: 'Just now',
        purpose: purpose,
        sharedScope: sharedScope,
      ),
    );
  }

  @override
  void notifyListeners() {
    if (!_disposed) {
      super.notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _wsSub?.cancel();
    api.dispose();
    super.dispose();
  }
}
