import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile_flutter/pranadrive/pranagrid_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('posts road-blocked report to its configured endpoint', () async {
    SharedPreferences.setMockInitialValues({});
    final client = MockClient((request) async {
      expect(request.method, 'POST');
      expect(request.url.path, '/api/road-blocked');
      expect(jsonDecode(request.body), {
        'ambulance_id': '108-TN01',
        'reason': 'road_blocked',
      });
      return http.Response('{}', 200);
    });
    final service = PranaGridService(
      client: client,
      backendUrl: 'http://10.103.55.65:8000',
    );
    addTearDown(service.dispose);

    final state = await service.sendRoadBlockedReport({
      'ambulance_id': '108-TN01',
      'reason': 'road_blocked',
    });

    expect(state.status, PranaGridDeliveryStatus.roadBlockedSent);
    expect(state.pendingCount, 0);
  });

  test('queues road-blocked report when PranaGrid is unreachable', () async {
    SharedPreferences.setMockInitialValues({});
    final client = MockClient(
      (_) async => throw const SocketException('offline'),
    );
    final service = PranaGridService(client: client);
    addTearDown(service.dispose);

    final state = await service.sendRoadBlockedReport({
      'ambulance_id': '108-TN01',
      'reason': 'road_blocked',
    });

    expect(state.status, PranaGridDeliveryStatus.roadBlockedQueued);
    expect(state.pendingCount, 1);
    final preferences = await SharedPreferences.getInstance();
    final queue = preferences.getString('pranadrive.pranagrid.alert-queue.v1');
    expect(queue, isNotNull);
    expect(jsonDecode(queue!).single['path'], '/api/road-blocked');
  });
}
