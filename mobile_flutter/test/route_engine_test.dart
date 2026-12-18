import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:mobile_flutter/pranadrive/ble_service.dart';
import 'package:mobile_flutter/pranadrive/emergency_condition.dart';
import 'package:mobile_flutter/pranadrive/patient_qr_payload.dart';
import 'package:mobile_flutter/pranadrive/route_engine.dart';

void main() {
  test('fetches traffic-aware Google routes and sorts by live ETA', () async {
    final client = MockClient((request) async {
      expect(request.method, 'POST');
      expect(
        request.url.toString(),
        'https://routes.googleapis.com/directions/v2:computeRoutes',
      );
      expect(request.headers['Content-Type'], 'application/json');
      expect(request.headers['X-Goog-Api-Key'], 'test-key');
      expect(
        request.headers['X-Goog-FieldMask'],
        'routes.duration,routes.staticDuration,routes.distanceMeters,'
        'routes.polyline.encodedPolyline,routes.description,routes.warnings,'
        'routes.travelAdvisory.speedReadingIntervals',
      );
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      expect(body['travelMode'], 'DRIVE');
      expect(body['routingPreference'], 'TRAFFIC_AWARE_OPTIMAL');
      expect(body['computeAlternativeRoutes'], isTrue);
      expect(body['extraComputations'], ['TRAFFIC_ON_POLYLINE']);
      expect(body['origin']['location']['latLng']['latitude'], 13.0109);
      return http.Response(
        jsonEncode({
          'routes': [
            {
              'duration': '840s',
              'staticDuration': '600s',
              'distanceMeters': 4200,
              'polyline': {'encodedPolyline': '_p~iF~ps|U_ulLnnqC_mqNvxq`@'},
              'description': 'Slower route',
              'warnings': ['Road work'],
              'travelAdvisory': {
                'speedReadingIntervals': [
                  {
                    'startPolylinePointIndex': 0,
                    'endPolylinePointIndex': 1,
                    'speed': 'SLOW',
                  },
                  {
                    'startPolylinePointIndex': 1,
                    'endPolylinePointIndex': 2,
                    'speed': 'TRAFFIC_JAM',
                  },
                ],
              },
            },
            {
              'duration': '540s',
              'staticDuration': '480s',
              'distanceMeters': 3900,
              'polyline': {'encodedPolyline': '_p~iF~ps|U_ulLnnqC_mqNvxq`@'},
              'description': 'Fastest route',
              'warnings': [],
            },
          ],
        }),
        200,
      );
    });
    final engine = RouteEngine(
      client: client,
      endpoints: const [],
      googleRoutesApiKey: 'test-key',
    );
    addTearDown(engine.dispose);
    final hospital = HospitalTarget(
      id: 'target',
      name: 'Test Hospital',
      shortName: 'Test',
      location: const LatLng(13.02, 80.25),
    );

    final routes = await engine.fetchAllHospitalRoutes(
      origin: RouteEngine.defaultOrigin,
      hospitals: [hospital],
    );

    expect(routes.map((route) => route.summary), [
      'Fastest route',
      'Slower route',
    ]);
    expect(routes.first.source, 'google_traffic');
    expect(routes.first.durationMinutes, 9);
    expect(routes.first.staticDurationMinutes, 8);
    expect(routes.first.trafficDelayMinutes, 1);
    expect(routes.last.trafficDelayMinutes, 4);
    expect(routes.last.trafficStatus, '+4 min delay');
    expect(routes.last.warnings, ['Road work']);
    expect(routes.last.trafficSegments, hasLength(2));
    expect(routes.last.trafficSegments.first.speed, 'SLOW');
    expect(routes.last.trafficSegments.first.points, hasLength(2));
    expect(
      routes.last.trafficSegments.first.points.last,
      routes.last.trafficSegments[1].points.first,
    );
    expect(routes.first.points, hasLength(3));
    expect(routes.first.points.first.latitude, closeTo(38.5, 0.00001));
    expect(routes.first.points.first.longitude, closeTo(-120.2, 0.00001));
  });

  test('falls back to OSRM when Google Routes is rate limited', () async {
    final client = MockClient((request) async {
      if (request.method == 'POST') {
        expect(request.url.host, 'routes.googleapis.com');
        return http.Response('Rate limited', 429);
      }
      expect(request.method, 'GET');
      expect(request.url.host, 'osrm.test');
      return http.Response(jsonEncode(_osrmResponse), 200);
    });
    final engine = RouteEngine(
      client: client,
      endpoints: const ['https://osrm.test'],
      googleRoutesApiKey: 'test-key',
    );
    addTearDown(engine.dispose);
    final hospital = HospitalTarget(
      id: 'target',
      name: 'Test Hospital',
      shortName: 'Test',
      location: const LatLng(13.02, 80.25),
    );

    final routes = await engine.fetchAllHospitalRoutes(
      origin: RouteEngine.defaultOrigin,
      hospitals: [hospital],
    );

    expect(routes, hasLength(2));
    expect(routes.first.source, 'osrm');
    expect(routes.first.durationMinutes, 10);
  });

  test('fetches and parses actual OSRM route geometry and values', () async {
    final client = MockClient((request) async {
      expect(request.method, 'GET');
      expect(request.url.host, 'osrm.test');
      expect(request.url.path, contains('/route/v1/driving/'));
      expect(request.url.queryParameters['geometries'], 'geojson');
      expect(request.url.queryParameters['alternatives'], 'true');
      return http.Response(jsonEncode(_osrmResponse), 200);
    });
    final engine = RouteEngine(
      client: client,
      endpoints: const ['https://osrm.test'],
    );
    addTearDown(engine.dispose);

    final hospital = HospitalTarget(
      id: 'target',
      name: 'Test Hospital',
      shortName: 'Test',
      location: const LatLng(13.02, 80.25),
    );
    final routes = await engine.fetchAllHospitalRoutes(
      origin: RouteEngine.defaultOrigin,
      hospitals: [hospital],
    );

    expect(routes, hasLength(2));
    expect(routes.first.durationMinutes, 10);
    expect(routes.first.distanceKm, 4.2);
    expect(routes.first.summary, 'Anna Salai');
    expect(routes.first.points, hasLength(3));
    expect(routes.first.points.first.latitude, closeTo(13.01, 0.00001));
    expect(routes.first.steps, contains('turn right Anna Salai'));
    expect(routes.first.guidanceSteps, hasLength(1));
    expect(routes.first.guidanceSteps.first.modifier, 'right');
    expect(routes.first.guidanceSteps.first.roadName, 'Anna Salai');
    expect(routes.first.guidanceSteps.first.distanceMeters, 420);
    expect(routes.first.sourceEndpoint, 'https://osrm.test');
  });

  test('optimizes qualified routes and keeps a fastest fallback', () {
    final hospitals = [
      _hospital('ready', HospitalReadiness.ready),
      _hospital('unknown', HospitalReadiness.unknown),
    ];
    final routes = [
      _candidate(hospitals[0], id: 'ready-long', minutes: 12),
      _candidate(hospitals[0], id: 'ready-fast', minutes: 8),
      _candidate(hospitals[1], id: 'unknown-fastest', minutes: 5),
    ];
    final engine = RouteEngine(endpoints: const []);
    addTearDown(engine.dispose);

    final optimized = engine.optimizeRoutes(
      routes: routes,
      hospitals: hospitals,
    );

    expect(optimized.bestQualifiedRoute?.id, 'ready-fast');
    expect(optimized.fallbackRoute?.id, 'unknown-fastest');
    expect(optimized.activeRoute?.id, 'ready-fast');
    expect(optimized.statusMessage, isNull);
  });

  test(
    'keeps specialty mismatches visible while ranking compatible routes',
    () {
      final qualified = _hospital('qualified', HospitalReadiness.ready)
        ..specialties = ['cardiac']
        ..capabilities = ['cath_lab', 'icu']
        ..icuBedsAvailable = 1
        ..oxygenAvailable = true
        ..specialistsOnDuty = ['cardiologist'];
      final nearby = _hospital('nearby', HospitalReadiness.ready)
        ..specialties = ['ophthalmology'];
      final routes = [
        _candidate(nearby, id: 'nearby-fast', minutes: 4),
        _candidate(qualified, id: 'qualified-slower', minutes: 8),
      ];
      final engine = RouteEngine(endpoints: const []);
      addTearDown(engine.dispose);

      final result = engine.optimizeRoutes(
        routes: routes,
        hospitals: [qualified, nearby],
        condition: EmergencyCondition.cardiac,
      );

      expect(result.allRoutes.map((route) => route.id), hasLength(2));
      expect(result.allRoutes.first.id, 'qualified-slower');
      expect(result.bestQualifiedRoute?.id, 'qualified-slower');
      expect(result.rejectedHospitals, isEmpty);
    },
  );

  test('re-optimizes when hospital readiness changes', () {
    final firstHospital = _hospital('first', HospitalReadiness.ready);
    final secondHospital = _hospital('second', HospitalReadiness.ready);
    final routes = [
      _candidate(firstHospital, id: 'first-fast', minutes: 5),
      _candidate(secondHospital, id: 'second-ready', minutes: 8),
    ];
    final engine = RouteEngine(endpoints: const []);
    addTearDown(engine.dispose);

    expect(
      engine
          .optimizeRoutes(
            routes: routes,
            hospitals: [firstHospital, secondHospital],
          )
          .bestQualifiedRoute
          ?.id,
      'first-fast',
    );

    firstHospital.bedStatus = HospitalReadiness.notReady;
    final updated = engine.optimizeRoutes(
      routes: routes,
      hospitals: [firstHospital, secondHospital],
    );
    expect(updated.bestQualifiedRoute?.id, 'second-ready');
    expect(updated.activeRoute?.hospital.id, 'second');
  });

  test('blocking a route removes it without blocking its shared road name', () {
    final hospital = _hospital('ready', HospitalReadiness.ready);
    final first = _candidate(hospital, id: 'route-one', minutes: 6);
    final second = _candidate(
      hospital,
      id: 'route-two',
      minutes: 8,
      points: const [LatLng(13.1, 80.1), LatLng(13.2, 80.2)],
    );
    final engine = RouteEngine(endpoints: const []);
    addTearDown(engine.dispose);

    engine.blockRoute(first);
    final optimized = engine.optimizeRoutes(
      routes: [first, second],
      hospitals: [hospital],
    );
    expect(optimized.allRoutes.map((route) => route.id), ['route-two']);
    expect(optimized.activeRoute?.id, 'route-two');
    expect(engine.fastestAvailableRoute(optimized.allRoutes)?.id, 'route-two');

    engine.blockRoute(second);
    final empty = engine.optimizeRoutes(
      routes: [first, second],
      hospitals: [hospital],
    );
    expect(empty.allRoutes, isEmpty);
    expect(empty.activeRoute, isNull);

    engine.clearBlockedRoutes();
    final restored = engine.optimizeRoutes(
      routes: [first, second],
      hospitals: [hospital],
    );
    expect(restored.allRoutes, hasLength(2));
    expect(restored.bestQualifiedRoute?.id, 'route-one');
  });

  test('demo hospital statuses are mixed and qualify several hospitals', () {
    final hospitals = RouteEngine.defaultChennaiHospitals();
    final engine = RouteEngine(endpoints: const []);
    addTearDown(engine.dispose);

    engine.applyDemoReadyStatuses(hospitals);

    expect(hospitals.where((hospital) => hospital.isQualified), hasLength(3));
    expect(hospitals.any((hospital) => hospital.isExplicitlyBlocked), isTrue);
    expect(
      RouteEngine.defaultChennaiHospitals().every(
        (hospital) => hospital.bedStatus == HospitalReadiness.unknown,
      ),
      isTrue,
    );
  });

  test('surfaces route service failures without inventing a route', () async {
    final client = MockClient(
      (_) async => http.Response('Service unavailable', 503),
    );
    final engine = RouteEngine(
      client: client,
      endpoints: const ['https://osrm.test'],
    );
    addTearDown(engine.dispose);
    final hospital = HospitalTarget(
      id: 'target',
      name: 'Test Hospital',
      shortName: 'Test',
      location: const LatLng(13.02, 80.25),
    );

    await expectLater(
      engine.fetchAllHospitalRoutes(
        origin: RouteEngine.defaultOrigin,
        hospitals: [hospital],
      ),
      throwsA(isA<RouteFetchException>()),
    );
  });

  test('parses ESP32 vital and patient fields', () {
    final vitals = SensorVitals.fromJson({
      'hr': 78.4,
      'spo2': '94.0',
      'f': '1',
      't': 2.0,
      's': '1',
    });

    expect(vitals.heartRate, 78);
    expect(vitals.oxygen, 94);
    expect(vitals.fingerDetected, isTrue);
    expect(vitals.triage, 2);
    expect(vitals.paymentCard, 1);
    expect(vitals.hr, 78);
    expect(vitals.spo2, 94);
    expect(vitals.fingerOn, isTrue);
    expect(vitals.scheme, 1);
    expect(vitals.isSensorHardwareConnected, isTrue);

    final disconnectedSensor = SensorVitals.fromJson({
      'hw': '0',
      'hr': 0,
      'spo2': 0,
      'f': 0,
    });
    expect(disconnectedSensor.isSensorHardwareConnected, isFalse);
  });

  test('defaults sensor hardware to connected when hw is omitted', () {
    final vitals = SensorVitals.fromJson({
      'hr': '78.0',
      'spo2': 95.5,
      'f': 1.0,
      't': '2',
      's': 1.0,
    });

    expect(vitals.heartRate, 78);
    expect(vitals.oxygen, 96);
    expect(vitals.fingerDetected, isTrue);
    expect(vitals.triage, 2);
    expect(vitals.paymentCard, 1);
    expect(vitals.isSensorHardwareConnected, isTrue);
  });

  test('treats any nonzero sensor hardware value as connected', () {
    final vitals = SensorVitals.fromJson({
      'hw': '2.0',
      'hr': 78,
      'spo2': 95,
      'f': 1,
    });

    expect(vitals.isSensorHardwareConnected, isTrue);
  });

  test('parses PranaDrive-A1 telemetry and optional Node 1 coordinates', () {
    final vitals = SensorVitals.fromJson({
      'hr': 88,
      'spo2': 97,
      'fingerPresent': true,
      'perfusion': 2.4,
      'triage': 3,
      'lat': 13.0827,
      'lon': 80.2707,
    });

    expect(vitals.heartRate, 88);
    expect(vitals.oxygen, 97);
    expect(vitals.fingerDetected, isTrue);
    expect(vitals.perfusion, 2.4);
    expect(vitals.triage, 3);
    expect(vitals.latitude, 13.0827);
    expect(vitals.longitude, 80.2707);
    expect(vitals.sensorConnected, isTrue);
  });

  test('infers finger presence from live vitals when f is absent', () {
    final vitals = SensorVitals.fromJson({'hr': 72, 'spo2': 0});
    expect(vitals.fingerDetected, isTrue);

    final noFinger = SensorVitals.fromJson({'hr': 0, 'spo2': 0});
    expect(noFinger.fingerDetected, isFalse);
  });

  test('reads patient details from supported QR field names', () {
    final patient = PatientQrPayload.parse(
      '{"abha_id":"P-104","patient_name":"Anu","blood_group":"a+","scheme":"Private"}',
    );

    expect(patient.patientId, 'P-104');
    expect(patient.name, 'Anu');
    expect(patient.bloodGroup, 'a+');
    expect(patient.scheme, 'Private');
  });
}

HospitalTarget _hospital(String id, HospitalReadiness readiness) =>
    HospitalTarget(
      id: id,
      name: id,
      shortName: id,
      location: const LatLng(13.02, 80.25),
      bedStatus: readiness,
      oxygenStatus: readiness,
      bloodStatus: readiness,
    );

CandidateRoute _candidate(
  HospitalTarget hospital, {
  required String id,
  required double minutes,
  List<LatLng> points = const [LatLng(13.01, 80.23), LatLng(13.02, 80.24)],
}) => CandidateRoute(
  id: id,
  hospital: hospital,
  points: points,
  durationMinutes: minutes,
  distanceKm: minutes / 2,
  summary: 'Anna Salai',
  steps: const ['turn right Anna Salai'],
  sourceEndpoint: 'https://osrm.test',
);

const _osrmResponse = {
  'code': 'Ok',
  'routes': [
    {
      'distance': 4200,
      'duration': 600,
      'geometry': {
        'coordinates': [
          [80.23, 13.01],
          [80.24, 13.02],
          [80.25, 13.03],
        ],
      },
      'legs': [
        {
          'summary': 'Anna Salai',
          'steps': [
            {
              'name': 'Anna Salai',
              'distance': 420,
              'maneuver': {'type': 'turn', 'modifier': 'right'},
            },
          ],
        },
      ],
    },
    {
      'distance': 5000,
      'duration': 720,
      'geometry': {
        'coordinates': [
          [80.23, 13.01],
          [80.235, 13.025],
        ],
      },
      'legs': [
        {'summary': 'Mount Road', 'steps': []},
      ],
    },
  ],
};
