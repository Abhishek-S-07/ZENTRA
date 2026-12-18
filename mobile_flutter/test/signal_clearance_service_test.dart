import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile_flutter/pranadrive/signal_clearance_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('posts the J1 request and polls until approved', () async {
    SharedPreferences.setMockInitialValues({});
    final approved = Completer<void>();
    final client = MockClient((request) async {
      if (request.method == 'POST') {
        expect(request.url.path, '/api/corridor/request');
        expect(jsonDecode(request.body), {
          'ambulance_id': 'TN-01-G-1084',
          'junction_id': 'J1',
          'hold_seconds': 60,
          'requested_by': 'PranaDrive-Driver',
        });
        return http.Response('{}', 202);
      }
      expect(request.url.path, '/api/state');
      approved.complete();
      return http.Response(
        jsonEncode({
          'corridor_request': {
            'status': 'APPROVED',
            'junction_id': 'J1',
            'hold_seconds': 60,
          },
        }),
        200,
      );
    });
    final service = SignalClearanceService(
      client: client,
      backendUrl: 'http://10.103.55.65:8000',
    );
    addTearDown(service.dispose);

    await service.request(ambulanceId: 'TN-01-G-1084');
    await approved.future.timeout(const Duration(seconds: 1));
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(service.state.value.phase, SignalClearancePhase.approved);
    expect(service.state.value.secondsLeft, 60);
  });

  test('queues failed requests for offline retry', () async {
    SharedPreferences.setMockInitialValues({});
    final client = MockClient(
      (_) async => throw const SocketException('offline'),
    );
    final service = SignalClearanceService(client: client);
    addTearDown(service.dispose);

    await service.request(ambulanceId: '108-TN01');
    final preferences = await SharedPreferences.getInstance();
    final queued = preferences
        .getKeys()
        .map((key) => preferences.getString(key))
        .whereType<String>()
        .map((value) => jsonDecode(value) as Map<String, dynamic>)
        .firstWhere((item) => item['junction_id'] == 'J1');
    expect(service.state.value.phase, SignalClearancePhase.offlineQueued);
    expect(queued['ambulance_id'], '108-TN01');
    expect(queued['hold_seconds'], 60);
    expect(queued['timestamp'], isA<String>());
  });
}
