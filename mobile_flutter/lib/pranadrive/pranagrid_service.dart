import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

enum PranaGridDeliveryStatus {
  idle,
  sending,
  sent,
  queued,
  roadBlockedSending,
  roadBlockedSent,
  roadBlockedQueued,
}

class PranaGridDeliveryState {
  const PranaGridDeliveryState({
    this.status = PranaGridDeliveryStatus.idle,
    this.pendingCount = 0,
  });

  final PranaGridDeliveryStatus status;
  final int pendingCount;
}

class PranaGridHospitalResources {
  const PranaGridHospitalResources({
    required this.hospitalId,
    this.hospitalName,
    this.availableBeds,
    this.icuBedsAvailable,
    this.oxygenAvailable,
    this.bloodStock = const {},
    this.acceptedSchemes = const [],
    this.specialties = const [],
    this.capabilities = const [],
    this.specialistsOnDuty = const [],
    this.updatedAt,
  });

  final String hospitalId;
  final String? hospitalName;
  final int? availableBeds;
  final int? icuBedsAvailable;
  final bool? oxygenAvailable;
  final Map<String, int> bloodStock;
  final List<String> acceptedSchemes;
  final List<String> specialties;
  final List<String> capabilities;
  final List<String> specialistsOnDuty;
  final DateTime? updatedAt;

  Map<String, Object?> toJson() => {
    'hospital_id': hospitalId,
    'hospital_name': hospitalName,
    'available_beds': availableBeds,
    'icu_beds_available': icuBedsAvailable,
    'oxygen_available': oxygenAvailable,
    'blood_stock': bloodStock,
    'accepted_schemes': acceptedSchemes,
    'specialties': specialties,
    'capabilities': capabilities,
    'specialists_on_duty': specialistsOnDuty,
    'updated_at': updatedAt?.toIso8601String(),
  };

  factory PranaGridHospitalResources.fromJson(Map<String, dynamic> json) {
    final id = _firstText(json, const [
      'hospital_id',
      'hospitalId',
      'id',
      'code',
      'slug',
    ]);
    if (id == null) throw const FormatException('Hospital ID is missing');
    final bloodValue = _first(json, const [
      'blood_stock',
      'bloodStock',
      'blood_inventory',
      'bloodInventory',
      'blood_availability',
    ]);
    final timestamp = _firstText(json, const [
      'updated_at',
      'last_updated',
      'timestamp',
    ]);
    return PranaGridHospitalResources(
      hospitalId: id,
      hospitalName: _firstText(json, const ['hospital_name', 'name', 'title']),
      availableBeds: _firstInt(json, const [
        'available_beds',
        'beds_available',
        'bedsAvailable',
        'bed_count',
        'availableBeds',
      ]),
      icuBedsAvailable: _firstInt(json, const [
        'icu_beds_available',
        'icuBedsAvailable',
        'available_icu_beds',
        'icu_available',
      ]),
      oxygenAvailable: _firstBool(json, const [
        'oxygen_available',
        'oxygenAvailable',
        'has_oxygen',
        'oxygen_status',
      ]),
      bloodStock: _parseBloodStock(bloodValue),
      acceptedSchemes: _firstList(json, const [
        'accepted_schemes',
        'acceptedSchemes',
        'insurance_schemes',
        'schemes',
      ]),
      specialties: _firstList(json, const ['specialties', 'specialty']),
      capabilities: _firstList(json, const ['capabilities', 'resources']),
      specialistsOnDuty: _firstList(json, const [
        'specialists_on_duty',
        'specialistsOnDuty',
        'specialists',
      ]),
      updatedAt: timestamp == null ? null : DateTime.tryParse(timestamp),
    );
  }
}

class PranaGridResourceSnapshot {
  const PranaGridResourceSnapshot({
    required this.hospitals,
    required this.fetchedAt,
    required this.isLive,
  });

  final Map<String, PranaGridHospitalResources> hospitals;
  final DateTime fetchedAt;
  final bool isLive;
}

/// Reads PranaGrid hospital readiness and queues pre-arrival alerts offline.
class PranaGridService {
  PranaGridService({
    http.Client? client,
    String? backendUrl,
    String? resourcesPath,
    String? alertPath,
    String? roadBlockedPath,
  }) : _client = client ?? http.Client(),
       _ownsClient = client == null,
       backendUrl = (backendUrl ?? _defaultBackendUrl).replaceAll(
         RegExp(r'/+$'),
         '',
       ),
       resourcesPath = resourcesPath ?? _defaultResourcesPath,
       alertPath = alertPath ?? _defaultAlertPath,
       roadBlockedPath = roadBlockedPath ?? _defaultRoadBlockedPath;

  static const String _defaultBackendUrl = String.fromEnvironment(
    'PRANAGRID_API_URL',
    defaultValue: 'http://10.103.55.65:8000',
  );
  static const String _defaultResourcesPath = String.fromEnvironment(
    'PRANAGRID_HOSPITALS_PATH',
    defaultValue: '/api/hospitals',
  );
  static const String _defaultAlertPath = String.fromEnvironment(
    'PRANAGRID_ALERT_PATH',
    defaultValue: '/api/hospital/alert',
  );
  static const String _defaultRoadBlockedPath = String.fromEnvironment(
    'PRANAGRID_ROAD_BLOCKED_PATH',
    defaultValue: '/api/road-blocked',
  );
  static const _resourceCacheKey = 'pranadrive.pranagrid.resources.v1';
  static const _queueKey = 'pranadrive.pranagrid.alert-queue.v1';

  final http.Client _client;
  final bool _ownsClient;
  final String backendUrl;
  final String resourcesPath;
  final String alertPath;
  final String roadBlockedPath;
  final ValueNotifier<PranaGridDeliveryState> delivery = ValueNotifier(
    const PranaGridDeliveryState(),
  );
  Timer? _retryTimer;
  Future<void>? _queueLoad;
  List<Map<String, Object?>> _pending = [];
  bool _flushing = false;
  bool _disposed = false;

  void start() {
    _queueLoad ??= _restoreQueue();
    _retryTimer ??= Timer.periodic(
      const Duration(seconds: 10),
      (_) => unawaited(retryPending()),
    );
    unawaited(_queueLoad!.then((_) => retryPending()));
  }

  Future<PranaGridResourceSnapshot?> loadCachedResources() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      final encoded = preferences.getString(_resourceCacheKey);
      if (encoded == null) return null;
      final json = jsonDecode(encoded);
      if (json is! Map<String, dynamic>) return null;
      final rawHospitals = json['hospitals'];
      if (rawHospitals is! List) return null;
      final hospitals = _parseResourceRows(rawHospitals);
      final fetchedAt =
          DateTime.tryParse('${json['fetched_at'] ?? ''}') ??
          DateTime.fromMillisecondsSinceEpoch(0);
      return PranaGridResourceSnapshot(
        hospitals: hospitals,
        fetchedAt: fetchedAt,
        isLive: false,
      );
    } on Object {
      return null;
    }
  }

  Future<PranaGridResourceSnapshot?> refreshHospitalResources() async {
    final paths = <String>{
      resourcesPath,
      '/api/hospital/resources',
      '/api/hospitals/resources',
    };
    for (final path in paths) {
      try {
        final response = await _client
            .get(_uri(path), headers: const {'Accept': 'application/json'})
            .timeout(const Duration(seconds: 4));
        if (response.statusCode < 200 || response.statusCode >= 300) continue;
        final hospitals = _parseResourceResponse(jsonDecode(response.body));
        if (hospitals.isEmpty) continue;
        final now = DateTime.now();
        await _saveResourceSnapshot(hospitals, now);
        unawaited(retryPending());
        return PranaGridResourceSnapshot(
          hospitals: hospitals,
          fetchedAt: now,
          isLive: true,
        );
      } on Object {
        // Try the next supported resource endpoint, then use the local snapshot.
      }
    }
    return loadCachedResources();
  }

  Future<PranaGridDeliveryState> sendHospitalAlert(
    Map<String, Object?> payload,
  ) => _enqueueReport(payload, alertPath, roadBlocked: false);

  Future<PranaGridDeliveryState> sendRoadBlockedReport(
    Map<String, Object?> payload,
  ) => _enqueueReport(payload, roadBlockedPath, roadBlocked: true);

  Future<PranaGridDeliveryState> _enqueueReport(
    Map<String, Object?> payload,
    String path, {
    required bool roadBlocked,
  }) async {
    await (_queueLoad ??= _restoreQueue());
    if (_disposed) return delivery.value;
    final entry = <String, Object?>{
      'id': DateTime.now().microsecondsSinceEpoch.toString(),
      'payload': payload,
      'path': path,
      'kind': roadBlocked ? 'road_blocked' : 'hospital_alert',
      'queued_at': DateTime.now().toIso8601String(),
    };
    _pending = [..._pending, entry];
    await _saveQueue();
    delivery.value = PranaGridDeliveryState(
      status: roadBlocked
          ? PranaGridDeliveryStatus.roadBlockedSending
          : PranaGridDeliveryStatus.sending,
      pendingCount: _pending.length,
    );
    await retryPending(preferredId: entry['id'] as String);
    return delivery.value;
  }

  Future<void> retryPending({String? preferredId}) async {
    if (_disposed || _flushing) return;
    await (_queueLoad ??= _restoreQueue());
    if (_pending.isEmpty) return;
    _flushing = true;
    var sentAny = false;
    var roadBlockedSentAny = false;
    try {
      final pending = [..._pending];
      if (preferredId != null) {
        pending.sort((first, second) {
          if (first['id'] == preferredId) return -1;
          if (second['id'] == preferredId) return 1;
          return 0;
        });
      }
      for (final entry in pending) {
        if (_disposed) return;
        final payload = entry['payload'];
        if (payload is! Map) continue;
        try {
          final response = await _client
              .post(
                _uri('${entry['path'] ?? alertPath}'),
                headers: const {'Content-Type': 'application/json'},
                body: jsonEncode(payload),
              )
              .timeout(const Duration(seconds: 4));
          if (response.statusCode < 200 || response.statusCode >= 300) {
            continue;
          }
          _pending.removeWhere((item) => item['id'] == entry['id']);
          sentAny = true;
          roadBlockedSentAny =
              roadBlockedSentAny || entry['kind'] == 'road_blocked';
          await _saveQueue();
        } on Object {
          // Keep the queued payload for the next connectivity retry.
          break;
        }
      }
      final pendingRoadBlocked =
          _pending.isNotEmpty && _pending.last['kind'] == 'road_blocked';
      delivery.value = PranaGridDeliveryState(
        status: _pending.isNotEmpty
            ? pendingRoadBlocked
                  ? PranaGridDeliveryStatus.roadBlockedQueued
                  : PranaGridDeliveryStatus.queued
            : sentAny
            ? roadBlockedSentAny
                  ? PranaGridDeliveryStatus.roadBlockedSent
                  : PranaGridDeliveryStatus.sent
            : delivery.value.status,
        pendingCount: _pending.length,
      );
    } finally {
      _flushing = false;
    }
  }

  Future<void> _restoreQueue() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      final encoded = preferences.getString(_queueKey);
      if (encoded == null) return;
      final decoded = jsonDecode(encoded);
      if (decoded is! List) return;
      _pending = decoded
          .whereType<Map>()
          .map((entry) => Map<String, Object?>.from(entry))
          .toList();
      if (_pending.isNotEmpty) {
        delivery.value = PranaGridDeliveryState(
          status: _pending.last['kind'] == 'road_blocked'
              ? PranaGridDeliveryStatus.roadBlockedQueued
              : PranaGridDeliveryStatus.queued,
          pendingCount: _pending.length,
        );
      }
    } on Object {
      _pending = [];
    }
  }

  Future<void> _saveQueue() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      if (_pending.isEmpty) {
        await preferences.remove(_queueKey);
      } else {
        await preferences.setString(_queueKey, jsonEncode(_pending));
      }
    } on Object {
      // Keep UI behavior intact if local persistence is temporarily unavailable.
    }
  }

  Future<void> _saveResourceSnapshot(
    Map<String, PranaGridHospitalResources> hospitals,
    DateTime fetchedAt,
  ) async {
    try {
      final preferences = await SharedPreferences.getInstance();
      await preferences.setString(
        _resourceCacheKey,
        jsonEncode({
          'fetched_at': fetchedAt.toIso8601String(),
          'hospitals': hospitals.values.map((item) => item.toJson()).toList(),
        }),
      );
    } on Object {
      // Live data can still be used if disk persistence fails.
    }
  }

  Uri _uri(String path) =>
      Uri.parse('$backendUrl/${path.replaceFirst(RegExp(r'^/+'), '')}');

  void dispose() {
    _disposed = true;
    _retryTimer?.cancel();
    if (_ownsClient) _client.close();
    delivery.dispose();
  }
}

Map<String, PranaGridHospitalResources> _parseResourceResponse(Object? root) {
  Object? rows = root;
  if (root is Map) {
    rows = root['hospitals'] ?? root['data'] ?? root['resources'] ?? root;
  }
  final result = <String, PranaGridHospitalResources>{};
  if (rows is List) {
    for (final row in rows) {
      if (row is! Map) continue;
      try {
        final resource = PranaGridHospitalResources.fromJson(
          Map<String, dynamic>.from(row),
        );
        result[_normalizeHospitalKey(resource.hospitalId)] = resource;
      } on FormatException {
        continue;
      }
    }
  } else if (rows is Map) {
    final map = Map<String, dynamic>.from(rows);
    if (_firstText(map, const ['hospital_id', 'hospitalId', 'id', 'code']) !=
        null) {
      try {
        final resource = PranaGridHospitalResources.fromJson(map);
        result[_normalizeHospitalKey(resource.hospitalId)] = resource;
      } on FormatException {
        return result;
      }
    } else {
      for (final entry in map.entries) {
        if (entry.value is! Map) continue;
        final record = Map<String, dynamic>.from(entry.value as Map);
        record.putIfAbsent('hospital_id', () => entry.key);
        try {
          final resource = PranaGridHospitalResources.fromJson(record);
          result[_normalizeHospitalKey(resource.hospitalId)] = resource;
        } on FormatException {
          continue;
        }
      }
    }
  }
  return result;
}

Map<String, PranaGridHospitalResources> _parseResourceRows(List rows) =>
    _parseResourceResponse(rows);

Object? _first(Map<String, dynamic> map, List<String> keys) {
  for (final key in keys) {
    if (map.containsKey(key) && map[key] != null) return map[key];
  }
  return null;
}

String? _firstText(Map<String, dynamic> map, List<String> keys) {
  final value = _first(map, keys);
  if (value == null) return null;
  final text = '$value'.trim();
  return text.isEmpty ? null : text;
}

int? _firstInt(Map<String, dynamic> map, List<String> keys) {
  final value = _first(map, keys);
  if (value is num) return value.round();
  if (value is String) return num.tryParse(value.trim())?.round();
  if (value is Map) {
    return _firstInt(Map<String, dynamic>.from(value), const [
      'available',
      'count',
      'beds',
      'value',
    ]);
  }
  return null;
}

bool? _firstBool(Map<String, dynamic> map, List<String> keys) {
  final value = _first(map, keys);
  if (value == null) return null;
  if (value is bool) return value;
  if (value is num) return value > 0;
  final text = '$value'.trim().toLowerCase();
  if (const {'true', 'yes', 'available', 'ready', 'open', '1'}.contains(text)) {
    return true;
  }
  if (const {
    'false',
    'no',
    'unavailable',
    'not available',
    'not_ready',
    'closed',
    '0',
  }.contains(text)) {
    return false;
  }
  return null;
}

List<String> _firstList(Map<String, dynamic> map, List<String> keys) {
  final value = _first(map, keys);
  if (value is List) {
    return value
        .map((item) => '$item'.trim())
        .where((item) => item.isNotEmpty)
        .toList();
  }
  if (value is String && value.trim().isNotEmpty) {
    return value
        .split(',')
        .map((item) => item.trim())
        .where((item) => item.isNotEmpty)
        .toList();
  }
  return const [];
}

Map<String, int> _parseBloodStock(Object? value) {
  final result = <String, int>{};
  if (value is Map) {
    for (final entry in value.entries) {
      final group = _normalizeBloodGroup('${entry.key}');
      final quantity = entry.value is Map
          ? _firstInt(Map<String, dynamic>.from(entry.value as Map), const [
              'available_units',
              'units',
              'quantity',
              'count',
              'available',
            ])
          : entry.value is num
          ? (entry.value as num).round()
          : num.tryParse('${entry.value}')?.round();
      if (group.isNotEmpty && quantity != null) result[group] = quantity;
    }
  } else if (value is List) {
    for (final item in value) {
      if (item is! Map) continue;
      final row = Map<String, dynamic>.from(item);
      final group = _firstText(row, const ['blood_group', 'group', 'type']);
      final quantity = _firstInt(row, const [
        'available_units',
        'units',
        'quantity',
        'count',
      ]);
      if (group != null && quantity != null) {
        result[_normalizeBloodGroup(group)] = quantity;
      }
    }
  }
  return result;
}

String _normalizeBloodGroup(String value) =>
    value.toUpperCase().replaceAll(RegExp(r'\s+'), '');

String _normalizeHospitalKey(String value) =>
    value.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
