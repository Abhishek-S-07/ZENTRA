import 'dart:convert';

import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'route_engine.dart';

class RuralRouteSnapshot {
  const RuralRouteSnapshot({
    required this.hospitals,
    required this.routes,
    required this.origin,
  });

  final List<HospitalTarget> hospitals;
  final List<CandidateRoute> routes;
  final LatLng? origin;
}

class RuralRouteCache {
  static const _cacheKey = 'pranadrive.rural-route-cache.v1';

  Future<void> save({
    required List<HospitalTarget> hospitals,
    required List<CandidateRoute> routes,
    required LatLng origin,
  }) async {
    final preferences = await SharedPreferences.getInstance();
    final saved = await preferences.setString(
      _cacheKey,
      jsonEncode({
        'origin': [origin.latitude, origin.longitude],
        'hospitals': hospitals.map(_encodeHospital).toList(),
        'routes': routes.map(_encodeRoute).toList(),
      }),
    );
    if (!saved) throw StateError('Could not save the rural route cache');
  }

  Future<RuralRouteSnapshot?> load() async {
    final preferences = await SharedPreferences.getInstance();
    final raw = preferences.getString(_cacheKey);
    if (raw == null) return null;

    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic> ||
        decoded['hospitals'] is! List ||
        decoded['routes'] is! List) {
      throw const FormatException('Invalid rural route cache');
    }

    final hospitals = (decoded['hospitals'] as List)
        .map(_decodeHospital)
        .toList(growable: false);
    final rawOrigin = decoded['origin'];
    final origin = rawOrigin == null
        ? null
        : _decodePoint(rawOrigin, 'cache origin');
    final hospitalsById = {
      for (final hospital in hospitals) hospital.id: hospital,
    };
    final routes = (decoded['routes'] as List)
        .map((item) => _decodeRoute(item, hospitalsById))
        .toList(growable: false);
    return RuralRouteSnapshot(
      hospitals: hospitals,
      routes: routes,
      origin: origin,
    );
  }

  Map<String, Object?> _encodeHospital(HospitalTarget hospital) => {
    'id': hospital.id,
    'name': hospital.name,
    'shortName': hospital.shortName,
    'latitude': hospital.location.latitude,
    'longitude': hospital.location.longitude,
    'bedStatus': hospital.bedStatus.name,
    'oxygenStatus': hospital.oxygenStatus.name,
    'bloodStatus': hospital.bloodStatus.name,
    'acceptedSchemes': hospital.acceptedSchemes,
    'specialties': hospital.specialties,
    'capabilities': hospital.capabilities,
    'bedsAvailable': hospital.bedsAvailable,
    'icuBedsAvailable': hospital.icuBedsAvailable,
    'oxygenAvailable': hospital.oxygenAvailable,
    'ventilatorsAvailable': hospital.ventilatorsAvailable,
    'bloodStock': hospital.bloodStock,
    'specialistsOnDuty': hospital.specialistsOnDuty,
    'lastUpdated': hospital.lastUpdated?.toIso8601String(),
  };

  HospitalTarget _decodeHospital(Object? raw) {
    if (raw is! Map<String, dynamic>) {
      throw const FormatException('Invalid hospital in rural route cache');
    }
    return HospitalTarget(
      id: _string(raw, 'id'),
      name: _string(raw, 'name'),
      shortName: _string(raw, 'shortName'),
      location: LatLng(_number(raw, 'latitude'), _number(raw, 'longitude')),
      bedStatus: _readStatus(raw, 'bedStatus'),
      oxygenStatus: _readStatus(raw, 'oxygenStatus'),
      bloodStatus: _readStatus(raw, 'bloodStatus'),
      acceptedSchemes: (raw['acceptedSchemes'] ?? raw['acceptedInsuranceSchemes']) is List
          ? ((raw['acceptedSchemes'] ?? raw['acceptedInsuranceSchemes']) as List)
                .whereType<String>()
                .toList(growable: false)
          : const [],
      specialties: _readStringList(raw['specialties']),
      capabilities: _readStringList(raw['capabilities']),
      bedsAvailable: raw['bedsAvailable'] is num
          ? (raw['bedsAvailable'] as num).toInt()
          : null,
      icuBedsAvailable: raw['icuBedsAvailable'] is num
          ? (raw['icuBedsAvailable'] as num).toInt()
          : null,
      oxygenAvailable: raw['oxygenAvailable'] is bool
          ? raw['oxygenAvailable'] as bool
          : null,
      ventilatorsAvailable: raw['ventilatorsAvailable'] is num
          ? (raw['ventilatorsAvailable'] as num).toInt()
          : null,
      bloodStock: _readBloodStock(raw['bloodStock']),
      specialistsOnDuty: _readStringList(raw['specialistsOnDuty']),
      lastUpdated: raw['lastUpdated'] is String
          ? DateTime.tryParse(raw['lastUpdated'] as String)
          : null,
    );
  }

  Map<String, Object?> _encodeRoute(CandidateRoute route) => {
    'id': route.id,
    'hospitalId': route.hospital.id,
    'points': route.points
        .map((point) => [point.latitude, point.longitude])
        .toList(),
    'durationMinutes': route.durationMinutes,
    'distanceKm': route.distanceKm,
    'summary': route.summary,
    'steps': route.steps,
    'sourceEndpoint': route.sourceEndpoint,
    'staticDurationMinutes': route.staticDurationMinutes,
    'trafficDelayMinutes': route.trafficDelayMinutes,
    'warnings': route.warnings,
    'guidanceSteps': route.guidanceSteps
        .map(
          (step) => {
            'type': step.type,
            'modifier': step.modifier,
            'roadName': step.roadName,
            'distanceMeters': step.distanceMeters,
          },
        )
        .toList(),
  };

  CandidateRoute _decodeRoute(
    Object? raw,
    Map<String, HospitalTarget> hospitalsById,
  ) {
    if (raw is! Map<String, dynamic>) {
      throw const FormatException('Invalid route in rural route cache');
    }
    final hospital = hospitalsById[_string(raw, 'hospitalId')];
    if (hospital == null || raw['points'] is! List || raw['steps'] is! List) {
      throw const FormatException('Incomplete route in rural route cache');
    }
    final points = (raw['points'] as List)
        .map((point) => _decodePoint(point, 'route point'))
        .toList(growable: false);
    final rawGuidance = raw['guidanceSteps'];
    if (rawGuidance is! List) {
      throw const FormatException(
        'Invalid route guidance in rural route cache',
      );
    }
    final guidance = rawGuidance
        .map((step) {
          if (step is! Map<String, dynamic>) {
            throw const FormatException(
              'Invalid route maneuver in rural route cache',
            );
          }
          return RouteManeuver(
            type: _string(step, 'type'),
            modifier: _string(step, 'modifier'),
            roadName: _string(step, 'roadName'),
            distanceMeters: _number(step, 'distanceMeters'),
          );
        })
        .toList(growable: false);
    return CandidateRoute(
      id: _string(raw, 'id'),
      hospital: hospital,
      points: points,
      durationMinutes: _number(raw, 'durationMinutes'),
      distanceKm: _number(raw, 'distanceKm'),
      summary: _string(raw, 'summary'),
      steps: (raw['steps'] as List)
          .map((step) {
            if (step is! String) {
              throw const FormatException(
                'Invalid route step in rural route cache',
              );
            }
            return step;
          })
          .toList(growable: false),
      sourceEndpoint: _string(raw, 'sourceEndpoint'),
      source: 'offline_cache',
      staticDurationMinutes: raw['staticDurationMinutes'] is num
          ? (raw['staticDurationMinutes'] as num).toDouble()
          : null,
      trafficDelayMinutes: raw['trafficDelayMinutes'] is num
          ? (raw['trafficDelayMinutes'] as num).toDouble()
          : null,
      warnings: raw['warnings'] is List
          ? (raw['warnings'] as List).whereType<String>().toList(
              growable: false,
            )
          : const [],
      guidanceSteps: guidance,
    );
  }

  HospitalReadiness _readStatus(Map<String, dynamic> raw, String key) {
    final value = _string(raw, key);
    return HospitalReadiness.values.firstWhere(
      (status) => status.name == value,
      orElse: () => throw FormatException('Invalid $key in rural route cache'),
    );
  }

  List<String> _readStringList(Object? raw) => raw is List
      ? raw.whereType<String>().toList(growable: false)
      : const [];

  Map<String, int> _readBloodStock(Object? raw) => raw is Map
      ? raw.map((key, value) => MapEntry(
          '$key',
          value is num ? value.toInt() : 0,
        ))
      : const {};

  LatLng _decodePoint(Object? raw, String label) {
    if (raw is! List || raw.length != 2 || raw[0] is! num || raw[1] is! num) {
      throw FormatException('Invalid $label in rural route cache');
    }
    return LatLng((raw[0] as num).toDouble(), (raw[1] as num).toDouble());
  }

  String _string(Map<String, dynamic> raw, String key) {
    final value = raw[key];
    if (value is! String) {
      throw FormatException('Invalid $key in rural route cache');
    }
    return value;
  }

  double _number(Map<String, dynamic> raw, String key) {
    final value = raw[key];
    if (value is! num || !value.isFinite) {
      throw FormatException('Invalid $key in rural route cache');
    }
    return value.toDouble();
  }
}
