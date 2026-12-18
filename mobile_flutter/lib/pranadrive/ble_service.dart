import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

class BluetoothPoweredOffException implements Exception {
  @override
  String toString() => 'Bluetooth is turned off.';
}

class BluetoothLocationServicesDisabledException implements Exception {
  @override
  String toString() => 'Location services are disabled.';
}

class BluetoothPermissionDeniedException implements Exception {
  const BluetoothPermissionDeniedException({this.permanentlyDenied = false});

  final bool permanentlyDenied;

  @override
  String toString() => permanentlyDenied
      ? 'Bluetooth or Location permission is permanently denied.'
      : 'Bluetooth and Location permissions were denied.';
}

class BleScanDiagnostics {
  const BleScanDiagnostics({
    required this.adapterState,
    required this.locationServicesEnabled,
    required this.bluetoothScanPermission,
    required this.bluetoothConnectPermission,
    required this.locationPermission,
  });

  final BluetoothAdapterState adapterState;
  final bool? locationServicesEnabled;
  final String bluetoothScanPermission;
  final String bluetoothConnectPermission;
  final String locationPermission;
}

class SensorVitals {
  const SensorVitals({
    required this.heartRate,
    required this.oxygen,
    required this.fingerDetected,
    required this.triage,
    required this.paymentCard,
    this.sensorHardwareConnected = true,
    this.sensorConnected = true,
    this.perfusion,
    this.latitude,
    this.longitude,
  });

  final int heartRate;
  final int oxygen;
  final bool fingerDetected;
  final int? triage;
  final int? paymentCard;
  final bool sensorHardwareConnected;
  final bool sensorConnected;
  final double? perfusion;
  final double? latitude;
  final double? longitude;

  int get hr => heartRate;
  int get spo2 => oxygen;
  bool get fingerOn => fingerDetected;
  int? get scheme => paymentCard;
  bool get isSensorHardwareConnected => sensorHardwareConnected;

  factory SensorVitals.fromJson(Map<String, dynamic> json) {
    final hardwareValue = _optionalInt(json, 'hw');
    final heartRate = _requiredInt(json, 'hr');
    final oxygen = _requiredInt(json, 'spo2');
    final legacyFinger = _optionalInt(json, 'f');
    return SensorVitals(
      heartRate: heartRate,
      oxygen: oxygen,
      fingerDetected: legacyFinger == null
          ? _optionalBool(json['fingerPresent']) ??
                (heartRate > 0 || oxygen > 0)
          : legacyFinger == 1,
      triage: _optionalInt(json, 'triage') ?? _optionalInt(json, 't'),
      paymentCard: _optionalInt(json, 's'),
      sensorHardwareConnected: hardwareValue != 0,
      sensorConnected: true,
      perfusion: _optionalDouble(json['perfusion']),
      latitude: _optionalDouble(json['lat']),
      longitude: _optionalDouble(json['lon']),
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
    this.isKnownDevice = false,
    this.isExactName = false,
    this.advertisesService = false,
  });

  final BluetoothDevice device;
  final String name;
  final String id;
  final int? rssi;
  final bool matchesPranaDrive;
  final bool isKnownDevice;
  final bool isExactName;
  final bool advertisesService;
}

class BleService {
  static const deviceName = 'PranaDrive-A1';
  static const serviceUuid = '4fafc201-1fb5-459e-8fcc-c5c9c331914b';
  static const vitalsUuid = 'beb5483e-36e1-4688-b7f5-ea07361b26a8';
  static const buzzerUuid = 'beb5483e-36e1-4688-b7f5-ea07361b26a9';
  static const _knownSensorIdsKey = 'pranadrive.ble.sensor_remote_ids.v1';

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
  final Set<String> _knownSensorRemoteIds = {};
  final Map<String, String> _knownSensorNames = {};

  Stream<SensorVitals> get vitals => _vitalsController.stream;
  Stream<bool> get connectionChanges => _connectionController.stream;
  Stream<List<NearbyBleDevice>> get scanResults =>
      FlutterBluePlus.onScanResults.map(_nearbyDevicesFromResults);
  Stream<bool> get isScanning => FlutterBluePlus.isScanning;
  Stream<BluetoothAdapterState> get adapterStates => kIsWeb
      ? Stream.value(BluetoothAdapterState.unavailable)
      : FlutterBluePlus.adapterState;
  bool get isConnected => _connected;
  String? get connectedDeviceId => _device?.remoteId.str;
  bool get isSupported => !kIsWeb;
  SensorVitals? get latestVitals => _latestVitals;

  Future<void> requestBluetoothPermissions() async {
    if (kIsWeb) {
      throw UnsupportedError('Bluetooth works on Android phone');
    }
    if (!await FlutterBluePlus.isSupported) {
      throw UnsupportedError('Bluetooth is not supported on this device');
    }

    if (defaultTargetPlatform == TargetPlatform.android) {
      final results = await <Permission>[
        Permission.bluetoothScan,
        Permission.bluetoothConnect,
        Permission.locationWhenInUse,
      ].request();
      final deniedStatuses = results.values
          .where((status) => !status.isGranted)
          .toList();
      if (deniedStatuses.isNotEmpty) {
        throw BluetoothPermissionDeniedException(
          permanentlyDenied: deniedStatuses.any(
            (status) => status.isPermanentlyDenied || status.isRestricted,
          ),
        );
      }
    } else if (defaultTargetPlatform == TargetPlatform.iOS ||
        defaultTargetPlatform == TargetPlatform.macOS) {
      final status = await Permission.bluetooth.request();
      if (!status.isGranted) {
        throw BluetoothPermissionDeniedException(
          permanentlyDenied: status.isPermanentlyDenied || status.isRestricted,
        );
      }
    }
  }

  Future<void> startScan({
    bool requestPermissions = true,
    ValueChanged<BleScanDiagnostics>? onDiagnostics,
  }) async {
    await _loadKnownSensorIds();
    if (requestPermissions) {
      await requestBluetoothPermissions();
    }
    final diagnostics = await readScanDiagnostics();
    onDiagnostics?.call(diagnostics);

    if (defaultTargetPlatform == TargetPlatform.android &&
        diagnostics.locationServicesEnabled == false) {
      throw BluetoothLocationServicesDisabledException();
    }

    await _ensureAdapterOn(await _readAdapterState());
    await FlutterBluePlus.stopScan();
    await FlutterBluePlus.startScan(
      timeout: const Duration(seconds: 12),
      androidScanMode: AndroidScanMode.lowLatency,
    );
  }

  Future<void> stopScan() => FlutterBluePlus.stopScan();

  Future<void> turnOnBluetooth() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    await FlutterBluePlus.turnOn();
  }

  Future<void> connect(
    BluetoothDevice device, {
    Duration timeout = const Duration(seconds: 12),
  }) async {
    await _ensureConnectReady();
    if (_connected && _device?.remoteId == device.remoteId) return;
    if (_device != null) await disconnect();

    try {
      _device = device;
      await FlutterBluePlus.stopScan();
      await device.connect(license: License.nonprofit, timeout: timeout);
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
      BluetoothCharacteristic? buzzerCharacteristic;
      for (final characteristic in service.characteristics) {
        if (characteristic.uuid == Guid(buzzerUuid)) {
          buzzerCharacteristic = characteristic;
          break;
        }
      }
      _buzzer = buzzerCharacteristic;

      _vitalsSubscription = vitalsCharacteristic.onValueReceived.listen(
        _readNotification,
        onError: _vitalsController.addError,
      );
      await vitalsCharacteristic.setNotifyValue(true);
      if (vitalsCharacteristic.properties.read) {
        try {
          final initialBytes = await vitalsCharacteristic.read();
          if (initialBytes.isNotEmpty) {
            _readNotification(initialBytes);
          }
        } on Object catch (error, stackTrace) {
          _vitalsController.addError(error, stackTrace);
        }
      }
      if (_isPranaDriveDevice(device)) {
        await _rememberSensorRemoteId(device.remoteId.str);
      }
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
    _latestVitals = null;
    _pendingJson = '';
    if (device != null && device.isConnected) await device.disconnect();
    _setConnected(false);
  }

  Future<void> triggerBuzzer() async {
    final buzzer = _buzzer;
    if (!_connected || buzzer == null) {
      throw StateError('Connect the sensor before testing the buzzer');
    }
    final withoutResponse =
        !buzzer.properties.write && buzzer.properties.writeWithoutResponse;
    await buzzer.write(const [1], withoutResponse: withoutResponse);
  }

  Future<bool> tryTriggerBuzzer() async {
    if (!_connected || _buzzer == null) return false;
    try {
      await triggerBuzzer();
      await Future<void>.delayed(const Duration(milliseconds: 140));
      final buzzer = _buzzer;
      if (_connected && buzzer != null) {
        final withoutResponse =
            !buzzer.properties.write && buzzer.properties.writeWithoutResponse;
        await buzzer.write(const [0], withoutResponse: withoutResponse);
      }
      return true;
    } on Object {
      // Signal clearance must remain usable even when the optional buzzer fails.
      return false;
    }
  }

  Future<void> dispose() async {
    await disconnect();
    await _vitalsController.close();
    await _connectionController.close();
  }

  Future<void> _ensureConnectReady() async {
    if (kIsWeb) {
      throw UnsupportedError('Bluetooth works on Android phone');
    }
    if (!await FlutterBluePlus.isSupported) {
      throw UnsupportedError('Bluetooth is not supported on this device');
    }

    if (defaultTargetPlatform == TargetPlatform.android) {
      final connectStatus = await Permission.bluetoothConnect.request();
      if (!connectStatus.isGranted) {
        throw BluetoothPermissionDeniedException(
          permanentlyDenied:
              connectStatus.isPermanentlyDenied || connectStatus.isRestricted,
        );
      }
    } else if (defaultTargetPlatform == TargetPlatform.iOS ||
        defaultTargetPlatform == TargetPlatform.macOS) {
      final status = await Permission.bluetooth.request();
      if (!status.isGranted) {
        throw BluetoothPermissionDeniedException(
          permanentlyDenied: status.isPermanentlyDenied || status.isRestricted,
        );
      }
    }

    await _ensureAdapterOn(await _readAdapterState());
  }

  Future<BluetoothAdapterState> _readAdapterState() async {
    try {
      return await FlutterBluePlus.adapterState
          .firstWhere((state) => state != BluetoothAdapterState.unknown)
          .timeout(const Duration(seconds: 3));
    } on TimeoutException {
      return FlutterBluePlus.adapterStateNow;
    }
  }

  Future<void> _ensureAdapterOn(BluetoothAdapterState adapterState) async {
    if (adapterState == BluetoothAdapterState.unauthorized) {
      throw const BluetoothPermissionDeniedException(permanentlyDenied: true);
    }
    if (adapterState == BluetoothAdapterState.turningOn) {
      try {
        await FlutterBluePlus.adapterState
            .firstWhere((state) => state == BluetoothAdapterState.on)
            .timeout(const Duration(seconds: 8));
      } on TimeoutException {
        throw BluetoothPoweredOffException();
      }
    } else if (adapterState != BluetoothAdapterState.on) {
      throw BluetoothPoweredOffException();
    }
  }

  Future<BleScanDiagnostics> readScanDiagnostics() async {
    final adapterState = FlutterBluePlus.adapterStateNow;
    if (defaultTargetPlatform != TargetPlatform.android) {
      return BleScanDiagnostics(
        adapterState: adapterState,
        locationServicesEnabled: null,
        bluetoothScanPermission: 'not applicable',
        bluetoothConnectPermission: 'not applicable',
        locationPermission: 'not applicable',
      );
    }

    final scanPermission = await Permission.bluetoothScan.status;
    final connectPermission = await Permission.bluetoothConnect.status;
    final locationPermission = await Permission.locationWhenInUse.status;
    final locationServicesEnabled =
        (await Permission.location.serviceStatus).isEnabled;
    return BleScanDiagnostics(
      adapterState: adapterState,
      locationServicesEnabled: locationServicesEnabled,
      bluetoothScanPermission: _permissionName(scanPermission),
      bluetoothConnectPermission: _permissionName(connectPermission),
      locationPermission: _permissionName(locationPermission),
    );
  }

  Future<List<NearbyBleDevice>> knownDevices() async {
    final devices = <String, NearbyBleDevice>{};
    void addDevice(BluetoothDevice device) {
      final id = device.remoteId.str;
      final adv = device.advName.trim();
      final platform = device.platformName.trim();
      final name = adv == deviceName
          ? deviceName
          : platform.isNotEmpty
          ? platform
          : adv.isNotEmpty
          ? adv
          : 'Unnamed ($id)';
      devices[id] = NearbyBleDevice(
        device: device,
        name:
            _knownSensorNames[id] ??
            (_knownSensorRemoteIds.contains(id) ? deviceName : name),
        id: id,
        rssi: null,
        matchesPranaDrive:
            adv == deviceName ||
            platform == deviceName ||
            _knownSensorRemoteIds.contains(id),
        isKnownDevice: true,
        isExactName: adv == deviceName || platform == deviceName,
      );
    }

    for (final device in FlutterBluePlus.connectedDevices) {
      addDevice(device);
    }
    final systemDevices = await FlutterBluePlus.systemDevices(
      defaultTargetPlatform == TargetPlatform.android
          ? const []
          : [Guid(serviceUuid), Guid('1800')],
    );
    for (final device in systemDevices) {
      addDevice(device);
    }

    return devices.values.toList()..sort(_compareDevices);
  }

  List<NearbyBleDevice> _nearbyDevicesFromResults(List<ScanResult> results) {
    final devices = <String, NearbyBleDevice>{};
    for (final result in results) {
      final device = result.device;
      final advName = result.advertisementData.advName.trim().isNotEmpty
          ? result.advertisementData.advName.trim()
          : device.advName.trim();
      final platformName = device.platformName.trim();
      final name = advName == deviceName
          ? deviceName
          : platformName.isNotEmpty
          ? platformName
          : advName.isNotEmpty
          ? advName
          : 'Unnamed (${device.remoteId.str})';
      final matchesService = result.advertisementData.serviceUuids.any(
        (uuid) => uuid == Guid(serviceUuid),
      );
      final isExactName = advName == deviceName || platformName == deviceName;
      final isKnownSensor = _knownSensorRemoteIds.contains(device.remoteId.str);
      if (isExactName || matchesService) {
        _knownSensorRemoteIds.add(device.remoteId.str);
        if (advName == deviceName || platformName == deviceName) {
          _knownSensorNames[device.remoteId.str] = deviceName;
        }
        unawaited(_persistKnownSensorIds());
      }
      final entry = NearbyBleDevice(
        device: device,
        name:
            _knownSensorNames[device.remoteId.str] ??
            (isKnownSensor && (name.startsWith('Unnamed') || name.isEmpty)
                ? deviceName
                : name),
        id: device.remoteId.str,
        rssi: result.rssi,
        matchesPranaDrive: isExactName || matchesService || isKnownSensor,
        isKnownDevice: isKnownSensor,
        isExactName: isExactName,
        advertisesService: matchesService,
      );
      final previous = devices[entry.id];
      if (previous == null ||
          (entry.rssi ?? -1000) > (previous.rssi ?? -1000)) {
        devices[entry.id] = previous == null
            ? entry
            : NearbyBleDevice(
                device: entry.device,
                name: previous.matchesPranaDrive && !entry.matchesPranaDrive
                    ? previous.name
                    : entry.name,
                id: entry.id,
                rssi: entry.rssi,
                matchesPranaDrive:
                    previous.matchesPranaDrive || entry.matchesPranaDrive,
                isKnownDevice: previous.isKnownDevice || entry.isKnownDevice,
                isExactName: previous.isExactName || entry.isExactName,
                advertisesService:
                    previous.advertisesService || entry.advertisesService,
              );
      }
    }

    return devices.values.toList()..sort(_compareDevices);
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

  bool _isPranaDriveDevice(BluetoothDevice device) =>
      device.advName.trim() == deviceName ||
      device.platformName.trim() == deviceName ||
      _knownSensorRemoteIds.contains(device.remoteId.str);

  Future<void> _loadKnownSensorIds() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      _knownSensorRemoteIds.addAll(
        preferences.getStringList(_knownSensorIdsKey) ?? const <String>[],
      );
    } on Object {
      // BLE scanning remains available when local persistence is unavailable.
    }
  }

  Future<void> _rememberSensorRemoteId(String remoteId) async {
    if (remoteId.trim().isEmpty) return;
    _knownSensorRemoteIds.add(remoteId);
    _knownSensorNames[remoteId] = deviceName;
    await _persistKnownSensorIds();
  }

  Future<void> _persistKnownSensorIds() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      await preferences.setStringList(
        _knownSensorIdsKey,
        _knownSensorRemoteIds.toList(growable: false),
      );
    } on Object {
      // Keep discovery usable even if persisting a known sensor ID fails.
    }
  }
}

int _compareDevices(NearbyBleDevice first, NearbyBleDevice second) {
  final firstExact = first.isExactName || first.name == BleService.deviceName;
  final secondExact =
      second.isExactName || second.name == BleService.deviceName;
  if (firstExact != secondExact) return firstExact ? -1 : 1;
  final firstPairedSensor = first.isKnownDevice && first.matchesPranaDrive;
  final secondPairedSensor = second.isKnownDevice && second.matchesPranaDrive;
  if (firstPairedSensor != secondPairedSensor) {
    return firstPairedSensor ? -1 : 1;
  }
  if (first.advertisesService != second.advertisesService) {
    return first.advertisesService ? -1 : 1;
  }
  if (first.matchesPranaDrive != second.matchesPranaDrive) {
    return first.matchesPranaDrive ? -1 : 1;
  }
  return (second.rssi ?? -1000).compareTo(first.rssi ?? -1000);
}

String _permissionName(PermissionStatus status) =>
    status.toString().split('.').last;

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
    bool flag => flag ? 1 : 0,
    num number => number,
    String text => num.tryParse(text.trim()),
    _ => null,
  };
  if (numericValue == null || !numericValue.isFinite) return null;
  return numericValue.round();
}

bool? _optionalBool(Object? value) => switch (value) {
  bool flag => flag,
  num number when number == 0 => false,
  num number when number == 1 => true,
  String text when text.trim().toLowerCase() == 'true' => true,
  String text when text.trim().toLowerCase() == 'false' => false,
  String text when num.tryParse(text.trim()) == 0 => false,
  String text when num.tryParse(text.trim()) == 1 => true,
  null => null,
  _ => throw const FormatException('Sensor value "fingerPresent" is invalid'),
};

double? _optionalDouble(Object? value) {
  if (value == null) return null;
  final parsed = switch (value) {
    num number => number.toDouble(),
    String text => double.tryParse(text.trim()),
    _ => null,
  };
  if (parsed == null || !parsed.isFinite) {
    throw const FormatException('Sensor numeric value is invalid');
  }
  return parsed;
}
