import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:mobile_flutter/pranadrive/route_engine.dart';
import 'package:mobile_flutter/pranadrive/rural_cache.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('saves and restores hospitals and route corridors', () async {
    final hospital = HospitalTarget(
      id: 'hospital-1',
      name: 'Rural Hospital',
      shortName: 'Rural',
      location: const LatLng(12.5, 78.25),
      bedStatus: HospitalReadiness.ready,
      oxygenStatus: HospitalReadiness.notReady,
      bloodStatus: HospitalReadiness.unknown,
    );
    final route = CandidateRoute(
      id: 'route-1',
      hospital: hospital,
      points: const [LatLng(12.0, 78.0), LatLng(12.5, 78.25)],
      durationMinutes: 21,
      distanceKm: 16.4,
      summary: 'Rural road',
      steps: const ['depart', 'turn right'],
      sourceEndpoint: 'offline-cache',
      source: 'google_traffic',
      staticDurationMinutes: 18,
      trafficDelayMinutes: 3,
      guidanceSteps: const [
        RouteManeuver(
          type: 'turn',
          modifier: 'right',
          roadName: 'Rural road',
          distanceMeters: 240,
        ),
      ],
    );
    final cache = RuralRouteCache();

    await cache.save(
      hospitals: [hospital],
      routes: [route],
      origin: const LatLng(12.0, 78.0),
    );
    final restored = await cache.load();

    expect(restored, isNotNull);
    expect(restored!.hospitals.single.oxygenStatus, HospitalReadiness.notReady);
    expect(restored.origin, const LatLng(12.0, 78.0));
    expect(restored.routes.single.points, route.points);
    expect(restored.routes.single.guidanceSteps.single.roadName, 'Rural road');
    expect(restored.routes.single.hospital.id, hospital.id);
    expect(restored.routes.single.source, 'offline_cache');
    expect(restored.routes.single.staticDurationMinutes, 18);
    expect(restored.routes.single.trafficDelayMinutes, 3);
  });

  test('rejects malformed saved route data', () async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString('pranadrive.rural-route-cache.v1', '{invalid');

    await expectLater(RuralRouteCache().load(), throwsFormatException);
  });
}
