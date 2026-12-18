import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import 'emergency_condition.dart';

enum HospitalReadiness { unknown, ready, notReady }

class TrafficSegment {
  const TrafficSegment({required this.points, required this.speed});

  final List<LatLng> points;
  final String speed;
}

class HospitalTarget {
  HospitalTarget({
    required this.id,
    required this.name,
    required this.shortName,
    required this.location,
    this.bedStatus = HospitalReadiness.unknown,
    this.oxygenStatus = HospitalReadiness.unknown,
    this.bloodStatus = HospitalReadiness.unknown,
    List<String> acceptedSchemes = const [],
    List<String>? acceptedInsuranceSchemes,
    this.specialties = const [],
    this.capabilities = const [],
    this.bedsAvailable,
    this.icuBedsAvailable,
    this.oxygenAvailable,
    this.ventilatorsAvailable,
    this.bloodStock = const {},
    this.specialistsOnDuty = const [],
    this.lastUpdated,
  }) : acceptedSchemes = acceptedInsuranceSchemes ?? acceptedSchemes;

  final String id;
  final String name;
  final String shortName;
  final LatLng location;
  HospitalReadiness bedStatus;
  HospitalReadiness oxygenStatus;
  HospitalReadiness bloodStatus;
  List<String> acceptedSchemes;
  List<String> get acceptedInsuranceSchemes => acceptedSchemes;
  set acceptedInsuranceSchemes(List<String> value) => acceptedSchemes = value;
  List<String> specialties;
  List<String> capabilities;
  int? bedsAvailable;
  int? icuBedsAvailable;
  bool? oxygenAvailable;
  int? ventilatorsAvailable;
  Map<String, int> bloodStock;
  List<String> specialistsOnDuty;
  DateTime? lastUpdated;

  bool get isQualified =>
      bedStatus == HospitalReadiness.ready &&
      oxygenStatus == HospitalReadiness.ready &&
      bloodStatus == HospitalReadiness.ready;

  bool get isExplicitlyBlocked =>
      bedStatus == HospitalReadiness.notReady ||
      oxygenStatus == HospitalReadiness.notReady ||
      bloodStatus == HospitalReadiness.notReady;

  HospitalTarget copyWith({
    HospitalReadiness? bedStatus,
    HospitalReadiness? oxygenStatus,
    HospitalReadiness? bloodStatus,
    List<String>? acceptedSchemes,
    List<String>? acceptedInsuranceSchemes,
    List<String>? specialties,
    List<String>? capabilities,
    int? bedsAvailable,
    int? icuBedsAvailable,
    bool? oxygenAvailable,
    int? ventilatorsAvailable,
    Map<String, int>? bloodStock,
    List<String>? specialistsOnDuty,
    DateTime? lastUpdated,
  }) => HospitalTarget(
    id: id,
    name: name,
    shortName: shortName,
    location: location,
    bedStatus: bedStatus ?? this.bedStatus,
    oxygenStatus: oxygenStatus ?? this.oxygenStatus,
    bloodStatus: bloodStatus ?? this.bloodStatus,
    acceptedSchemes:
        acceptedSchemes ?? acceptedInsuranceSchemes ?? this.acceptedSchemes,
    specialties: specialties ?? this.specialties,
    capabilities: capabilities ?? this.capabilities,
    bedsAvailable: bedsAvailable ?? this.bedsAvailable,
    icuBedsAvailable: icuBedsAvailable ?? this.icuBedsAvailable,
    oxygenAvailable: oxygenAvailable ?? this.oxygenAvailable,
    ventilatorsAvailable: ventilatorsAvailable ?? this.ventilatorsAvailable,
    bloodStock: bloodStock ?? this.bloodStock,
    specialistsOnDuty: specialistsOnDuty ?? this.specialistsOnDuty,
    lastUpdated: lastUpdated ?? this.lastUpdated,
  );
}

class CandidateRoute {
  CandidateRoute({
    required this.id,
    required this.hospital,
    required this.points,
    required this.durationMinutes,
    required this.distanceKm,
    required this.summary,
    required this.steps,
    required this.sourceEndpoint,
    this.guidanceSteps = const [],
    this.source = 'osrm',
    this.staticDurationMinutes,
    this.trafficDelayMinutes,
    this.warnings = const [],
    this.trafficSegments = const [],
  });

  final String id;
  final HospitalTarget hospital;
  final List<LatLng> points;
  final double durationMinutes;
  final double distanceKm;
  final String summary;
  final List<String> steps;
  final String sourceEndpoint;
  final List<RouteManeuver> guidanceSteps;
  final String source;
  final double? staticDurationMinutes;
  final double? trafficDelayMinutes;
  final List<String> warnings;
  final List<TrafficSegment> trafficSegments;

  String get trafficStatus {
    final delay = trafficDelayMinutes;
    if (delay == null || delay < 1) return 'Normal';
    if (delay >= 10) return 'Heavy traffic';
    return '+${delay.round()} min delay';
  }

  String get routeSignature => points
      .map(
        (point) =>
            '${point.latitude.toStringAsFixed(5)},'
            '${point.longitude.toStringAsFixed(5)}',
      )
      .join(';');

  CandidateRoute withHospital(HospitalTarget target) => CandidateRoute(
    id: id,
    hospital: target,
    points: points,
    durationMinutes: durationMinutes,
    distanceKm: distanceKm,
    summary: summary,
    steps: steps,
    sourceEndpoint: sourceEndpoint,
    guidanceSteps: guidanceSteps,
    source: source,
    staticDurationMinutes: staticDurationMinutes,
    trafficDelayMinutes: trafficDelayMinutes,
    warnings: warnings,
    trafficSegments: trafficSegments,
  );

  CandidateRoute withSource(String value) => CandidateRoute(
    id: id,
    hospital: hospital,
    points: points,
    durationMinutes: durationMinutes,
    distanceKm: distanceKm,
    summary: summary,
    steps: steps,
    sourceEndpoint: sourceEndpoint,
    guidanceSteps: guidanceSteps,
    source: value,
    staticDurationMinutes: staticDurationMinutes,
    trafficDelayMinutes: trafficDelayMinutes,
    warnings: warnings,
    trafficSegments: trafficSegments,
  );
}

class RouteManeuver {
  const RouteManeuver({
    required this.type,
    required this.modifier,
    required this.roadName,
    required this.distanceMeters,
  });

  final String type;
  final String modifier;
  final String roadName;
  final double distanceMeters;
}

class RouteOptimizationResult {
  RouteOptimizationResult({
    required this.allRoutes,
    required this.bestQualifiedRoute,
    required this.fallbackRoute,
    this.statusMessage,
    this.rejectedHospitals = const {},
  });

  final List<CandidateRoute> allRoutes;
  final CandidateRoute? bestQualifiedRoute;
  final CandidateRoute? fallbackRoute;
  final String? statusMessage;
  final Map<String, String> rejectedHospitals;

  CandidateRoute? get activeRoute => bestQualifiedRoute ?? fallbackRoute;
}

class RouteFetchException implements Exception {
  const RouteFetchException(this.message);

  final String message;

  @override
  String toString() => message;
}

class RouteEngine {
  RouteEngine({
    http.Client? client,
    List<String>? endpoints,
    String? googleRoutesApiKey,
  }) : _client = client ?? http.Client(),
       _ownsClient = client == null,
       _osrmEndpoints = endpoints ?? _defaultOsrmEndpoints,
       _googleRoutesApiKey =
           googleRoutesApiKey ?? _configuredGoogleRoutesApiKey;

  static const LatLng defaultOrigin = LatLng(13.0109, 80.2354);
  static const _configuredGoogleRoutesApiKey = String.fromEnvironment(
    'GOOGLE_ROUTES_API_KEY',
  );
  static const _googleRoutesUri =
      'https://routes.googleapis.com/directions/v2:computeRoutes';
  static const _googleRoutesFieldMask =
      'routes.duration,routes.staticDuration,routes.distanceMeters,'
      'routes.polyline.encodedPolyline,routes.description,routes.warnings,'
      'routes.travelAdvisory.speedReadingIntervals';

  static const List<String> _defaultOsrmEndpoints = [
    'https://router.project-osrm.org',
    'https://routing.openstreetmap.de/routed-car',
  ];

  final http.Client _client;
  final bool _ownsClient;
  final List<String> _osrmEndpoints;
  final String _googleRoutesApiKey;
  final Set<String> _blockedRouteIds = {};
  final Set<String> _blockedSignatures = {};

  static List<HospitalTarget> defaultChennaiHospitals() => [
    HospitalTarget(
      id: 'mgm_adyar',
      name: 'MGM Healthcare, Malar - Adyar',
      shortName: 'MGM Healthcare, Malar',
      location: const LatLng(13.0101544, 80.2586160),
    ),
    HospitalTarget(
      id: 'balaji_guindy',
      name: 'Balaji Hospitals, Guindy',
      shortName: 'Balaji Hospitals',
      location: const LatLng(13.0074117, 80.2060791),
    ),
    HospitalTarget(
      id: 'saidapet_gh',
      name: 'Government Hospital, Saidapet',
      shortName: 'Government Hospital, Saidapet',
      location: const LatLng(13.0204188, 80.2239099),
    ),
    HospitalTarget(
      id: 'kalaignar_guindy',
      name: 'Kalaignar Centenary Super Speciality Hospital, Guindy',
      shortName: 'Kalaignar Hospital, Guindy',
      location: const LatLng(13.0151079, 80.2155023),
    ),
    HospitalTarget(
      id: 'vhs_tharamani',
      name: 'VHS Multispeciality Hospital, Tharamani',
      shortName: 'VHS Hospital, Tharamani',
      location: const LatLng(13.0025369, 80.2473355),
    ),
  ];

  void clearBlockedRoutes() {
    _blockedRouteIds.clear();
    _blockedSignatures.clear();
  }

  void blockRoute(CandidateRoute route) {
    _blockedRouteIds.add(route.id);
    _blockedSignatures.add(route.routeSignature);
  }

  CandidateRoute? fastestAvailableRoute(Iterable<CandidateRoute> routes) {
    final available = routes.where((route) => !_isRouteBlocked(route)).toList()
      ..sort((first, second) {
        final byEta = first.durationMinutes.compareTo(second.durationMinutes);
        return byEta != 0
            ? byEta
            : first.distanceKm.compareTo(second.distanceKm);
      });
    return available.firstOrNull;
  }

  void applyDemoReadyStatuses(List<HospitalTarget> hospitals) {
    for (var index = 0; index < hospitals.length; index++) {
      final hospital = hospitals[index];
      hospital.bedStatus = HospitalReadiness.ready;
      hospital.oxygenStatus = index != 3
          ? HospitalReadiness.ready
          : HospitalReadiness.notReady;
      hospital.bloodStatus = switch (index) {
        0 || 2 || 4 => HospitalReadiness.ready,
        _ => HospitalReadiness.notReady,
      };
      hospital.lastUpdated = DateTime.now();
    }
  }

  Future<List<CandidateRoute>> fetchAllHospitalRoutes({
    required LatLng origin,
    required List<HospitalTarget> hospitals,
  }) async {
    final collected = <CandidateRoute>[];
    for (var index = 0; index < hospitals.length; index++) {
      collected.addAll(
        await _fetchRoutesForHospital(
          origin: origin,
          hospital: hospitals[index],
        ),
      );
      if (index < hospitals.length - 1) {
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }
    }

    return collected.where((route) => !_isRouteBlocked(route)).toList()
      ..sort((first, second) {
        final byTime = first.durationMinutes.compareTo(second.durationMinutes);
        if (byTime != 0) return byTime;
        return first.distanceKm.compareTo(second.distanceKm);
      });
  }

  RouteOptimizationResult optimizeRoutes({
    required List<CandidateRoute> routes,
    required List<HospitalTarget> hospitals,
    EmergencyCondition? condition,
    String? bloodGroup,
    List<String> insuranceSchemes = const [],
    bool insuranceRequired = false,
  }) {
    final hospitalsById = {
      for (final hospital in hospitals) hospital.id: hospital,
    };
    final allAvailable =
        routes.where((route) => !_isRouteBlocked(route)).map((route) {
          final hospital = hospitalsById[route.hospital.id];
          return hospital == null ? route : route.withHospital(hospital);
        }).toList()..sort((first, second) {
          int preference(CandidateRoute route) {
            var score = 0;
            if (condition != null &&
                incompatibilityReason(
                      hospital: route.hospital,
                      condition: condition,
                      bloodGroup: bloodGroup,
                      insuranceSchemes: insuranceSchemes,
                      insuranceRequired: insuranceRequired,
                    ) ==
                    null) {
              score += 100;
            }
            if (route.hospital.isQualified) score += 20;
            if (insuranceRequired &&
                route.hospital.acceptedSchemes.any(
                  (scheme) => insuranceSchemes.any(
                    (required) =>
                        required.toLowerCase() == scheme.toLowerCase(),
                  ),
                )) {
              score += 10;
            }
            if (route.hospital.icuBedsAvailable != null &&
                route.hospital.icuBedsAvailable! > 0) {
              score += 2;
            }
            if (route.hospital.oxygenAvailable == true) score += 2;
            return score;
          }

          final byPreference = preference(second).compareTo(preference(first));
          if (byPreference != 0) return byPreference;
          final byTime = first.durationMinutes.compareTo(
            second.durationMinutes,
          );
          if (byTime != 0) return byTime;
          return first.distanceKm.compareTo(second.distanceKm);
        });

    // Resource and specialty mismatches affect ranking only: nearby hospitals
    // must remain visible as route choices even when data is incomplete.
    final available = allAvailable;
    final rejectedHospitals = <String, String>{};

    CandidateRoute? bestQualified;
    for (final route in available) {
      final conditionCompatible =
          condition == null ||
          incompatibilityReason(
                hospital: route.hospital,
                condition: condition,
                bloodGroup: bloodGroup,
                insuranceSchemes: insuranceSchemes,
                insuranceRequired: insuranceRequired,
              ) ==
              null;
      if (conditionCompatible && route.hospital.isQualified) {
        bestQualified = route;
        break;
      }
    }
    final fallback = available.isEmpty
        ? null
        : available.reduce((first, second) {
            if (first.durationMinutes != second.durationMinutes) {
              return first.durationMinutes < second.durationMinutes
                  ? first
                  : second;
            }
            return first.distanceKm <= second.distanceKm ? first : second;
          });
    final statusMessage = available.isEmpty
        ? condition != null && rejectedHospitals.isNotEmpty
              ? 'No hospital meets the required condition resources'
              : 'No routes are available'
        : bestQualified == null
        ? 'No hospital is confirmed ready'
        : null;

    return RouteOptimizationResult(
      allRoutes: List.unmodifiable(available),
      bestQualifiedRoute: bestQualified,
      fallbackRoute: fallback,
      statusMessage: statusMessage,
      rejectedHospitals: Map.unmodifiable(rejectedHospitals),
    );
  }

  String? incompatibilityReason({
    required HospitalTarget hospital,
    required EmergencyCondition condition,
    String? bloodGroup,
    List<String> insuranceSchemes = const [],
    bool insuranceRequired = false,
  }) {
    final specialties = hospital.specialties.map(_normalizeResource).toSet();
    if (!specialties.contains(condition.specialty)) {
      return 'Specialty unavailable';
    }
    final capabilities = hospital.capabilities.map(_normalizeResource).toSet();
    for (final capability in condition.requiredCapabilities) {
      if (capability == 'icu') {
        if ((hospital.icuBedsAvailable ?? 0) <= 0) return 'No ICU';
      } else if (!capabilities.contains(capability)) {
        return switch (capability) {
          'cath_lab' => 'No Cath Lab',
          'ct_mri' => 'No CT/MRI',
          'thrombolysis' => 'No Thrombolysis',
          'trauma_center' => 'No Trauma Center',
          'operating_theatre' => 'No OT',
          'blood_bank' => 'No Blood Bank',
          'high_flow_oxygen' => 'No High-Flow Oxygen',
          'burn_unit' => 'No Burn Unit',
          'emergency_icu' => 'No Emergency ICU',
          _ => 'Resource unavailable',
        };
      }
    }
    if (condition == EmergencyCondition.cardiac ||
        condition == EmergencyCondition.respiratory ||
        condition == EmergencyCondition.burns) {
      if (hospital.oxygenAvailable != true) return 'No Oxygen';
    }
    if (condition == EmergencyCondition.respiratory &&
        (hospital.ventilatorsAvailable ?? 0) <= 0) {
      return 'No Ventilator';
    }
    if (condition == EmergencyCondition.bleeding ||
        condition == EmergencyCondition.trauma ||
        condition == EmergencyCondition.pregnancy) {
      final group = _normalizeBloodGroup(bloodGroup);
      if (group.isEmpty || (hospital.bloodStock[group] ?? 0) <= 0) {
        return 'No ${bloodGroup?.trim().isNotEmpty == true ? bloodGroup : 'matching'} Blood';
      }
    }
    final requiredSpecialists = condition.requiredSpecialists
        .map(_normalizeResource)
        .toSet();
    final availableSpecialists = hospital.specialistsOnDuty
        .map(_normalizeResource)
        .toSet();
    for (final required in requiredSpecialists) {
      if (!availableSpecialists.contains(required)) {
        return required == 'cardiologist'
            ? 'No Cardiologist'
            : required == 'neurologist'
            ? 'No Neurologist'
            : required == 'obstetrician'
            ? 'No Obstetrician'
            : required == 'emergency_physician'
            ? 'No Emergency Physician'
            : required == 'trauma_surgeon'
            ? 'No Trauma Surgeon'
            : 'No Orthopaedic Surgeon';
      }
    }
    if (insuranceRequired) {
      final accepted = hospital.acceptedSchemes.map(_normalizeResource).toSet();
      if (accepted.isEmpty ||
          (insuranceSchemes.isNotEmpty &&
              !insuranceSchemes
                  .map(_normalizeResource)
                  .any(accepted.contains))) {
        return 'Insurance not accepted';
      }
    }
    return null;
  }

  String _normalizeResource(String value) => value
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
      .replaceAll(RegExp(r'^_|_$'), '');

  String _normalizeBloodGroup(String? value) =>
      (value ?? '').toUpperCase().replaceAll(RegExp(r'\s+'), '');

  bool _isRouteBlocked(CandidateRoute route) =>
      _blockedRouteIds.contains(route.id) ||
      _blockedSignatures.contains(route.routeSignature);

  Future<List<CandidateRoute>> _fetchRoutesForHospital({
    required LatLng origin,
    required HospitalTarget hospital,
  }) async {
    if (_googleRoutesApiKey.isNotEmpty) {
      try {
        final routes = await _fetchFromGoogle(
          origin: origin,
          hospital: hospital,
        );
        if (routes.isNotEmpty) return routes;
      } on Object {
        // Google failures intentionally fall through to the free OSRM service.
      }
    }

    Object? lastError;
    for (final endpoint in _osrmEndpoints) {
      try {
        final routes = await _fetchFromEndpoint(
          endpoint: endpoint,
          origin: origin,
          hospital: hospital,
        );
        if (routes.isNotEmpty) return routes;
        lastError = const RouteFetchException(
          'The route service returned no route',
        );
      } on RouteFetchException catch (error) {
        lastError = error;
      } on http.ClientException catch (error) {
        lastError = error;
      } on TimeoutException catch (error) {
        lastError = error;
      } on FormatException catch (error) {
        lastError = error;
      }
    }
    throw RouteFetchException(
      'Could not get a route to ${hospital.name}: '
      '${lastError ?? 'route service unavailable'}',
    );
  }

  Future<List<CandidateRoute>> _fetchFromGoogle({
    required LatLng origin,
    required HospitalTarget hospital,
  }) async {
    final response = await _client
        .post(
          Uri.parse(_googleRoutesUri),
          headers: {
            'Content-Type': 'application/json',
            'X-Goog-Api-Key': _googleRoutesApiKey,
            'X-Goog-FieldMask': _googleRoutesFieldMask,
          },
          body: jsonEncode({
            'origin': {
              'location': {
                'latLng': {
                  'latitude': origin.latitude,
                  'longitude': origin.longitude,
                },
              },
            },
            'destination': {
              'location': {
                'latLng': {
                  'latitude': hospital.location.latitude,
                  'longitude': hospital.location.longitude,
                },
              },
            },
            'travelMode': 'DRIVE',
            'routingPreference': 'TRAFFIC_AWARE_OPTIMAL',
            'computeAlternativeRoutes': true,
            'extraComputations': ['TRAFFIC_ON_POLYLINE'],
          }),
        )
        .timeout(const Duration(seconds: 5));

    if (response.statusCode != 200) {
      throw RouteFetchException(
        'Google Routes returned ${response.statusCode}',
      );
    }
    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic> || decoded['routes'] is! List) {
      throw const FormatException('Unexpected Google Routes response');
    }

    final parsed = <CandidateRoute>[];
    final routes = decoded['routes'] as List<dynamic>;
    for (var index = 0; index < routes.length; index++) {
      final route = routes[index];
      if (route is! Map<String, dynamic>) continue;
      final candidate = _parseGoogleRoute(
        route,
        hospital: hospital,
        routeIndex: index,
      );
      if (candidate != null) parsed.add(candidate);
    }
    parsed.sort((first, second) {
      final byTime = first.durationMinutes.compareTo(second.durationMinutes);
      if (byTime != 0) return byTime;
      return first.distanceKm.compareTo(second.distanceKm);
    });
    return parsed;
  }

  CandidateRoute? _parseGoogleRoute(
    Map<String, dynamic> raw, {
    required HospitalTarget hospital,
    required int routeIndex,
  }) {
    final polyline = raw['polyline'];
    final encoded = polyline is Map<String, dynamic>
        ? polyline['encodedPolyline']
        : null;
    if (encoded is! String || raw['distanceMeters'] is! num) return null;
    final points = _decodePolyline(encoded);
    final durationSeconds = _parseDurationSeconds(raw['duration']);
    final staticDurationSeconds = _parseDurationSeconds(raw['staticDuration']);
    if (points.length < 2 || durationSeconds == null) return null;
    final staticMinutes = staticDurationSeconds == null
        ? null
        : staticDurationSeconds / 60;
    final warnings = raw['warnings'] is List
        ? (raw['warnings'] as List).whereType<String>().toList(growable: false)
        : const <String>[];
    final description = raw['description'] is String
        ? (raw['description'] as String).trim()
        : '';
    final travelAdvisory = raw['travelAdvisory'];
    final rawIntervals = travelAdvisory is Map<String, dynamic>
        ? travelAdvisory['speedReadingIntervals']
        : null;
    final trafficSegments = _decodeTrafficSegments(points, rawIntervals);
    return CandidateRoute(
      id: '${hospital.id}:google_traffic:$routeIndex',
      hospital: hospital,
      points: List.unmodifiable(points),
      durationMinutes: durationSeconds / 60,
      distanceKm: (raw['distanceMeters'] as num).toDouble() / 1000,
      summary: description,
      steps: const [],
      sourceEndpoint: _googleRoutesUri,
      source: 'google_traffic',
      staticDurationMinutes: staticMinutes,
      trafficDelayMinutes: staticMinutes == null
          ? null
          : durationSeconds / 60 - staticMinutes,
      warnings: warnings,
      trafficSegments: List.unmodifiable(trafficSegments),
    );
  }

  List<TrafficSegment> _decodeTrafficSegments(
    List<LatLng> points,
    Object? rawIntervals,
  ) {
    if (rawIntervals is! List || rawIntervals.isEmpty) {
      return [
        TrafficSegment(points: List.unmodifiable(points), speed: 'NORMAL'),
      ];
    }
    final segments = <TrafficSegment>[];
    for (final raw in rawIntervals) {
      if (raw is! Map<String, dynamic>) continue;
      final startValue = raw['startPolylinePointIndex'] ?? 0;
      final endValue = raw['endPolylinePointIndex'] ?? points.length - 1;
      if (startValue is! num || endValue is! num || points.isEmpty) continue;
      final start = startValue.toInt().clamp(0, points.length - 1);
      final end = endValue.toInt().clamp(start, points.length - 1);
      final speed = switch (raw['speed']) {
        'SLOW' => 'SLOW',
        'TRAFFIC_JAM' => 'TRAFFIC_JAM',
        _ => 'NORMAL',
      };
      if (end <= start) continue;
      segments.add(
        TrafficSegment(
          points: List.unmodifiable(points.sublist(start, end + 1)),
          speed: speed,
        ),
      );
    }
    return segments.isEmpty
        ? [TrafficSegment(points: List.unmodifiable(points), speed: 'NORMAL')]
        : segments;
  }

  double? _parseDurationSeconds(Object? raw) {
    if (raw is! String) return null;
    final match = RegExp(r'^([0-9]+(?:\.[0-9]+)?)s$').firstMatch(raw);
    return match == null ? null : double.tryParse(match.group(1)!);
  }

  List<LatLng> _decodePolyline(String encoded) {
    final points = <LatLng>[];
    var index = 0;
    var latitude = 0;
    var longitude = 0;

    int readDelta() {
      var result = 0;
      var shift = 0;
      int chunk;
      do {
        if (index >= encoded.length) {
          throw const FormatException('Invalid encoded route polyline');
        }
        chunk = encoded.codeUnitAt(index++) - 63;
        if (chunk < 0 || chunk > 63) {
          throw const FormatException('Invalid encoded route polyline');
        }
        result |= (chunk & 0x1f) << shift;
        shift += 5;
      } while (chunk >= 0x20);
      return result.isOdd ? ~(result >> 1) : result >> 1;
    }

    while (index < encoded.length) {
      latitude += readDelta();
      longitude += readDelta();
      points.add(LatLng(latitude / 1e5, longitude / 1e5));
    }
    return points;
  }

  Future<List<CandidateRoute>> _fetchFromEndpoint({
    required String endpoint,
    required LatLng origin,
    required HospitalTarget hospital,
  }) async {
    final uri = Uri.parse(
      '$endpoint/route/v1/driving/'
      '${origin.longitude},${origin.latitude};'
      '${hospital.location.longitude},${hospital.location.latitude}'
      '?overview=full&geometries=geojson&alternatives=true&steps=true',
    );
    final response = await _client
        .get(
          uri,
          headers: const {
            'Accept': 'application/json',
            'User-Agent': 'PranaDrive/1.0',
          },
        )
        .timeout(const Duration(seconds: 10));

    if (response.statusCode != 200) {
      throw RouteFetchException(
        'Route service returned ${response.statusCode}',
      );
    }
    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic> ||
        decoded['code'] != 'Ok' ||
        decoded['routes'] is! List) {
      throw const FormatException('Unexpected route service response');
    }

    final parsed = <CandidateRoute>[];
    final routes = decoded['routes'] as List<dynamic>;
    for (var index = 0; index < routes.length; index++) {
      final route = routes[index];
      if (route is! Map<String, dynamic>) continue;
      final candidate = _parseRoute(
        route,
        hospital: hospital,
        routeIndex: index,
        endpoint: endpoint,
      );
      if (candidate != null) parsed.add(candidate);
    }
    return parsed;
  }

  CandidateRoute? _parseRoute(
    Map<String, dynamic> raw, {
    required HospitalTarget hospital,
    required int routeIndex,
    required String endpoint,
  }) {
    final geometry = raw['geometry'];
    if (geometry is! Map<String, dynamic> || geometry['coordinates'] is! List) {
      return null;
    }
    final coordinates = geometry['coordinates'] as List<dynamic>;
    final points = <LatLng>[];
    for (final coordinate in coordinates) {
      if (coordinate is! List ||
          coordinate.length < 2 ||
          coordinate[0] is! num ||
          coordinate[1] is! num) {
        continue;
      }
      points.add(
        LatLng(
          (coordinate[1] as num).toDouble(),
          (coordinate[0] as num).toDouble(),
        ),
      );
    }
    if (points.length < 2 ||
        raw['distance'] is! num ||
        raw['duration'] is! num) {
      return null;
    }

    final legs = raw['legs'];
    final steps = <String>[];
    final guidanceSteps = <RouteManeuver>[];
    var summary = '';
    if (legs is List && legs.isNotEmpty && legs.first is Map<String, dynamic>) {
      final firstLeg = legs.first as Map<String, dynamic>;
      final legSummary = firstLeg['summary'];
      if (legSummary is String) summary = legSummary.trim();
      final rawSteps = firstLeg['steps'];
      if (rawSteps is List) {
        for (final step in rawSteps.whereType<Map<String, dynamic>>()) {
          final maneuver = step['maneuver'];
          final name = step['name'] is String
              ? (step['name'] as String).trim()
              : '';
          final type = maneuver is Map<String, dynamic>
              ? (maneuver['type']?.toString() ?? '')
              : '';
          final modifier = maneuver is Map<String, dynamic>
              ? (maneuver['modifier']?.toString() ?? '')
              : '';
          final instruction = [
            type,
            modifier,
            name,
          ].where((part) => part.trim().isNotEmpty).join(' ');
          if (instruction.isNotEmpty) steps.add(instruction);
          final distance = step['distance'];
          if (maneuver is Map<String, dynamic> && distance is num) {
            guidanceSteps.add(
              RouteManeuver(
                type: type,
                modifier: modifier,
                roadName: name,
                distanceMeters: distance.toDouble(),
              ),
            );
          }
        }
      }
    }
    if (summary.isEmpty && steps.isNotEmpty) summary = steps.first;

    return CandidateRoute(
      id: '${hospital.id}:$endpoint:$routeIndex',
      hospital: hospital,
      points: List.unmodifiable(points),
      durationMinutes: (raw['duration'] as num).toDouble() / 60,
      distanceKm: (raw['distance'] as num).toDouble() / 1000,
      summary: summary,
      steps: List.unmodifiable(steps),
      sourceEndpoint: endpoint,
      guidanceSteps: List.unmodifiable(guidanceSteps),
      source: 'osrm',
    );
  }

  void dispose() {
    if (_ownsClient) _client.close();
  }
}
