import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

enum SignalClearancePhase { idle, waiting, approved, offlineQueued, expired }

class SignalClearanceState {
  const SignalClearanceState({
    this.phase = SignalClearancePhase.idle,
    this.secondsLeft = 0,
  });

  final SignalClearancePhase phase;
  final int secondsLeft;
}

class SignalClearanceService {
  SignalClearanceService({
    http.Client? client,
    this.backendUrl = defaultBackendUrl,
  }) : _client = client ?? http.Client(),
       _ownsClient = client == null;

  static const String defaultBackendUrl = 'http://10.103.55.65:8000';
  static const String _queueKey = 'pranadrive.signal-clearance.pending.v1';

  final String backendUrl;
  final http.Client _client;
  final bool _ownsClient;
  final ValueNotifier<SignalClearanceState> state = ValueNotifier(
    const SignalClearanceState(),
  );
  Timer? _pollTimer;
  Timer? _retryTimer;
  Timer? _countdownTimer;
  DateTime? _clearanceExpiresAt;
  Map<String, Object?>? _pending;
  bool _requestInProgress = false;
  bool _pollInProgress = false;
  bool _disposed = false;

  void start() {
    unawaited(_restoreQueue());
    _retryTimer ??= Timer.periodic(
      const Duration(seconds: 8),
      (_) => unawaited(_retryPending()),
    );
  }

  Future<void> request({
    required String ambulanceId,
    String junctionId = 'J1',
    int holdSeconds = 60,
    String requestedBy = 'PranaDrive-Driver',
  }) async {
    if (_pending != null) return;
    _countdownTimer?.cancel();
    _clearanceExpiresAt = null;
    _pending = {
      'timestamp': DateTime.now().toIso8601String(),
      'ambulance_id': ambulanceId,
      'junction_id': junctionId,
      'hold_seconds': holdSeconds,
      'requested_by': requestedBy,
      'submitted': false,
    };
    state.value = const SignalClearanceState(
      phase: SignalClearancePhase.waiting,
    );
    await _saveQueue();
    await _submitPending();
  }

  Future<void> retrySync() => _retryPending();

  Future<void> _restoreQueue() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      final encoded = preferences.getString(_queueKey);
      if (encoded == null || _disposed) return;
      final value = jsonDecode(encoded);
      if (value is! Map<String, dynamic>) return;
      _pending = Map<String, Object?>.from(value);
      state.value = const SignalClearanceState(
        phase: SignalClearancePhase.offlineQueued,
      );
      await _retryPending();
    } on Object {
      // An unreadable local queue must not prevent the drive screen opening.
    }
  }

  Future<void> _saveQueue() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      final pending = _pending;
      if (pending == null) {
        await preferences.remove(_queueKey);
      } else {
        await preferences.setString(_queueKey, jsonEncode(pending));
      }
    } on Object {
      // Continue operating if local storage is unavailable.
    }
  }

  Future<void> _retryPending() async {
    if (_disposed || _requestInProgress || _pollInProgress) return;
    final pending = _pending;
    if (pending == null) return;
    if (pending['submitted'] == true) {
      await _pollState();
    } else {
      await _submitPending();
    }
  }

  Future<void> _submitPending() async {
    final pending = _pending;
    if (pending == null || _requestInProgress || _disposed) return;
    _requestInProgress = true;
    try {
      final uri = Uri.parse('$backendUrl/api/corridor/request');
      final response = await _client
          .post(
            uri,
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({
              'ambulance_id': pending['ambulance_id'],
              'junction_id': pending['junction_id'],
              'hold_seconds': pending['hold_seconds'],
              'requested_by': pending['requested_by'],
            }),
          )
          .timeout(const Duration(seconds: 4));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw http.ClientException(
          'Clearance request returned ${response.statusCode}',
        );
      }
      pending['submitted'] = true;
      await _saveQueue();
      if (_disposed) return;
      state.value = const SignalClearanceState(
        phase: SignalClearancePhase.waiting,
      );
      _startPolling();
      unawaited(_pollState());
    } on Object {
      if (!_disposed) {
        state.value = const SignalClearanceState(
          phase: SignalClearancePhase.offlineQueued,
        );
      }
      await _saveQueue();
    } finally {
      _requestInProgress = false;
    }
  }

  void _startPolling() {
    _pollTimer ??= Timer.periodic(
      const Duration(milliseconds: 1750),
      (_) => unawaited(_pollState()),
    );
  }

  Future<void> _pollState() async {
    if (_pollInProgress || _disposed || _pending == null) return;
    _pollInProgress = true;
    try {
      final response = await _client
          .get(Uri.parse('$backendUrl/api/state'))
          .timeout(const Duration(seconds: 4));
      if (response.statusCode != 200) {
        throw http.ClientException(
          'State request returned ${response.statusCode}',
        );
      }
      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) return;
      final corridor = decoded['corridor_request'];
      if (corridor is! Map) {
        state.value = const SignalClearanceState(
          phase: SignalClearancePhase.waiting,
        );
        _startPolling();
        return;
      }
      final junction =
          '${corridor['junction_id'] ?? corridor['junctionId'] ?? ''}';
      final requestedJunction = '${_pending?['junction_id'] ?? 'J1'}';
      if (junction.isNotEmpty && junction != requestedJunction) return;
      final status = '${corridor['status'] ?? ''}'.toUpperCase();
      if (status == 'APPROVED') {
        final returnedSeconds =
            corridor['seconds_left'] ??
            corridor['secondsLeft'] ??
            corridor['remaining_seconds'];
        final holdSeconds =
            corridor['hold_seconds'] ??
            corridor['holdSeconds'] ??
            _pending?['hold_seconds'] ??
            60;
        final seconds = returnedSeconds is num
            ? returnedSeconds.toInt()
            : holdSeconds is num
            ? holdSeconds.toInt()
            : 60;
        _clearanceExpiresAt = DateTime.now().add(Duration(seconds: seconds));
        _pending = null;
        await _saveQueue();
        _pollTimer?.cancel();
        _pollTimer = null;
        state.value = SignalClearanceState(
          phase: SignalClearancePhase.approved,
          secondsLeft: seconds,
        );
        _startCountdown();
      } else {
        state.value = const SignalClearanceState(
          phase: SignalClearancePhase.waiting,
        );
        _startPolling();
      }
    } on Object {
      if (!_disposed && _pending != null) {
        final pending = _pending!;
        // The POST already succeeded, so recovery resumes polling without
        // issuing a duplicate clearance request.
        pending['submitted'] = true;
        state.value = const SignalClearanceState(
          phase: SignalClearancePhase.offlineQueued,
        );
        _pollTimer?.cancel();
        _pollTimer = null;
        await _saveQueue();
      }
    } finally {
      _pollInProgress = false;
    }
  }

  void _startCountdown() {
    _countdownTimer?.cancel();
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      final expiry = _clearanceExpiresAt;
      if (expiry == null || _disposed) return;
      final seconds = expiry.difference(DateTime.now()).inSeconds;
      if (seconds <= 0) {
        _countdownTimer?.cancel();
        _countdownTimer = null;
        _clearanceExpiresAt = null;
        state.value = const SignalClearanceState(
          phase: SignalClearancePhase.expired,
        );
      } else {
        state.value = SignalClearanceState(
          phase: SignalClearancePhase.approved,
          secondsLeft: seconds,
        );
      }
    });
  }

  void dispose() {
    _disposed = true;
    _pollTimer?.cancel();
    _retryTimer?.cancel();
    _countdownTimer?.cancel();
    state.dispose();
    if (_ownsClient) _client.close();
  }
}
