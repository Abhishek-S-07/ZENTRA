import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import 'package:web_socket_channel/web_socket_channel.dart';
import '../models/pranacare_models.dart';
import '../pranacare_config.dart';

/// FastAPI HTTP & WebSocket client with automatic offline mock fallback.
///
/// Every network call has a short timeout (<= 3s) and is wrapped in try/catch
/// so the app remains 100% functional during offline or hotspot-drop demos.
class PranaCareApi {
  String baseUrl;
  String wsUrl;
  bool offlineMockMode;

  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _wsSub;
  final StreamController<Map<String, dynamic>> _eventController =
      StreamController<Map<String, dynamic>>.broadcast();

  Stream<Map<String, dynamic>> get liveEvents => _eventController.stream;

  PranaCareApi({
    this.baseUrl = PranaCareConfig.defaultBaseUrl,
    this.wsUrl = PranaCareConfig.defaultWsUrl,
    this.offlineMockMode = false,
  });

  /// Pings `/health` to check whether Members 3 & 4's laptop server is reachable.
  Future<bool> checkHealth() async {
    if (offlineMockMode) return false;
    try {
      final res = await http
          .get(Uri.parse('$baseUrl/health'))
          .timeout(PranaCareConfig.apiTimeout);
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  /// Connects to the WebSocket alert stream without throwing on failure.
  void connectWebSocket() {
    disconnectWebSocket();
    if (offlineMockMode) return;
    try {
      _channel = WebSocketChannel.connect(Uri.parse(wsUrl));
      _wsSub = _channel!.stream.listen(
        (dynamic raw) {
          try {
            final decoded = jsonDecode(raw.toString());
            if (decoded is Map<String, dynamic>) {
              _eventController.add(decoded);
            }
          } catch (_) {}
        },
        onError: (_) {},
        onDone: () {},
      );
    } catch (_) {
      // Silently stay in offline mode if WS cannot connect
    }
  }

  void disconnectWebSocket() {
    _wsSub?.cancel();
    _wsSub = null;
    try {
      _channel?.sink.close();
    } catch (_) {}
    _channel = null;
  }

  /// Calls `POST /api/abha/lookup` or returns null if offline/unreachable.
  Future<PatientProfile?> lookupAbha(
    String abhaId, {
    bool unconsciousUnknown = false,
  }) async {
    if (offlineMockMode) return null;
    try {
      final res = await http
          .post(
            Uri.parse('$baseUrl/api/abha/lookup'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'abha_id': unconsciousUnknown ? 'UNKNOWN' : abhaId,
              'requester_role': 'SELF_SYNC',
              'unconscious_unknown': unconsciousUnknown,
            }),
          )
          .timeout(PranaCareConfig.apiTimeout);
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        return PatientProfile.fromJson(data);
      }
    } catch (_) {}
    return null;
  }

  /// Calls `GET /api/patient/{patientId}/profile` to fetch latest card data.
  /// Returns `null` when offline or unreachable so embedded fallback is used.
  Future<PatientCardData?> fetchPatientCardById(String patientId) async {
    if (offlineMockMode || patientId == 'UNKNOWN') return null;
    try {
      final res = await http
          .get(Uri.parse('$baseUrl/api/patient/$patientId/profile'))
          .timeout(PranaCareConfig.apiTimeout);
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        final rawEligible = data['eligible_schemes'];
        final eligible = rawEligible is List
            ? rawEligible.map((e) => e.toString()).toList()
            : <String>[
                if (data['scheme'] != null) data['scheme'].toString(),
              ];
        final rawApplied = data['applied_schemes'];
        final applied = rawApplied is List
            ? rawApplied
                .whereType<Map>()
                .map((e) => AppliedScheme.fromJson(Map<String, dynamic>.from(e)))
                .toList()
            : <AppliedScheme>[];
        return PatientCardData(
          patientId: patientId,
          fullName: (data['full_name'] ?? 'Patient').toString(),
          age: (data['age'] is num) ? (data['age'] as num).toInt() : 0,
          bloodGroup: (data['blood_group'] ?? 'UNKNOWN').toString(),
          eligibleSchemes: eligible,
          appliedSchemes: applied,
          isFromFallback: false,
        );
      }
    } catch (_) {}
    return null;
  }

  /// Calls `POST /api/patient/profile` to upsert baseline health details.
  Future<bool> upsertProfile(PatientProfile profile) async {
    if (offlineMockMode) return false;
    try {
      final res = await http
          .post(
            Uri.parse('$baseUrl/api/patient/profile'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(profile.toJson()),
          )
          .timeout(PranaCareConfig.apiTimeout);
      return res.statusCode == 200 || res.statusCode == 201;
    } catch (_) {
      return false;
    }
  }

  /// Calls `POST /api/patient/{abhaId}/documents` using raw bytes (web & mobile safe).
  Future<HealthDocument?> uploadDocumentBytes({
    required String abhaId,
    required Uint8List bytes,
    required String filename,
    required String docType,
    String note = '',
  }) async {
    if (offlineMockMode) return null;
    try {
      final uri = Uri.parse('$baseUrl/api/patient/$abhaId/documents');
      final request = http.MultipartRequest('POST', uri)
        ..fields['doc_type'] = docType
        ..fields['note'] = note
        ..files.add(
          http.MultipartFile.fromBytes('file', bytes, filename: filename),
        );
      final streamed = await request.send().timeout(PranaCareConfig.uploadTimeout);
      if (streamed.statusCode == 200 || streamed.statusCode == 201) {
        final body = await streamed.stream.bytesToString();
        final data = jsonDecode(body) as Map<String, dynamic>;
        return HealthDocument.fromJson(data);
      }
    } catch (_) {}
    return null;
  }

  /// Calls `POST /api/donor/opt-in`. Returns true if accepted by live backend.
  Future<bool> submitDonorOptIn({
    required String bloodGroup,
    required int age,
    required String sex,
    required DateTime? lastDonationDate,
    required bool workedEmergency24h,
    required String coarseZone,
    required String preferredLang,
    required bool consentAccepted,
  }) async {
    if (offlineMockMode) return false;
    try {
      final res = await http
          .post(
            Uri.parse('$baseUrl/api/donor/opt-in'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'blood_group': bloodGroup,
              'age': age,
              'sex': sex,
              'last_donation_date':
                  lastDonationDate?.toIso8601String().split('T').first,
              'worked_emergency_24h': workedEmergency24h,
              'coarse_zone': coarseZone,
              'preferred_lang': preferredLang,
              'consent_accepted': consentAccepted,
            }),
          )
          .timeout(PranaCareConfig.apiTimeout);
      return res.statusCode == 200 || res.statusCode == 201;
    } catch (_) {
      return false;
    }
  }

  void dispose() {
    disconnectWebSocket();
    _eventController.close();
  }
}
