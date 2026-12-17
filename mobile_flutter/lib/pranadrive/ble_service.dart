import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:permission_handler/permission_handler.dart';

class SensorVitals {
  const SensorVitals({
    required this.heartRate,
    required this.oxygen,
    required this.fingerDetected,
    required this.triage,
    required this.paymentCard,
    this.sensorHardwareConnected = true,
  });

  final int heartRate;
  final int oxygen;
  final bool fingerDetected;
  final int? triage;
  final int? paymentCard;
  final bool sensorHardwareConnected;

  int get hr => heartRate;
  int get spo2 => oxygen;
  bool get fingerOn => fingerDetected;
  int? get scheme => paymentCard;
  bool get isSensorHardwareConnected => sensorHardwareConnected;

  factory SensorVitals.fromJson(Map<String, dynamic> json) {
    final hardwareValue = _optionalInt(json, 'hw');
    if (hardwareValue != null && hardwareValue != 0 && hardwareValue != 1) {
      throw const FormatException('Sensor value "hw" must be 0 or 1');
    }
    return SensorVitals(
      heartRate: _requiredInt(json, 'hr'),
      oxygen: _requiredInt(json, 'spo2'),
      fingerDetected: _requiredInt(json, 'f') == 1,
      triage: _optionalInt(json, 't'),
      paymentCard: _optionalInt(json, 's'),
      sensorHardwareConnected: hardwareValue != 0,
    );
  }
}

class NearbyBleDevice {
  const NearbyBleDevice({
    required this.device,
    required this.name,
    required this.id,
    required this.rssi,
    required this.matchesPranaDrive,
  });

  final BluetoothDevice device;
  final String name;
  final String id;
  final int rssi;
  final bool matchesPranaDrive;
}

class BleService {
  static const deviceName = 'PranaDrive-A1';
  static const serviceUuid = '4fafc201-1fb5-459e-8fcc-c5c9c331914b';
  static const vitalsUuid = 'beb5483e-36e1-4688-b7f5-ea07361b26a8';
  static const buzzerUuid = 'beb5483e-36e1-4688-b7f5-ea07361b26a9';

  final StreamController<SensorVitals> _vitalsController =
      StreamController<SensorVitals>.broadcast();
  final StreamController<bool> _connectionController =
      StreamController<bool>.broadcast();

  BluetoothDevice? _device;
  BluetoothCharacteristic? _buzzer;
  StreamSubscription<List<int>>? _vitalsSubscription;
  StreamSubscription<BluetoothConnectionState>? _connectionSubscription;
  String _pendingJson = '';
  bool _connected = false;
  SensorVitals? _latestVitals;
  Completer<void>? _scanStopSignal;

  Stream<SensorVitals> get vitals => _vitalsController.stream;
  Stream<bool> get connectionChanges => _connectionController.stream;
  bool get isConnected => _connected;
  bool get isSupported => !kIsWeb;
  SensorVitals? get latestVitals => _latestVitals;

  Future<List<NearbyBleDevice>> scanNearbyDevices({
    Duration duration = const Duration(seconds: 7),
  }) async {
    if (kIsWeb) {
      throw UnsupportedError('Bluetooth works on Android phone');
    }
    if (!await FlutterBluePlus.isSupported) {
      throw UnsupportedError('Bluetooth is not supported on this device');
    }
    await _requestPermissions();
    await _stopScanIfNeeded();

    final stopSignal = Completer<void>();
    _scanStopSignal = stopSignal;
    final found = <String, NearbyBleDevice>{};
    Object? scanError;
    StackTrace? scanStackTrace;
    final resultsSubscription = FlutterBluePlus.scanResults.listen(
      (results) {
        for (final result in results) {
          final device = result.device;
          final advertisedName = device.advName;
          final name = advertisedName.isNotEmpty
              ? advertisedName
              : device.platformName.isNotEmpty
              ? device.platformName
              : 'Unknown device';
          final matchesService = result.advertisementData.serviceUuids.any(
            (uuid) => uuid == Guid(serviceUuid),
          );
          final entry = NearbyBleDevice(
            device: device,
            name: name,
            id: device.remoteId.str,
            rssi: result.rssi,
            matchesPranaDrive: name == deviceName || matchesService,
          );
          final previous = found[entry.id];
          if (previous == null || entry.rssi > previous.rssi) {
            found[entry.id] = entry;
          }
        }
      },
      onError: (Object error, StackTrace stackTrace) {
        scanError = error;
        scanStackTrace = stackTrace;
      },
    );

    try {
      await FlutterBluePlus.startScan(
        timeout: duration,
        androidUsesFineLocation: true,
        webOptionalServices: [Guid(serviceUuid)],
      );
      await Future.any([Future<void>.delayed(duration), stopSignal.future]);
      if (scanError != null) {
        Error.throwWithStackTrace(
          scanError!,
          scanStackTrace ?? StackTrace.current,
        );
      }
    } finally {
      await _stopScanIfNeeded();
      await resultsSubscription.cancel();
      if (identical(_scanStopSignal, stopSignal)) _scanStopSignal = null;
    }

    final devices = found.values.toList()
      ..sort((first, second) {
        if (first.matchesPranaDrive != second.matchesPranaDrive) {
          return first.matchesPranaDrive ? -1 : 1;
        }
        return second.rssi.compareTo(first.rssi);
      });
    return devices;
  }

  Future<void> stopScan() async {
    await _stopScanIfNeeded();
    final stopSignal = _scanStopSignal;
    if (stopSignal != null && !stopSignal.isCompleted) {
      stopSignal.complete();
    }
  }

  Future<void> connect(BluetoothDevice device) async {
    if (kIsWeb) {
      throw UnsupportedError('Bluetooth works on Android phone');
    }
    if (!await FlutterBluePlus.isSupported) {
      throw UnsupportedError('Bluetooth is not supported on this device');
    }
    if (_connected) return;
    if (_device != null) await disconnect();

    await _requestPermissions();

    try {
      _device = device;
      await device.connect(
        license: License.nonprofit,
        timeout: const Duration(seconds: 20),
      );
      _connectionSubscription = device.connectionState.listen((state) {
        _setConnected(state == BluetoothConnectionState.connected);
      });

      final services = await device.discoverServices();
      final service = services.firstWhere(
        (item) => item.uuid == Guid(serviceUuid),
        orElse: () => throw StateError('Sensor service was not found'),
      );
      final vitalsCharacteristic = service.characteristics.firstWhere(
        (item) => item.uuid == Guid(vitalsUuid),
        orElse: () => throw StateError('Sensor readings were not found'),
      );
      _buzzer = service.characteristics.firstWhere(
        (item) => item.uuid == Guid(buzzerUuid),
        orElse: () => throw StateError('Sensor buzzer was not found'),
      );

      _vitalsSubscription = vitalsCharacteristic.onValueReceived.listen(
        _readNotification,
        onError: _vitalsController.addError,
      );
      await vitalsCharacteristic.setNotifyValue(true);
      _setConnected(true);
    } on Object {
      await disconnect();
      rethrow;
    }
  }

  Future<void> disconnect() async {
    await _vitalsSubscription?.cancel();
    _vitalsSubscription = null;
    await _connectionSubscription?.cancel();
    _connectionSubscription = null;
    final device = _device;
    _device = null;
    _buzzer = null;
    _pendingJson = '';
    if (device != null && device.isConnected) await device.disconnect();
    _setConnected(false);
  }

  Future<void> triggerBuzzer() async {
    final buzzer = _buzzer;
    if (!_connected || buzzer == null) {
      throw StateError('Connect the sensor before testing the buzzer');
    }
    await buzzer.write(const [1]);
  }

  Future<void> dispose() async {
    await disconnect();
    await _vitalsController.close();
    await _connectionController.close();
  }

  Future<void> _requestPermissions() async {
    final permissions = defaultTargetPlatform == TargetPlatform.android
        ? <Permission>[
            Permission.bluetoothScan,
            Permission.bluetoothConnect,
            Permission.locationWhenInUse,
          ]
        : defaultTargetPlatform == TargetPlatform.iOS ||
              defaultTargetPlatform == TargetPlatform.macOS
        ? <Permission>[Permission.bluetooth]
        : const <Permission>[];
    final results = await permissions.request();
    if (results.values.any((status) => !status.isGranted)) {
      throw StateError('Bluetooth permissions were not granted');
    }
  }

  Future<void> _stopScanIfNeeded() async {
    if (FlutterBluePlus.isScanningNow) await FlutterBluePlus.stopScan();
  }

  void _readNotification(List<int> bytes) {
    _pendingJson += utf8.decode(bytes, allowMalformed: true);
    while (true) {
      final end = _completeObjectEnd(_pendingJson);
      if (end == null) return;
      final payload = _pendingJson.substring(0, end);
      _pendingJson = _pendingJson.substring(end).trimLeft();
      try {
        final value = jsonDecode(payload);
        if (value is! Map<String, dynamic>) {
          throw const FormatException('Sensor message must be a JSON object');
        }
        final vitals = SensorVitals.fromJson(value);
        _latestVitals = vitals;
        _vitalsController.add(vitals);
      } on FormatException catch (error, stackTrace) {
        _vitalsController.addError(error, stackTrace);
        _pendingJson = '';
        return;
      } on StateError catch (error, stackTrace) {
        _vitalsController.addError(error, stackTrace);
        _pendingJson = '';
        return;
      }
    }
  }

  int? _completeObjectEnd(String value) {
    var depth = 0;
    var inString = false;
    var escaped = false;
    for (var index = 0; index < value.length; index++) {
      final character = value[index];
      if (inString) {
        if (escaped) {
          escaped = false;
        } else if (character == r'\') {
          escaped = true;
        } else if (character == '"') {
          inString = false;
        }
        continue;
      }
      if (character == '"') {
        inString = true;
      } else if (character == '{') {
        depth++;
      } else if (character == '}') {
        depth--;
        if (depth == 0) return index + 1;
      }
    }
    return null;
  }

  void _setConnected(bool value) {
    if (_connected == value) return;
    _connected = value;
    _connectionController.add(value);
  }
}

int _requiredInt(Map<String, dynamic> json, String key) {
  final value = _parseSensorInt(json[key]);
  if (value == null) {
    throw FormatException('Sensor value "$key" is missing or invalid');
  }
  return value;
}

int? _optionalInt(Map<String, dynamic> json, String key) {
  final rawValue = json[key];
  if (rawValue == null) {
    return null;
  }
  final value = _parseSensorInt(rawValue);
  if (value == null) throw FormatException('Sensor value "$key" is invalid');
  return value;
}

int? _parseSensorInt(Object? value) {
  final numericValue = switch (value) {
    num number => number,
    String text => num.tryParse(text.trim()),
    _ => null,
  };
  if (numericValue == null || !numericValue.isFinite) return null;
  return numericValue.round();
}
