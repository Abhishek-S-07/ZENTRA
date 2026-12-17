import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

enum HospitalReadiness { unknown, ready, notReady }

class HospitalTarget {
  HospitalTarget({
    required this.id,
    required this.name,
    required this.shortName,
    required this.location,
    this.bedStatus = HospitalReadiness.unknown,
    this.oxygenStatus = HospitalReadiness.unknown,
    this.bloodStatus = HospitalReadiness.unknown,
  });

  final String id;
  final String name;
  final String shortName;
  final LatLng location;
  HospitalReadiness bedStatus;
  HospitalReadiness oxygenStatus;
  HospitalReadiness bloodStatus;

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
  }) => HospitalTarget(
    id: id,
    name: name,
    shortName: shortName,
    location: location,
    bedStatus: bedStatus ?? this.bedStatus,
    oxygenStatus: oxygenStatus ?? this.oxygenStatus,
    bloodStatus: bloodStatus ?? this.bloodStatus,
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
  });

  final List<CandidateRoute> allRoutes;
  final CandidateRoute? bestQualifiedRoute;
  final CandidateRoute? fallbackRoute;
  final String? statusMessage;

  CandidateRoute? get activeRoute => bestQualifiedRoute ?? fallbackRoute;
}

class RouteFetchException implements Exception {
  const RouteFetchException(this.message);

  final String message;

  @override
  String toString() => message;
}

class RouteEngine {
  RouteEngine({http.Client? client, List<String>? endpoints})
    : _client = client ?? http.Client(),
      _ownsClient = client == null,
      _osrmEndpoints = endpoints ?? _defaultOsrmEndpoints;

  static const LatLng defaultOrigin = LatLng(13.0109, 80.2354);

  static const List<String> _defaultOsrmEndpoints = [
    'https://router.project-osrm.org',
    'https://routing.openstreetmap.de/routed-car',
  ];

  final http.Client _client;
  final bool _ownsClient;
  final List<String> _osrmEndpoints;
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

    return collected.where((route) => !_isRouteBlocked(route)).toList();
  }

  RouteOptimizationResult optimizeRoutes({
    required List<CandidateRoute> routes,
    required List<HospitalTarget> hospitals,
  }) {
    final hospitalsById = {
      for (final hospital in hospitals) hospital.id: hospital,
    };
    final available =
        routes.where((route) => !_isRouteBlocked(route)).map((route) {
          final hospital = hospitalsById[route.hospital.id];
          return hospital == null ? route : route.withHospital(hospital);
        }).toList()..sort((first, second) {
          final byTime = first.durationMinutes.compareTo(
            second.durationMinutes,
          );
          if (byTime != 0) return byTime;
          return first.distanceKm.compareTo(second.distanceKm);
        });

    CandidateRoute? bestQualified;
    for (final route in available) {
      if (route.hospital.isQualified) {
        bestQualified = route;
        break;
      }
    }
    final fallback = available.isEmpty ? null : available.first;
    final statusMessage = available.isEmpty
        ? 'No routes are available'
        : bestQualified == null
        ? 'No hospital is confirmed ready'
        : null;

    return RouteOptimizationResult(
      allRoutes: List.unmodifiable(available),
      bestQualifiedRoute: bestQualified,
      fallbackRoute: fallback,
      statusMessage: statusMessage,
    );
  }

  bool _isRouteBlocked(CandidateRoute route) =>
      _blockedRouteIds.contains(route.id) ||
      _blockedSignatures.contains(route.routeSignature);

  Future<List<CandidateRoute>> _fetchRoutesForHospital({
    required LatLng origin,
    required HospitalTarget hospital,
  }) async {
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
    );
  }

  void dispose() {
    if (_ownsClient) _client.close();
  }
}
