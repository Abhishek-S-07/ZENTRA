import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:http/http.dart' as http;
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:mobile_flutter/pranadrive/ble_service.dart';
import 'package:mobile_flutter/pranadrive/emergency_condition.dart';
import 'package:mobile_flutter/pranadrive/patient_qr_payload.dart';
import 'package:mobile_flutter/pranadrive/patient_qr_scanner.dart';
import 'package:mobile_flutter/pranadrive/pranagrid_service.dart';
import 'package:mobile_flutter/pranadrive/pranadrive_theme.dart';
import 'package:mobile_flutter/pranadrive/rural_cache.dart';
import 'package:mobile_flutter/pranadrive/route_engine.dart';
import 'package:mobile_flutter/pranadrive/signal_clearance_service.dart';
import 'package:mobile_flutter/pranadrive/gemini_route_agent.dart';
import 'package:mobile_flutter/pranadrive/translations.dart';
import 'package:mobile_flutter/pranadrive/voice_assistant_service.dart';
import 'package:permission_handler/permission_handler.dart';

const _background = PranaDriveTheme.background;
const _card = PranaDriveTheme.surface;
const _teal = PranaDriveTheme.brandBright;
const _green = PranaDriveTheme.green;
const _greenTint = PranaDriveTheme.greenSurface;
const _amber = PranaDriveTheme.amber;
const _amberTint = PranaDriveTheme.amberSurface;
const _red = PranaDriveTheme.red;
const _redTint = PranaDriveTheme.redSurface;
const _ink = PranaDriveTheme.text;
const _muted = PranaDriveTheme.mutedText;
const _border = PranaDriveTheme.border;
const _demoPatientQrPayload =
    '{"patient_id":"DEMO-1042","full_name":"Demo Patient",'
    '"age":35,"blood_group":"O+","scheme":"Govt Card",'
    '"eligible_schemes":["Govt Card"],"applied_schemes":[]}';
const _pranaCareApiUrl = String.fromEnvironment('PRANACARE_API_URL');

class _BleDevicePickerSheet extends StatefulWidget {
  const _BleDevicePickerSheet({
    required this.service,
    required this.title,
    required this.checkingLabel,
    required this.scanningLabel,
    required this.noDevicesLabel,
    required this.closeLabel,
    required this.connectLabel,
    required this.settingsLabel,
    required this.errorMessage,
    required this.onError,
    required this.onOpenSettings,
    required this.pranaDriveLabel,
    required this.recommendedSensorLabel,
    required this.connectRecommendedLabel,
    required this.connectingRecommendedLabel,
    required this.deviceIdLabel,
    required this.signalStrengthLabel,
    required this.scanFailedLabel,
    required this.adapterLabel,
    required this.locationServiceLabel,
    required this.scanStateLabel,
    required this.scanningNowLabel,
    required this.scanIdleLabel,
    required this.enabledLabel,
    required this.disabledLabel,
    required this.turnOnBluetoothLabel,
    required this.retryScanLabel,
    required this.scanPermissionLabel,
    required this.connectPermissionLabel,
    required this.locationPermissionLabel,
    required this.turnOnLocationLabel,
    required this.knownDevicesLabel,
    required this.rssiUnavailableLabel,
    required this.onOpenLocationSettings,
  });

  final BleService service;
  final String title;
  final String checkingLabel;
  final String scanningLabel;
  final String noDevicesLabel;
  final String closeLabel;
  final String connectLabel;
  final String settingsLabel;
  final String Function(Object error) errorMessage;
  final ValueChanged<String> onError;
  final Future<void> Function() onOpenSettings;
  final String pranaDriveLabel;
  final String recommendedSensorLabel;
  final String connectRecommendedLabel;
  final String connectingRecommendedLabel;
  final String deviceIdLabel;
  final String signalStrengthLabel;
  final String scanFailedLabel;
  final String adapterLabel;
  final String locationServiceLabel;
  final String scanStateLabel;
  final String scanningNowLabel;
  final String scanIdleLabel;
  final String enabledLabel;
  final String disabledLabel;
  final String turnOnBluetoothLabel;
  final String retryScanLabel;
  final String scanPermissionLabel;
  final String connectPermissionLabel;
  final String locationPermissionLabel;
  final String turnOnLocationLabel;
  final String knownDevicesLabel;
  final String rssiUnavailableLabel;
  final Future<void> Function() onOpenLocationSettings;

  @override
  State<_BleDevicePickerSheet> createState() => _BleDevicePickerSheetState();
}

class _BleDevicePickerSheetState extends State<_BleDevicePickerSheet>
    with WidgetsBindingObserver {
  StreamSubscription<List<NearbyBleDevice>>? _resultsSubscription;
  StreamSubscription<bool>? _scanningSubscription;
  StreamSubscription<BluetoothAdapterState>? _adapterSubscription;
  List<NearbyBleDevice> _devices = const [];
  List<NearbyBleDevice> _knownDevices = const [];
  BleScanDiagnostics? _diagnostics;
  String? _errorText;
  String? _knownDevicesError;
  String? _connectingDeviceId;
  bool _isScanning = false;
  bool _isPreparing = false;
  bool _showSettings = false;
  bool _showLocationSettings = false;
  bool _showTurnOnBluetooth = false;
  bool _permissionDialogShown = false;
  bool _waitingForSettings = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _isScanning = FlutterBluePlus.isScanningNow;
    _resultsSubscription = widget.service.scanResults.listen(
      _onScanResults,
      onError: _onScanError,
    );
    _scanningSubscription = widget.service.isScanning.listen((scanning) {
      if (mounted) setState(() => _isScanning = scanning);
    }, onError: _onScanError);
    _adapterSubscription = widget.service.adapterStates.listen((adapterState) {
      if (!mounted) return;
      final previous = _diagnostics;
      if (previous != null && previous.adapterState != adapterState) {
        setState(() {
          _diagnostics = BleScanDiagnostics(
            adapterState: adapterState,
            locationServicesEnabled: previous.locationServicesEnabled,
            bluetoothScanPermission: previous.bluetoothScanPermission,
            bluetoothConnectPermission: previous.bluetoothConnectPermission,
            locationPermission: previous.locationPermission,
          );
        });
      }
      if (_showTurnOnBluetooth && adapterState == BluetoothAdapterState.on) {
        unawaited(_startScan());
      }
    }, onError: _onScanError);
    unawaited(_startScan());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        mounted &&
        _connectingDeviceId == null &&
        (_waitingForSettings ||
            _showTurnOnBluetooth ||
            _showLocationSettings ||
            _showSettings)) {
      _waitingForSettings = false;
      unawaited(_startScan());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_resultsSubscription?.cancel());
    unawaited(_scanningSubscription?.cancel());
    unawaited(_adapterSubscription?.cancel());
    unawaited(_stopScanOnDispose());
    super.dispose();
  }

  Future<void> _stopScanOnDispose() async {
    try {
      if (FlutterBluePlus.isScanningNow) await widget.service.stopScan();
    } on Object catch (error, stackTrace) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          context: ErrorDescription('while stopping the Bluetooth scan'),
        ),
      );
    }
  }

  void _onScanResults(List<NearbyBleDevice> devices) {
    if (mounted) setState(() => _devices = devices);
  }

  Future<void> _loadKnownDevices() async {
    try {
      final devices = await widget.service.knownDevices();
      if (mounted) {
        setState(() {
          _knownDevices = devices;
          _knownDevicesError = null;
        });
      }
    } on Object catch (error, stackTrace) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          context: ErrorDescription('while loading known Bluetooth devices'),
        ),
      );
      if (!mounted) return;
      setState(() {
        _knownDevicesError = '$error';
        _errorText = '$error';
      });
      widget.onError('${widget.scanFailedLabel}\n$error');
    }
  }

  void _onScanError(Object error, StackTrace stackTrace) {
    if (!mounted) return;
    final message =
        error is BluetoothPermissionDeniedException ||
            error is BluetoothPoweredOffException ||
            error is BluetoothLocationServicesDisabledException
        ? widget.errorMessage(error)
        : '${widget.scanFailedLabel}\n$error';
    final isPermissionDenied = error is BluetoothPermissionDeniedException;
    final permanentlyDenied =
        error is BluetoothPermissionDeniedException && error.permanentlyDenied;
    setState(() {
      _isPreparing = false;
      _isScanning = false;
      _errorText = message;
      _showSettings = isPermissionDenied;
      _showLocationSettings =
          error is BluetoothLocationServicesDisabledException;
      _showTurnOnBluetooth = error is BluetoothPoweredOffException;
    });
    widget.onError(message);
    if (permanentlyDenied && !_permissionDialogShown) {
      _permissionDialogShown = true;
      unawaited(_showPermanentPermissionDialog());
    }
  }

  Future<void> _showPermanentPermissionDialog() async {
    if (!mounted) return;
    try {
      final openSettings = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(widget.title),
          content: Text(_errorText ?? widget.settingsLabel),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(widget.closeLabel),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(widget.settingsLabel),
            ),
          ],
        ),
      );
      if (openSettings == true) {
        _waitingForSettings = true;
        await widget.onOpenSettings();
      }
    } on Object catch (error, stackTrace) {
      _onScanError(error, stackTrace);
    }
  }

  Future<void> _startScan() async {
    if (_connectingDeviceId != null || _isPreparing) return;
    setState(() {
      _isPreparing = true;
      _errorText = null;
      _showSettings = false;
      _showLocationSettings = false;
      _showTurnOnBluetooth = false;
    });
    try {
      final initialDiagnostics = await widget.service.readScanDiagnostics();
      if (mounted) setState(() => _diagnostics = initialDiagnostics);

      await widget.service.requestBluetoothPermissions();
      final updatedDiagnostics = await widget.service.readScanDiagnostics();
      if (mounted) setState(() => _diagnostics = updatedDiagnostics);

      final knownDevicesLoad = _loadKnownDevices();

      await widget.service.startScan(
        requestPermissions: false,
        onDiagnostics: (diagnostics) {
          if (mounted) setState(() => _diagnostics = diagnostics);
        },
      );
      await knownDevicesLoad;
      if (!mounted) await widget.service.stopScan();
    } on Object catch (error, stackTrace) {
      if (mounted) {
        _onScanError(error, stackTrace);
      } else {
        FlutterError.reportError(
          FlutterErrorDetails(
            exception: error,
            stack: stackTrace,
            context: ErrorDescription('while scanning for Bluetooth devices'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isPreparing = false);
    }
  }

  Future<void> _turnOnBluetooth() async {
    try {
      await widget.service.turnOnBluetooth();
    } on Object catch (error, stackTrace) {
      _onScanError(error, stackTrace);
    }
  }

  Future<void> _connectTo(NearbyBleDevice nearby) async {
    setState(() {
      _connectingDeviceId = nearby.id;
      _errorText = null;
      _showSettings = false;
      _showLocationSettings = false;
      _showTurnOnBluetooth = false;
    });
    try {
      await widget.service.stopScan();
      await widget.service.connect(
        nearby.device,
        timeout: const Duration(seconds: 12),
      );
      if (mounted) {
        Navigator.of(context).pop(nearby);
      } else {
        await widget.service.disconnect();
      }
    } on Object catch (error, stackTrace) {
      if (!mounted) {
        FlutterError.reportError(
          FlutterErrorDetails(
            exception: error,
            stack: stackTrace,
            context: ErrorDescription('while connecting to a Bluetooth device'),
          ),
        );
        return;
      }
      final message =
          error is BluetoothPermissionDeniedException ||
              error is BluetoothPoweredOffException ||
              error is BluetoothLocationServicesDisabledException
          ? '${widget.errorMessage(error)}\n$error'
          : '$error';
      if (!mounted) return;
      setState(() {
        _connectingDeviceId = null;
        _errorText = message;
        _showSettings = error is BluetoothPermissionDeniedException;
        _showLocationSettings =
            error is BluetoothLocationServicesDisabledException;
        _showTurnOnBluetooth = error is BluetoothPoweredOffException;
      });
      widget.onError(message);
    }
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: SizedBox(
      height: math.min(MediaQuery.sizeOf(context).height * 0.82, 640),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    widget.title,
                    style: const TextStyle(
                      color: _ink,
                      fontSize: 20,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
                TextButton.icon(
                  onPressed: _connectingDeviceId != null ? null : _startScan,
                  icon: const Icon(Icons.refresh_rounded),
                  label: Text(widget.retryScanLabel),
                ),
              ],
            ),
          ),
          if (_isPreparing || _isScanning)
            const LinearProgressIndicator(color: _teal, minHeight: 2),
          if (_recommendedDevice case final recommended?
              when recommended.id != widget.service.connectedDeviceId) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _connectingDeviceId == null
                      ? () => unawaited(_connectTo(recommended))
                      : null,
                  icon: _connectingDeviceId == recommended.id
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.sensors_rounded),
                  label: Text(
                    _connectingDeviceId == recommended.id
                        ? widget.connectingRecommendedLabel
                        : widget.connectRecommendedLabel,
                  ),
                  style: FilledButton.styleFrom(
                    backgroundColor: _green,
                    foregroundColor: Colors.white,
                    minimumSize: const Size.fromHeight(52),
                  ),
                ),
              ),
            ),
          ],
          if (_diagnostics case final diagnostics?)
            _diagnosticsPanel(diagnostics),
          if (_knownDevicesError case final error?)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Text(
                error,
                style: const TextStyle(color: _red, fontSize: 12),
              ),
            ),
          if (_errorText != null && _displayDevices.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Text(
                _errorText!,
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: _red,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          Expanded(
            child: _displayDevices.isNotEmpty
                ? ListView.separated(
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                    itemCount: _displayDevices.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (context, index) =>
                        _deviceTile(_displayDevices[index]),
                  )
                : _errorText != null
                ? _errorPanel()
                : ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      if (_isPreparing || _isScanning)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const CircularProgressIndicator(color: _teal),
                              const SizedBox(height: 12),
                              Text(
                                _isPreparing
                                    ? widget.checkingLabel
                                    : widget.scanningLabel,
                                textAlign: TextAlign.center,
                              ),
                            ],
                          ),
                        )
                      else
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 24),
                          child: Text(
                            widget.noDevicesLabel,
                            textAlign: TextAlign.center,
                          ),
                        ),
                    ],
                  ),
          ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                if (_showSettings ||
                    _showLocationSettings ||
                    _showTurnOnBluetooth) ...[
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _showTurnOnBluetooth
                          ? _turnOnBluetooth
                          : _showLocationSettings
                          ? () => unawaited(
                              _runPickerAction(widget.onOpenLocationSettings),
                            )
                          : () => unawaited(
                              _runPickerAction(widget.onOpenSettings),
                            ),
                      icon: Icon(
                        _showTurnOnBluetooth
                            ? Icons.bluetooth_rounded
                            : Icons.settings_rounded,
                      ),
                      label: Text(
                        _showTurnOnBluetooth
                            ? widget.turnOnBluetoothLabel
                            : _showLocationSettings
                            ? widget.turnOnLocationLabel
                            : widget.settingsLabel,
                      ),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(54),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: OutlinedButton(
                    onPressed: _connectingDeviceId == null
                        ? () => Navigator.pop(context)
                        : null,
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(54),
                      foregroundColor: _teal,
                    ),
                    child: Text(widget.closeLabel),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );

  Future<void> _runPickerAction(Future<void> Function() action) async {
    try {
      _waitingForSettings = true;
      await action();
    } on Object catch (error, stackTrace) {
      if (!mounted) return;
      _onScanError(error, stackTrace);
    }
  }

  List<NearbyBleDevice> get _displayDevices {
    final devices = <String, NearbyBleDevice>{
      for (final device in _knownDevices) device.id: device,
    };
    for (final device in _devices) {
      final known = devices[device.id];
      devices[device.id] = known == null
          ? device
          : NearbyBleDevice(
              device: device.device,
              name: device.name,
              id: device.id,
              rssi: device.rssi,
              matchesPranaDrive:
                  device.matchesPranaDrive || known.matchesPranaDrive,
              isKnownDevice: true,
              isExactName: device.isExactName || known.isExactName,
              advertisesService:
                  device.advertisesService || known.advertisesService,
            );
    }
    return devices.values.toList()..sort((first, second) {
      if (first.matchesPranaDrive != second.matchesPranaDrive) {
        return first.matchesPranaDrive ? -1 : 1;
      }
      if (first.isKnownDevice != second.isKnownDevice) {
        return first.isKnownDevice ? -1 : 1;
      }
      return (second.rssi ?? -1000).compareTo(first.rssi ?? -1000);
    });
  }

  NearbyBleDevice? get _recommendedDevice {
    for (final device in _displayDevices) {
      if (device.matchesPranaDrive) return device;
    }
    return null;
  }

  Widget _diagnosticsPanel(BleScanDiagnostics diagnostics) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _border),
      ),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${widget.adapterLabel}: ${diagnostics.adapterState.name}  •  '
              '${widget.locationServiceLabel}: '
              '${diagnostics.locationServicesEnabled == null
                  ? 'n/a'
                  : diagnostics.locationServicesEnabled!
                  ? widget.enabledLabel
                  : widget.disabledLabel}',
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 3),
            Text(
              '${widget.scanPermissionLabel}: '
              '${diagnostics.bluetoothScanPermission}  •  '
              '${widget.connectPermissionLabel}: '
              '${diagnostics.bluetoothConnectPermission}  •  '
              '${widget.locationPermissionLabel}: '
              '${diagnostics.locationPermission}',
              style: const TextStyle(fontSize: 11, color: _muted),
            ),
            const SizedBox(height: 3),
            Text(
              '${widget.scanStateLabel}: '
              '${_isScanning ? widget.scanningNowLabel : widget.scanIdleLabel}',
              style: const TextStyle(fontSize: 11, color: _muted),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _deviceTile(NearbyBleDevice nearby) {
    final connecting = _connectingDeviceId == nearby.id;
    return Material(
      color: nearby.matchesPranaDrive ? _greenTint : _card,
      borderRadius: BorderRadius.circular(16),
      child: ListTile(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(
            color: nearby.matchesPranaDrive ? _green : _border,
            width: nearby.matchesPranaDrive ? 2 : 1,
          ),
        ),
        leading: Icon(
          nearby.matchesPranaDrive
              ? Icons.sensors_rounded
              : Icons.bluetooth_rounded,
          color: nearby.matchesPranaDrive ? _green : _teal,
        ),
        title: Row(
          children: [
            Expanded(
              child: Text(
                nearby.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w900),
              ),
            ),
            if (nearby.matchesPranaDrive)
              Padding(
                padding: const EdgeInsets.only(left: 6),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: _green.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: _green.withValues(alpha: 0.35)),
                  ),
                  child: Text(
                    '${BleService.deviceName} • ${widget.recommendedSensorLabel}',
                    style: const TextStyle(
                      color: _green,
                      fontSize: 10,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
              ),
          ],
        ),
        subtitle: Text(
          '${widget.deviceIdLabel}: ${nearby.id}\n'
          '${widget.signalStrengthLabel}: '
          '${nearby.rssi == null ? '— dBm • ${widget.knownDevicesLabel}: ${widget.rssiUnavailableLabel}' : '${nearby.rssi} dBm'}',
        ),
        trailing: connecting
            ? Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  Text(
                    widget.connectLabel,
                    style: const TextStyle(fontSize: 10),
                  ),
                ],
              )
            : const Icon(Icons.chevron_right),
        onTap: _connectingDeviceId == null
            ? () => unawaited(_connectTo(nearby))
            : null,
      ),
    );
  }

  Widget _errorPanel() => Center(
    child: Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            _errorText!,
            textAlign: TextAlign.center,
            style: const TextStyle(color: _red, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 12),
          if (!_isScanning && !_isPreparing)
            TextButton.icon(
              onPressed: _startScan,
              icon: const Icon(Icons.refresh_rounded),
              label: Text(widget.retryScanLabel),
            ),
        ],
      ),
    ),
  );
}

class PranaDriveApp extends StatefulWidget {
  const PranaDriveApp({super.key});

  @override
  State<PranaDriveApp> createState() => _PranaDriveAppState();
}

class _PranaDriveAppState extends State<PranaDriveApp>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  static const _driversByVehicle = <String, List<String>>{
    'TN-01-G-1084': ['Karthik R.', 'Senthil Kumar', 'Arjun M.'],
    'TN-01-G-1085': ['Ravi Shankar', 'Manikandan V.'],
    'TN-01-G-1086': ['Suresh Babu', 'Pradeep K.', 'Vijay S.'],
  };
  static const _bloodGroups = [
    'O+',
    'O-',
    'A+',
    'A-',
    'B+',
    'B-',
    'AB+',
    'AB-',
    'Not Known',
  ];
  static const _insuranceOptions = ['yes', 'no'];

  final _navigatorKey = GlobalKey<NavigatorState>();
  final _scaffoldMessengerKey = GlobalKey<ScaffoldMessengerState>();
  final _ambulanceController = TextEditingController();
  final _routeEngine = RouteEngine();
  final _ruralCache = RuralRouteCache();
  final List<HospitalTarget> _hospitals = RouteEngine.defaultChennaiHospitals();
  final _bleService = BleService();
  final _voice = VoiceAssistantService();
  final _routeAgent = GeminiRouteAgent();
  final _patientHttpClient = http.Client();
  final _signalClearanceService = SignalClearanceService();
  final _pranaGridService = PranaGridService();
  final _mapController = MapController();
  late final BuiltInMapCachingProvider _mapTileCache =
      BuiltInMapCachingProvider.getOrCreateInstance(
        maxCacheSize: 250 * 1024 * 1024,
      );
  late final AnimationController _vehicleAnimationController;
  StreamSubscription<SensorVitals>? _sensorSubscription;
  StreamSubscription<bool>? _sensorConnectionSubscription;
  StreamSubscription<Position>? _locationSubscription;
  SensorVitals? _sensorVitals;
  CandidateRoute? _previousRoute;
  int _screen = 0;
  String _languageCode = 'en-IN';
  String? _ambulance;
  String? _driver;
  String? _patientName;
  String? _patientId;
  String? _patientAge;
  List<String> _eligibleSchemes = const [];
  List<String> _appliedSchemes = const [];
  bool _patientProfileIsLive = false;
  PranaGridResourceSnapshot? _pranaGridSnapshot;
  final Set<String> _pranaGridNotifiedSelections = {};
  EmergencyCondition? _condition;
  int? _sensorUrgencyPreset;
  String _blood = 'O+';
  bool _insuranceAvailable = false;
  LatLng _origin = RouteEngine.defaultOrigin;
  LatLng? _cachedRouteOrigin;
  bool _usingFallbackOrigin = true;
  RouteOptimizationResult? _routeData;
  RouteOptimizationResult? _cachedRouteData;
  String? _selectedHospitalId;
  CandidateRoute? _blockedRoute;
  DateTime? _routesUpdatedAt;
  String? _routesError;
  String _routeChangeReasonKey = 'reasonBlocked';
  bool? _connectivityOnline;
  bool _loadingRoutes = false;
  bool _isBleConnected = false;
  bool? _isSensorHardwareConnected;
  bool _voiceListening = false;
  String _voiceTranscript = '';
  String? _selectedRouteId;
  bool _demoMovement = true;
  bool _demoControlsUsed = false;
  bool _followAmbulance = false;
  bool _satelliteView = false;
  bool _trafficOverlay = false;
  bool _usingRuralCache = false;
  bool _hasVehicleBearing = false;
  bool _exitDialogOpen = false;
  bool _endShiftDialogOpen = false;
  bool _cameraScannerOpening = false;
  bool _waitingForCameraSettings = false;
  int? _lastSensorTriage;
  double _vehicleProgress = 0;
  double _vehicleBearing = 0;
  double _liveSpeedKmh = 0;
  LatLng? _livePosition;
  List<LatLng>? _measuredRoutePoints;
  List<double> _measuredRouteLengths = const [];
  double _measuredRouteDistance = 0;
  double _pulsePhase = 0;
  Timer? _animationTimer;
  Timer? _pranaGridRefreshTimer;

  PranaTranslations get _t => PranaTranslations(_languageCode);
  String get _patientProfileSource => _t.text(
    _patientProfileIsLive ? 'livePatientProfile' : 'embeddedQrOffline',
  );

  List<String> get _patientSchemes => [..._eligibleSchemes, ..._appliedSchemes];

  List<String> get _insuranceRequirements =>
      _insuranceAvailable ? _patientSchemes : const [];

  bool _hospitalMatchesPatientSchemes(HospitalTarget hospital) {
    final accepted = hospital.acceptedInsuranceSchemes;
    if (!_insuranceAvailable) return true;
    if (_patientSchemes.isEmpty) return accepted.isNotEmpty;
    if (accepted.isEmpty) return false;
    final patientSchemes = _patientSchemes
        .map((value) => value.toLowerCase())
        .toSet();
    return accepted.any(
      (scheme) => patientSchemes.contains(scheme.toLowerCase()),
    );
  }

  // Insurance and specialty matches are ranking signals, never a reason to
  // hide nearby hospital choices from the driver.
  List<HospitalTarget> get _schemeFilteredHospitals {
    final hospitals = [..._hospitals];
    hospitals.sort((first, second) {
      final firstAccepted = _hospitalMatchesPatientSchemes(first) ? 1 : 0;
      final secondAccepted = _hospitalMatchesPatientSchemes(second) ? 1 : 0;
      return secondAccepted.compareTo(firstAccepted);
    });
    return hospitals;
  }

  CandidateRoute? get _activeRoute {
    final data = _routeData;
    if (data == null) return null;
    if (_selectedRouteId != null) {
      for (final route in data.allRoutes) {
        if (route.id == _selectedRouteId) return route;
      }
    }
    if (_selectedHospitalId != null) {
      for (final route in data.allRoutes) {
        if (route.hospital.id == _selectedHospitalId) return route;
      }
    }
    return data.activeRoute;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _vehicleAnimationController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 45),
    )..addListener(_onVehicleAnimationTick);
    _vehicleAnimationController.addStatusListener((status) {
      if (status == AnimationStatus.completed && _demoMovement) {
        _vehicleAnimationController
          ..value = 0
          ..forward();
      }
    });
    _sensorSubscription = _bleService.vitals.listen(
      _onSensorVitals,
      onError: (Object error, StackTrace stackTrace) {
        _showMessage(_t.fill('sensorError', {'error': '$error'}));
      },
    );
    _sensorConnectionSubscription = _bleService.connectionChanges.listen((
      connected,
    ) {
      if (mounted) {
        setState(() {
          _isBleConnected = connected;
          if (!connected) {
            _sensorVitals = null;
            _isSensorHardwareConnected = null;
          }
        });
      }
    });
    unawaited(_restoreRuralCache());
    _signalClearanceService.start();
    _pranaGridService.delivery.addListener(_onPranaGridDeliveryChanged);
    _pranaGridService.start();
    unawaited(_loadPranaGridResources());
    _pranaGridRefreshTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted && _screen >= 3) unawaited(_loadPranaGridResources());
    });
    unawaited(
      _voice.initialized.then((_) {
        if (mounted) setState(() {});
      }),
    );
    _animationTimer = Timer.periodic(const Duration(milliseconds: 100), (_) {
      if ((_screen == 2 || _screen == 4) && mounted) {
        setState(() {
          _pulsePhase = (_pulsePhase + 0.04) % 1;
        });
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _animationTimer?.cancel();
    _pranaGridRefreshTimer?.cancel();
    _vehicleAnimationController.dispose();
    _ambulanceController.dispose();
    _routeEngine.dispose();
    _routeAgent.dispose();
    _patientHttpClient.close();
    _signalClearanceService.dispose();
    _pranaGridService.delivery.removeListener(_onPranaGridDeliveryChanged);
    _pranaGridService.dispose();
    unawaited(_sensorSubscription?.cancel());
    unawaited(_sensorConnectionSubscription?.cancel());
    unawaited(_locationSubscription?.cancel());
    unawaited(_bleService.dispose());
    unawaited(_voice.stop());
    super.dispose();
  }

  Future<void> _restoreRuralCache() async {
    try {
      final snapshot = await _ruralCache.load();
      if (!mounted || snapshot == null) return;
      final cachedById = {
        for (final hospital in snapshot.hospitals) hospital.id: hospital,
      };
      for (var index = 0; index < _hospitals.length; index++) {
        final cached = cachedById[_hospitals[index].id];
        if (cached == null) continue;
        _hospitals[index]
          ..bedStatus = cached.bedStatus
          ..oxygenStatus = cached.oxygenStatus
          ..bloodStatus = cached.bloodStatus
          ..acceptedSchemes = cached.acceptedSchemes
          ..specialties = cached.specialties
          ..capabilities = cached.capabilities
          ..icuBedsAvailable = cached.icuBedsAvailable
          ..oxygenAvailable = cached.oxygenAvailable
          ..ventilatorsAvailable = cached.ventilatorsAvailable
          ..bloodStock = cached.bloodStock
          ..specialistsOnDuty = cached.specialistsOnDuty
          ..lastUpdated = cached.lastUpdated;
      }
      final result = _optimizeRoutes(snapshot.routes);
      setState(() {
        _routeData = result;
        _cachedRouteData = result;
        _selectedHospitalId = result.activeRoute?.hospital.id;
        _cachedRouteOrigin =
            snapshot.origin ??
            (snapshot.routes.isEmpty
                ? null
                : snapshot.routes.first.points.first);
        _origin = _cachedRouteOrigin ?? _origin;
        _usingRuralCache = snapshot.routes.isNotEmpty;
      });
    } on Object catch (error, stackTrace) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          context: ErrorDescription('while restoring cached rural routes'),
        ),
      );
      if (mounted) _showMessage(_t.text('ruralCacheReadFailed'));
    }
  }

  Future<void> _saveRuralCache() async {
    final data = _routeData;
    if (data == null) return;
    try {
      await _ruralCache.save(
        hospitals: _hospitals,
        routes: data.allRoutes,
        origin: _cachedRouteOrigin ?? _origin,
      );
      if (mounted && identical(_routeData, data)) {
        setState(() => _cachedRouteData = data);
      }
    } on Object catch (error, stackTrace) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          context: ErrorDescription('while saving cached rural routes'),
        ),
      );
      if (mounted) _showMessage(_t.text('ruralCacheSaveFailed'));
    }
  }

  Future<void> _loadPranaGridResources() async {
    final cached = await _pranaGridService.loadCachedResources();
    if (cached != null) _applyPranaGridSnapshot(cached);
    final latest = await _pranaGridService.refreshHospitalResources();
    if (latest != null) _applyPranaGridSnapshot(latest);
  }

  void _applyPranaGridSnapshot(PranaGridResourceSnapshot snapshot) {
    String key(String value) =>
        value.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
    for (final hospital in _hospitals) {
      var resource =
          snapshot.hospitals[key(hospital.id)] ??
          snapshot.hospitals[key(hospital.name)];
      if (resource == null) {
        for (final item in snapshot.hospitals.values) {
          if (item.hospitalName != null &&
              key(item.hospitalName!) == key(hospital.name)) {
            resource = item;
            break;
          }
        }
      }
      if (resource == null) continue;
      if (resource.availableBeds != null) {
        hospital.bedsAvailable = resource.availableBeds;
        hospital.bedStatus = resource.availableBeds! > 0
            ? HospitalReadiness.ready
            : HospitalReadiness.notReady;
      }
      if (resource.icuBedsAvailable != null) {
        hospital.icuBedsAvailable = resource.icuBedsAvailable;
        if (hospital.bedsAvailable == null) {
          hospital.bedStatus = resource.icuBedsAvailable! > 0
              ? HospitalReadiness.ready
              : HospitalReadiness.notReady;
        }
      }
      if (resource.oxygenAvailable != null) {
        hospital.oxygenAvailable = resource.oxygenAvailable;
        hospital.oxygenStatus = resource.oxygenAvailable!
            ? HospitalReadiness.ready
            : HospitalReadiness.notReady;
      }
      if (resource.bloodStock.isNotEmpty) {
        hospital.bloodStock = {...hospital.bloodStock, ...resource.bloodStock};
      }
      if (resource.acceptedSchemes.isNotEmpty) {
        hospital.acceptedSchemes = resource.acceptedSchemes;
      }
      if (resource.specialties.isNotEmpty) {
        hospital.specialties = resource.specialties;
      }
      if (resource.capabilities.isNotEmpty) {
        hospital.capabilities = resource.capabilities;
      }
      if (resource.specialistsOnDuty.isNotEmpty) {
        hospital.specialistsOnDuty = resource.specialistsOnDuty;
      }
      hospital.lastUpdated = resource.updatedAt ?? snapshot.fetchedAt;
    }
    if (!mounted) return;
    setState(() {
      _pranaGridSnapshot = snapshot;
      final data = _routeData ?? _cachedRouteData;
      if (data != null) {
        final updated = _optimizeRoutes(data.allRoutes);
        _routeData = updated;
        _cachedRouteData = updated;
      }
    });
    if (snapshot.isLive) unawaited(_saveRuralCache());
  }

  void _onPranaGridDeliveryChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _notifyPranaGridHospital(
    HospitalTarget hospital,
    CandidateRoute? route,
  ) async {
    final ambulanceId = _ambulance?.trim().isNotEmpty == true
        ? _ambulance!.trim()
        : '108-TN01';
    final selectionKey = '$ambulanceId|${_patientId ?? ''}|${hospital.id}';
    if (!_pranaGridNotifiedSelections.add(selectionKey)) return;
    final schemes = {..._eligibleSchemes, ..._appliedSchemes}.toList();
    final condition = _condition == null
        ? null
        : _t.text(_condition!.translationKey);
    await _pranaGridService.sendHospitalAlert({
      'ambulance_id': ambulanceId,
      'driver_name': _driver ?? '',
      'hospital_id': hospital.id,
      'hospital_name': hospital.name,
      'patient_id': _patientId,
      'patient_name': _patientName ?? 'Unknown Patient',
      'age': _patientAge,
      'blood_group': _blood,
      'condition': condition,
      'insurance_available': _insuranceAvailable,
      'schemes': schemes,
      'vitals': {
        'hr': _sensorVitals?.heartRate,
        'spo2': _sensorVitals?.oxygen,
        'perfusion': _sensorVitals?.perfusion,
      },
      'eta_minutes': route?.durationMinutes.round(),
      'timestamp': DateTime.now().toIso8601String(),
    });
  }

  Widget _pranaGridDeliveryPill() {
    final state = _pranaGridService.delivery.value;
    return switch (state.status) {
      PranaGridDeliveryStatus.sent => _statusPill(
        'Sent to PranaGrid • Hospital Notified',
        _green,
        _greenTint,
      ),
      PranaGridDeliveryStatus.queued => Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        children: [
          _statusPill(
            'Offline • Queued for PranaGrid${state.pendingCount > 0 ? ' (${state.pendingCount})' : ''}',
            _amber,
            _amberTint,
          ),
          TextButton.icon(
            onPressed: () => unawaited(_pranaGridService.retryPending()),
            icon: const Icon(Icons.sync_rounded, size: 18),
            label: const Text('Retry Sync'),
          ),
        ],
      ),
      PranaGridDeliveryStatus.sending => _statusPill(
        'Sending to PranaGrid…',
        _teal,
        _greenTint,
      ),
      PranaGridDeliveryStatus.roadBlockedSent => _statusPill(
        _t.fill('roadBlockedReported', {
          'ambulanceId': _ambulance?.trim().isNotEmpty == true
              ? _ambulance!.trim()
              : '108-TN01',
        }),
        _green,
        _greenTint,
      ),
      PranaGridDeliveryStatus.roadBlockedQueued => Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        children: [
          _statusPill(_t.text('roadBlockedQueued'), _amber, _amberTint),
          TextButton.icon(
            onPressed: () => unawaited(_pranaGridService.retryPending()),
            icon: const Icon(Icons.sync_rounded, size: 18),
            label: Text(_t.text('retrySync')),
          ),
        ],
      ),
      PranaGridDeliveryStatus.roadBlockedSending => _statusPill(
        _t.text('roadBlockedSending'),
        _amber,
        _amberTint,
      ),
      PranaGridDeliveryStatus.idle => const SizedBox.shrink(),
    };
  }

  Widget _availabilityChip(String label, bool? available) {
    final color = available == null
        ? _muted
        : available
        ? _green
        : _red;
    final background = available == null
        ? _background
        : available
        ? _greenTint
        : _redTint;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Text(
        '$label: ${available == null
            ? 'Unknown'
            : available
            ? 'Available'
            : 'Unavailable'}',
        style: TextStyle(
          color: color,
          fontSize: 11,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      _vehicleAnimationController.stop();
      _stopLiveLocationUpdates();
      return;
    }
    if (!mounted) return;
    if (_waitingForCameraSettings) {
      _waitingForCameraSettings = false;
      unawaited(_resumeCameraAfterSettings());
    }
    if (_screen == 4 && _demoMovement) {
      _vehicleAnimationController.forward();
    }
    if (_screen == 4 && !_usingFallbackOrigin && !_demoControlsUsed) {
      unawaited(_startLiveLocationUpdates());
    }
    final latestVitals = _bleService.latestVitals;
    setState(() {
      _isBleConnected = _bleService.isConnected;
      if (latestVitals != null) {
        _sensorVitals = latestVitals;
        _isSensorHardwareConnected = latestVitals.isSensorHardwareConnected;
      } else if (!_bleService.isConnected) {
        _sensorVitals = null;
        _isSensorHardwareConnected = null;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'PranaDrive',
      debugShowCheckedModeBanner: false,
      navigatorKey: _navigatorKey,
      scaffoldMessengerKey: _scaffoldMessengerKey,
      theme: PranaDriveTheme.material,
      home: PopScope<void>(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) unawaited(_handleSystemBack());
        },
        child: Scaffold(
          body: SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 620),
                child: Column(
                  children: [
                    if (_screen > 0)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                        child: _topBar(title: _headerTitle),
                      ),
                    Expanded(
                      child: SingleChildScrollView(
                        padding: EdgeInsets.fromLTRB(
                          16,
                          _screen == 0 ? 12 : 8,
                          16,
                          20,
                        ),
                        child: _screenBody(),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  BuildContext get _navigatorContext {
    final navigatorContext = _navigatorKey.currentContext;
    if (navigatorContext == null) {
      throw StateError('The app navigator is not available');
    }
    return navigatorContext;
  }

  void _stopLiveLocationUpdates() {
    final subscription = _locationSubscription;
    _locationSubscription = null;
    if (subscription != null) unawaited(subscription.cancel());
  }

  Future<void> _handleSystemBack() async {
    if (_screen != 0) {
      final previousScreen = _screen;
      final nextScreen = switch (_screen) {
        1 => 0,
        2 => 1,
        3 => 2,
        4 => 3,
        5 || 6 => 4,
        _ => 0,
      };
      setState(() {
        _screen = nextScreen;
      });
      if (previousScreen == 4) {
        _vehicleAnimationController.stop();
        _stopLiveLocationUpdates();
      }

      if (nextScreen == 4 && _demoMovement) {
        _vehicleAnimationController.forward();
      }
      if (nextScreen == 4 && !_usingFallbackOrigin && !_demoControlsUsed) {
        unawaited(_startLiveLocationUpdates());
      }
      return;
    }

    if (_exitDialogOpen) return;
    _exitDialogOpen = true;
    try {
      final shouldExit = await showDialog<bool>(
        context: _navigatorContext,
        builder: (dialogContext) => AlertDialog(
          title: Text(_t.text('exitTitle')),
          content: Text(_t.text('exitPrompt')),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(_t.text('stay')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(_t.text('exitApp')),
            ),
          ],
        ),
      );
      if (shouldExit == true && mounted) await SystemNavigator.pop();
    } finally {
      _exitDialogOpen = false;
    }
  }

  Future<void> _confirmEndShift() async {
    if (_endShiftDialogOpen) return;
    _endShiftDialogOpen = true;
    try {
      final shouldEnd = await showDialog<bool>(
        context: _navigatorContext,
        builder: (dialogContext) => AlertDialog(
          title: Text(_t.text('endShift')),
          content: Text(_t.text('endShiftPrompt')),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(_t.text('stay')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(_t.text('endShift')),
            ),
          ],
        ),
      );
      if (shouldEnd != true || !mounted) return;

      _vehicleAnimationController.stop();
      _stopLiveLocationUpdates();
      Future<void> cleanUp(Future<void> Function() action) async {
        try {
          await action();
        } on Object catch (error, stackTrace) {
          FlutterError.reportError(
            FlutterErrorDetails(
              exception: error,
              stack: stackTrace,
              context: ErrorDescription('while cleaning up the driver shift'),
            ),
          );
        }
      }

      await cleanUp(_voice.stop);
      await cleanUp(_bleService.stopScan);
      if (_bleService.isConnected) await cleanUp(_bleService.disconnect);
      if (!mounted) return;
      _routeEngine.clearBlockedRoutes();
      _ambulanceController.clear();
      setState(() {
        _screen = 0;
        _ambulance = null;
        _driver = null;
        _patientName = null;
        _patientId = null;
        _patientAge = null;
        _eligibleSchemes = const [];
        _appliedSchemes = const [];
        _patientProfileIsLive = false;
        _routeData = null;
        _selectedHospitalId = null;
        _previousRoute = null;
        _blockedRoute = null;
        _routesUpdatedAt = null;
        _routesError = null;
        _origin = RouteEngine.defaultOrigin;
        _usingFallbackOrigin = true;
        _connectivityOnline = null;
        _usingRuralCache = false;
        _isBleConnected = false;
        _sensorVitals = null;
        _isSensorHardwareConnected = null;
        _voiceListening = false;
        _vehicleProgress = 0;
        _livePosition = null;
        _liveSpeedKmh = 0;
        _demoMovement = true;
        _demoControlsUsed = false;
        _followAmbulance = false;
        _satelliteView = false;
        _trafficOverlay = false;
        _condition = null;
        _sensorUrgencyPreset = null;
        _blood = 'O+';
        _insuranceAvailable = false;
      });
      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
        await SystemNavigator.pop();
      }
    } on Object catch (error, stackTrace) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          context: ErrorDescription('while ending the driver shift'),
        ),
      );
      if (mounted) _showMessage(_t.text('endShiftFailed'));
    } finally {
      _endShiftDialogOpen = false;
    }
  }

  Widget _screenBody() {
    switch (_screen) {
      case 0:
        return _vehicleEntryScreen();
      case 1:
        return _driverScreen();
      case 2:
        return _patientScreen();
      case 3:
        return _matchedHospitalsScreen();
      case 4:
        return _driveScreen();
      case 5:
        return _routeChangedScreen();
      default:
        return _arrivalScreen();
    }
  }

  String? get _headerTitle => switch (_screen) {
    3 => _t.text('matchedHospitals'),
    4 => _t.text('driveHospital'),
    5 => _t.text('routeChanged'),
    6 => _t.text('reachedHospital'),
    _ => null,
  };

  Widget _vehicleEntryScreen() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _loginHeader(),
      const SizedBox(height: 16),
      _heading(_t.text('enterAmbulance')),
      const SizedBox(height: 12),
      TextField(
        controller: _ambulanceController,
        textCapitalization: TextCapitalization.characters,
        style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
        decoration: _inputDecoration(_t.text('enterAmbulance')),
        onChanged: (_) => setState(() {}),
      ),
      const SizedBox(height: 14),
      Text(
        _t.text('selectVehicle'),
        style: const TextStyle(
          color: _muted,
          fontSize: 17,
          fontWeight: FontWeight.w700,
        ),
      ),
      const SizedBox(height: 8),
      ..._driversByVehicle.keys.map(
        (vehicle) => Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: _selectableVehicle(vehicle),
        ),
      ),
      const SizedBox(height: 8),
      _primaryButton(
        _t.text('checkAmbulance'),
        enabled: _driversByVehicle.containsKey(
          _ambulanceController.text.trim().toUpperCase(),
        ),
        onPressed: () {
          _ambulance = _ambulanceController.text.trim().toUpperCase();
          setState(() => _screen = 1);
        },
      ),
    ],
  );

  Widget _loginHeader() => Container(
    padding: const EdgeInsets.all(20),
    decoration: BoxDecoration(
      color: _teal,
      borderRadius: BorderRadius.circular(20),
    ),
    child: Row(
      children: [
        const Icon(Icons.local_hospital_rounded, color: Colors.white, size: 40),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'PranaDrive',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 27,
                  fontWeight: FontWeight.w900,
                ),
              ),
              Text(
                _t.text('welcome'),
                style: const TextStyle(color: Colors.white, fontSize: 16),
              ),
            ],
          ),
        ),
        IconButton(
          tooltip: _t.text('readChoices'),
          onPressed: () => unawaited(_readCurrentChoices()),
          icon: const Icon(Icons.volume_up_rounded, color: Colors.white),
        ),
        IconButton(
          tooltip: _t.text('voiceAssistant'),
          onPressed: _toggleListening,
          icon: Icon(
            _voiceListening ? Icons.mic_rounded : Icons.mic_none_rounded,
            color: Colors.white,
          ),
        ),
      ],
    ),
  );

  Widget _selectableVehicle(String vehicle) {
    final selected = _ambulanceController.text.trim().toUpperCase() == vehicle;
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: () {
        _ambulanceController.text = vehicle;
        setState(() {});
      },
      child: _cardContent(
        Row(
          children: [
            Icon(
              Icons.local_shipping_rounded,
              color: selected ? _teal : _muted,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                vehicle,
                style: const TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
            Icon(
              selected ? Icons.check_circle : Icons.circle_outlined,
              color: selected ? _green : _border,
              size: 28,
            ),
          ],
        ),
      ),
    );
  }

  Widget _driverScreen() {
    final drivers = _driversByVehicle[_ambulance] ?? const <String>[];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 12),
        _cardContent(
          Row(
            children: [
              Expanded(
                child: Text(
                  '${_t.text('ambulance')}: $_ambulance',
                  style: const TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              TextButton(
                onPressed: () => setState(() => _screen = 0),
                child: Text(
                  _t.text('change'),
                  style: const TextStyle(fontSize: 17),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _heading(_t.text('pickName')),
        const SizedBox(height: 8),
        ...drivers.map(
          (driver) => Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _driverCard(driver),
          ),
        ),
        const SizedBox(height: 4),
        _languagePicker(),
        const SizedBox(height: 14),
        _primaryButton(
          _t.text('startDuty'),
          enabled: _driver != null,
          onPressed: () => setState(() => _screen = 2),
        ),
      ],
    );
  }

  Widget _driverCard(String name) {
    final selected = _driver == name;
    final initials = name
        .split(' ')
        .where((part) => part.isNotEmpty && part.endsWith('.'))
        .map((part) => part[0])
        .join()
        .ifEmpty(name.substring(0, 1));
    return InkWell(
      borderRadius: BorderRadius.circular(PranaDriveTheme.radiusCard),
      onTap: () => setState(() => _driver = name),
      child: _cardContent(
        Row(
          children: [
            CircleAvatar(
              radius: 24,
              backgroundColor: selected
                  ? _teal
                  : PranaDriveTheme.elevatedSurface,
              child: Text(
                initials,
                style: TextStyle(
                  color: selected ? Colors.white : _teal,
                  fontWeight: FontWeight.w900,
                  fontSize: 17,
                ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                name,
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            Icon(
              selected ? Icons.check_circle : Icons.circle_outlined,
              color: selected ? _green : _border,
              size: 28,
            ),
          ],
        ),
      ),
    );
  }

  Widget _languagePicker() => _cardContent(
    Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          _t.text('language'),
          style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 18),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 8,
          children: PranaTranslations.languages.entries.map((entry) {
            final chosen = _languageCode == entry.key;
            return ChoiceChip(
              label: Text(
                entry.value,
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  color: chosen ? Colors.white : _ink,
                  fontSize: 15,
                ),
              ),
              selected: chosen,
              onSelected: (_) => setState(() => _languageCode = entry.key),
              selectedColor: _teal,
              backgroundColor: _background,
              side: BorderSide(color: chosen ? _teal : _border),
            );
          }).toList(),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: () => unawaited(
            _voice.speakInLanguage(_t.text('greeting'), _languageCode),
          ),
          icon: const Icon(Icons.volume_up_rounded),
          label: Text(_t.text('testVoice')),
          style: OutlinedButton.styleFrom(
            foregroundColor: _teal,
            minimumSize: const Size.fromHeight(56),
            textStyle: const TextStyle(
              fontWeight: FontWeight.w900,
              fontSize: 17,
            ),
            side: const BorderSide(color: _teal, width: 2),
          ),
        ),
      ],
    ),
  );

  Widget _readyScreen() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const SizedBox(height: 8),
      _sensorControl(),
      const SizedBox(height: 12),
      if (_isBleConnected) ...[
        _sensorHardwareStatus(),
        const SizedBox(height: 8),
        _vitalsCard(),
        const SizedBox(height: 12),
      ],
      _heading(_t.text('ready')),
      const SizedBox(height: 10),
      SizedBox(height: 310, child: _map(showVehicle: true)),
      const SizedBox(height: 12),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          _statusPill(_t.text('gpsOn'), _green, _greenTint),
          _statusPill(_t.text('voiceReady'), _green, _greenTint),
          _statusPill(_t.text('oxygenFull'), _green, _greenTint),
        ],
      ),
      const SizedBox(height: 14),
      _primaryButton(_t.text('newPatient'), onPressed: _startNewPatient),
    ],
  );

  void _startNewPatient() {
    setState(() {
      _routeEngine.clearBlockedRoutes();
      _routeData ??= _cachedRouteData;
      _blockedRoute = null;
      _previousRoute = null;
      _condition = null;
      _sensorUrgencyPreset = null;
      _blood = 'O+';
      _insuranceAvailable = false;
      _patientName = null;
      _patientId = null;
      _patientAge = null;
      _eligibleSchemes = const [];
      _appliedSchemes = const [];
      _patientProfileIsLive = false;
      _screen = 2;
    });
  }

  Widget _patientScreen() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const SizedBox(height: 8),
      _sensorControl(),
      const SizedBox(height: 12),
      _heading(_t.text('ready')),
      const SizedBox(height: 8),
      _heading(_t.text('emergencySetup')),
      const SizedBox(height: 12),
      if (_isBleConnected) ...[
        _sensorHardwareStatus(),
        const SizedBox(height: 8),
      ],
      if (_patientName != null ||
          _patientId != null ||
          _patientAge != null ||
          _eligibleSchemes.isNotEmpty ||
          _appliedSchemes.isNotEmpty) ...[
        _patientQrDetails(),
        const SizedBox(height: 10),
      ],
      Text(
        _t.text('selectEmergencyCondition'),
        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
      ),
      const SizedBox(height: 10),
      _conditionGrid(),
      const SizedBox(height: 12),
      Row(
        children: [
          Expanded(
            child: _sideAction(
              _t.text('scanCard'),
              Icons.qr_code_scanner_rounded,
              _scanPatientCard,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _sideAction(
              _t.text('cannotSpeak'),
              Icons.person_off_rounded,
              () => setState(() {
                _blood = 'Not Known';
              }),
            ),
          ),
        ],
      ),
      const SizedBox(height: 12),
      _selectionGroup(
        title: _t.text('bloodGroup'),
        values: _bloodGroups,
        selected: _blood,
        onSelected: (value) => setState(() {
          _blood = value;
        }),
      ),
      const SizedBox(height: 12),
      _selectionGroup(
        title: _t.text('insuranceAvailability'),
        values: _insuranceOptions,
        selected: _insuranceAvailable ? 'yes' : 'no',
        onSelected: (value) => setState(() {
          _insuranceAvailable = value == 'yes';
        }),
        labelFor: (value) => _t.text(value),
      ),
      const SizedBox(height: 12),
      _vitalsCard(),
      const SizedBox(height: 14),
      _primaryButton(
        _t.text('findRoute'),
        enabled: _condition != null,
        onPressed: _findRoute,
      ),
    ],
  );

  Widget _conditionGrid() => GridView.count(
    crossAxisCount: 2,
    shrinkWrap: true,
    physics: const NeverScrollableScrollPhysics(),
    mainAxisSpacing: 10,
    crossAxisSpacing: 10,
    childAspectRatio: 2.05,
    children: EmergencyCondition.values.map((condition) {
      final selected = condition == _condition;
      final icon = switch (condition) {
        EmergencyCondition.cardiac => Icons.favorite_rounded,
        EmergencyCondition.stroke => Icons.psychology_rounded,
        EmergencyCondition.trauma => Icons.car_crash_rounded,
        EmergencyCondition.respiratory => Icons.air_rounded,
        EmergencyCondition.bleeding => Icons.bloodtype_rounded,
        EmergencyCondition.burns => Icons.local_fire_department_rounded,
        EmergencyCondition.pregnancy => Icons.pregnant_woman_rounded,
        EmergencyCondition.other => Icons.medical_services_rounded,
      };
      return InkWell(
        onTap: _withHaptic(() => setState(() => _condition = condition)),
        borderRadius: BorderRadius.circular(16),
        child: Container(
          constraints: const BoxConstraints(minHeight: 58),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: selected ? _red : _card,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: selected ? _red : _border,
              width: selected ? 2 : 1,
            ),
          ),
          child: Row(
            children: [
              Icon(icon, color: selected ? Colors.white : _teal, size: 25),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _t.text(condition.translationKey),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: selected ? Colors.white : _ink,
                    fontWeight: FontWeight.w900,
                    fontSize: 14,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }).toList(),
  );

  Widget _sideAction(String label, IconData icon, VoidCallback onPressed) =>
      SizedBox(
        height: 76,
        child: OutlinedButton.icon(
          onPressed: _withHaptic(onPressed),
          icon: Icon(icon, size: 24),
          label: Text(
            label,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
          ),
          style: OutlinedButton.styleFrom(
            foregroundColor: _teal,
            backgroundColor: _card,
            side: const BorderSide(color: _teal, width: 1.5),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 6),
          ),
        ),
      );

  Widget _selectionGroup({
    required String title,
    required List<String> values,
    required String selected,
    required ValueChanged<String> onSelected,
    String Function(String value)? labelFor,
  }) => _cardContent(
    Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: values
              .map(
                (value) => ChoiceChip(
                  label: Text(
                    labelFor?.call(value) ?? _selectionLabel(value),
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  labelPadding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 6,
                  ),
                  selected: value == selected,
                  onSelected: (_) => onSelected(value),
                  selectedColor: _greenTint,
                  side: BorderSide(
                    color: value == selected ? _green : _border,
                    width: value == selected ? 2 : 1,
                  ),
                  backgroundColor: _card,
                ),
              )
              .toList(),
        ),
      ],
    ),
  );

  String _selectionLabel(String value) => switch (value) {
    'Not Known' => _t.text('unknown'),
    _ => value,
  };

  Widget _patientQrDetails() => _cardContent(
    Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          _t.text('patientCardRead'),
          style: const TextStyle(
            color: _green,
            fontSize: 16,
            fontWeight: FontWeight.w900,
          ),
        ),
        if (_patientName case final name?) ...[
          const SizedBox(height: 4),
          Text('${_t.text('patientName')}: $name'),
        ],
        if (_patientId case final id?) ...[
          const SizedBox(height: 3),
          Text('${_t.text('patientId')}: $id'),
        ],
        if (_patientAge case final age?) ...[
          const SizedBox(height: 3),
          Text('${_t.text('age')}: $age'),
        ],
        if (_blood.isNotEmpty) ...[
          const SizedBox(height: 3),
          Text('${_t.text('bloodGroup')}: ${_selectionLabel(_blood)}'),
        ],
        if (_eligibleSchemes.isNotEmpty) ...[
          const SizedBox(height: 5),
          Text('${_t.text('eligibleSchemes')}: ${_eligibleSchemes.join(', ')}'),
        ],
        if (_appliedSchemes.isNotEmpty) ...[
          const SizedBox(height: 3),
          Text('${_t.text('appliedSchemes')}: ${_appliedSchemes.join(', ')}'),
        ],
        const SizedBox(height: 6),
        Text(
          _patientProfileSource,
          style: const TextStyle(color: _muted, fontSize: 12),
        ),
      ],
    ),
  );

  Future<void> _scanPatientCard() async {
    if (_cameraScannerOpening) return;
    setState(() => _cameraScannerOpening = true);
    try {
      final permission = await _requestCameraPermission();
      if (!permission.isGranted) {
        await _showCameraPermissionDialog(
          blocked: permission.isPermanentlyDenied || permission.isRestricted,
        );
        return;
      }
      await _openPatientQrScanner();
    } on PlatformException catch (error) {
      _showMessage(
        _t.fill('cameraUnavailable', {'error': error.message ?? '$error'}),
      );
    } on MissingPluginException {
      _showMessage(_t.text('cameraUnavailableShort'));
    } on Object catch (error) {
      _showMessage(_t.fill('cameraUnavailable', {'error': '$error'}));
    } finally {
      if (mounted) setState(() => _cameraScannerOpening = false);
    }
  }

  Future<PermissionStatus> _requestCameraPermission() async {
    var status = await Permission.camera.status;
    if (!status.isGranted &&
        !status.isPermanentlyDenied &&
        !status.isRestricted) {
      status = await Permission.camera.request();
    }
    return status;
  }

  Future<void> _resumeCameraAfterSettings() async {
    final status = await Permission.camera.status;
    if (status.isGranted && mounted) {
      await _openPatientQrScanner();
    }
  }

  Future<void> _showCameraPermissionDialog({required bool blocked}) async {
    if (!mounted) return;
    final action = await showDialog<String>(
      context: _navigatorContext,
      builder: (dialogContext) => AlertDialog(
        title: Text(_t.text('cameraPermissionTitle')),
        content: Text(
          _t.text(
            blocked ? 'cameraPermissionSettings' : 'cameraPermissionNeeded',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, 'close'),
            child: Text(_t.text('close')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, 'demo'),
            child: Text(_t.text('useDemoCard')),
          ),
          if (!blocked)
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, 'retry'),
              child: Text(_t.text('tryAgain')),
            ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, 'settings'),
            child: Text(_t.text('openAppSettings')),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (action == 'demo') {
      _applyPatientQrPayload(_demoPatientQrPayload);
    } else if (action == 'retry') {
      await _scanPatientCard();
    } else if (action == 'settings') {
      _waitingForCameraSettings = true;
      final opened = await openAppSettings();
      if (!opened && mounted) {
        _waitingForCameraSettings = false;
        _showMessage(_t.text('cameraPermissionSettings'));
      }
    }
  }

  Future<void> _openPatientQrScanner() async {
    if (!mounted) return;

    try {
      final rawValue = await Navigator.of(_navigatorContext).push<String>(
        MaterialPageRoute(
          builder: (_) => PatientQrScanner(
            title: _t.text('scanPatientQr'),
            demoLabel: _t.text('useDemoCard'),
            retryLabel: _t.text('tryAgain'),
            cameraErrorLabel: _t.text('cameraUnavailableShort'),
            checkingLabel: _t.text('cameraChecking'),
            permissionNeededLabel: _t.text('cameraPermissionNeeded'),
            permissionSettingsLabel: _t.text('cameraPermissionSettings'),
            settingsLabel: _t.text('openAppSettings'),
            demoPayload: _demoPatientQrPayload,
            pasteLabel: _t.text('pasteQrPayload'),
          ),
        ),
      );
      if (!mounted || rawValue == null) return;
      if (!_applyPatientQrPayload(rawValue)) {
        await _showInvalidQrDialog();
      }
    } on PlatformException catch (error) {
      _showMessage(
        _t.fill('cameraUnavailable', {'error': error.message ?? ''}),
      );
    } on MissingPluginException {
      _showMessage(_t.text('cameraUnavailableShort'));
    } on Object catch (error) {
      _showMessage(_t.fill('cameraUnavailable', {'error': '$error'}));
    }
  }

  bool _applyPatientQrPayload(String rawValue) {
    try {
      final payload = PatientQrPayload.parse(rawValue);
      final bloodGroup = payload.bloodGroup?.toUpperCase().replaceAll(' ', '');
      final matchedBlood = _bloodGroups.where(
        (group) => group.toUpperCase() == bloodGroup,
      );
      final hasInsurance =
          payload.scheme?.trim().isNotEmpty == true ||
          payload.eligibleSchemes.isNotEmpty ||
          payload.appliedSchemes.isNotEmpty;
      setState(() {
        _patientId = payload.patientId;
        _patientName = payload.name;
        _patientAge = payload.age;
        _eligibleSchemes = payload.eligibleSchemes;
        _appliedSchemes = payload.appliedSchemes;
        _insuranceAvailable = hasInsurance;
        _patientProfileIsLive = false;
        if (matchedBlood.isNotEmpty) _blood = matchedBlood.first;
      });
      if (payload.patientId != null) unawaited(_syncPatientProfile(payload));
      return true;
    } on FormatException {
      return false;
    }
  }

  Future<void> _showInvalidQrDialog() async {
    if (!mounted) return;
    final retry = await showDialog<bool>(
      context: _navigatorContext,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Invalid or Expired QR Code'),
        content: const Text('Scan another patient card or paste a QR payload.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(_t.text('close')),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.pop(dialogContext, true),
            icon: const Icon(Icons.refresh_rounded),
            label: Text(_t.text('tryAgain')),
          ),
        ],
      ),
    );
    if (retry == true && mounted) await _openPatientQrScanner();
  }

  Future<void> _syncPatientProfile(PatientQrPayload embedded) async {
    final base = _pranaCareApiUrl.trim().replaceAll(RegExp(r'/+$'), '');
    if (base.isEmpty || embedded.patientId == null) return;
    try {
      final uri = Uri.parse(
        '$base/api/patient/${Uri.encodeComponent(embedded.patientId!)}/profile',
      );
      final response = await _patientHttpClient
          .get(uri, headers: const {'Accept': 'application/json'})
          .timeout(const Duration(seconds: 3));
      if (response.statusCode != 200 ||
          !mounted ||
          _patientId != embedded.patientId) {
        return;
      }
      final root = jsonDecode(response.body);
      final profile = root is Map && root['profile'] is Map
          ? root['profile']
          : root;
      if (profile is! Map) return;
      final live = PatientQrPayload.parse(jsonEncode(profile));
      setState(() {
        _patientName = live.name ?? embedded.name;
        _patientAge = live.age ?? embedded.age;
        _blood = (live.bloodGroup ?? embedded.bloodGroup ?? _blood)
            .toUpperCase()
            .replaceAll(' ', '');
        _eligibleSchemes = live.eligibleSchemes.isEmpty
            ? embedded.eligibleSchemes
            : live.eligibleSchemes;
        _appliedSchemes = live.appliedSchemes.isEmpty
            ? embedded.appliedSchemes
            : live.appliedSchemes;
        _insuranceAvailable =
            live.scheme?.trim().isNotEmpty == true ||
            _eligibleSchemes.isNotEmpty ||
            _appliedSchemes.isNotEmpty;
        _patientProfileIsLive = true;
      });
    } on Object {
      // Offline QR values remain authoritative if the optional request fails.
    }
  }

  Widget _sensorControl() => Row(
    children: [
      Expanded(
        child: InkWell(
          borderRadius: BorderRadius.circular(24),
          onTap: _toggleSensor,
          child: Container(
            constraints: const BoxConstraints(minHeight: 52),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: _isBleConnected ? _greenTint : _card,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(
                color: _isBleConnected ? _green : _border,
                width: 1.5,
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  _isBleConnected
                      ? Icons.bluetooth_connected
                      : Icons.bluetooth_disabled,
                  color: _isBleConnected ? _green : _muted,
                  size: 20,
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    _t.text(_isBleConnected ? 'sensorConnected' : 'sensorOff'),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: _isBleConnected ? _green : _muted,
                      fontSize: 15,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      const SizedBox(width: 8),
      OutlinedButton.icon(
        onPressed: _isBleConnected ? _testBeep : null,
        icon: const Icon(Icons.notifications_active_outlined, size: 18),
        label: Text(_t.text('testBeep')),
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 52),
          foregroundColor: _teal,
          side: const BorderSide(color: _border),
          textStyle: const TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
    ],
  );

  Widget _sensorHardwareStatus() {
    final connected = _isSensorHardwareConnected;
    final color = connected == null
        ? _amber
        : connected
        ? _green
        : _red;
    final background = connected == null
        ? _amberTint
        : connected
        ? _greenTint
        : _redTint;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color, width: 1.5),
      ),
      child: Row(
        children: [
          Icon(
            connected == null
                ? Icons.hourglass_top_rounded
                : connected
                ? Icons.check_circle_rounded
                : Icons.warning_rounded,
            color: color,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              _t.text(
                connected == null
                    ? 'sensorHardwareWaiting'
                    : connected
                    ? 'sensorHardwareConnected'
                    : 'sensorHardwareNotDetected',
              ),
              style: TextStyle(
                color: color,
                fontSize: 14,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<NearbyBleDevice?> _showNearbyDevicePicker() async {
    try {
      return await showModalBottomSheet<NearbyBleDevice>(
        context: _navigatorContext,
        isScrollControlled: true,
        backgroundColor: _background,
        showDragHandle: true,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(PranaDriveTheme.radiusSheet),
          ),
        ),
        builder: (_) => _BleDevicePickerSheet(
          service: _bleService,
          title: _t.text('selectSensorDevice'),
          checkingLabel: _t.text('checkingBluetoothPermissions'),
          scanningLabel: _t.text('scanningDevices'),
          noDevicesLabel: _t.text('noNearbyDevices'),
          closeLabel: _t.text('close'),
          connectLabel: _t.text('sensorConnecting'),
          settingsLabel: _t.text('openAppSettings'),
          errorMessage: _bleErrorMessage,
          onError: _showMessage,
          onOpenSettings: _openBluetoothSettings,
          pranaDriveLabel: _t.text('pranaDriveDevice'),
          recommendedSensorLabel: _t.text('recommendedSensorNode'),
          connectRecommendedLabel: _t.text('connectPranaDrive'),
          connectingRecommendedLabel: _t.text('connectingPranaDrive'),
          deviceIdLabel: _t.text('deviceId'),
          signalStrengthLabel: _t.text('signalStrength'),
          scanFailedLabel: _t.text('scanFailed'),
          adapterLabel: _t.text('adapterStatus'),
          locationServiceLabel: _t.text('locationServicesStatus'),
          scanStateLabel: _t.text('scanState'),
          scanningNowLabel: _t.text('scanningNow'),
          scanIdleLabel: _t.text('scanIdle'),
          enabledLabel: _t.text('enabled'),
          disabledLabel: _t.text('disabled'),
          turnOnBluetoothLabel: _t.text('turnOnBluetooth'),
          retryScanLabel: _t.text('retryScan'),
          scanPermissionLabel: _t.text('bluetoothScanPermission'),
          connectPermissionLabel: _t.text('bluetoothConnectPermission'),
          locationPermissionLabel: _t.text('locationPermission'),
          turnOnLocationLabel: _t.text('turnOnLocation'),
          knownDevicesLabel: _t.text('knownDevices'),
          rssiUnavailableLabel: _t.text('rssiUnavailable'),
          onOpenLocationSettings: _openLocationSettings,
        ),
      );
    } finally {
      await _bleService.stopScan();
    }
  }

  Future<void> _toggleSensor() async {
    try {
      if (_isBleConnected) {
        await _bleService.disconnect();
        return;
      }
      if (!_bleService.isSupported) {
        _showMessage(_t.text('bluetoothAndroidOnly'));
        return;
      }

      final selectedDevice = await _showNearbyDevicePicker();
      if (selectedDevice == null) return;
      if (mounted) {
        setState(() {
          _isBleConnected = true;
          _sensorVitals = _bleService.latestVitals;
          _isSensorHardwareConnected =
              _bleService.latestVitals?.isSensorHardwareConnected;
        });
      }
    } on BluetoothPermissionDeniedException catch (error) {
      if (mounted) {
        await _showBluetoothPermissionDialog(
          permanentlyDenied: error.permanentlyDenied,
        );
      }
    } on Object catch (error) {
      if (mounted) _showMessage(_bleErrorMessage(error));
    }
  }

  Future<void> _showBluetoothPermissionDialog({
    required bool permanentlyDenied,
  }) async {
    final openSettings = await showDialog<bool>(
      context: _navigatorContext,
      builder: (dialogContext) => AlertDialog(
        title: Text(_t.text('sensorPermissionNeeded')),
        content: Text(
          _t.text(
            permanentlyDenied
                ? 'sensorPermissionSettings'
                : 'sensorPermissionDenied',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(_t.text('close')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(_t.text('openAppSettings')),
          ),
        ],
      ),
    );
    if (openSettings == true) await _openBluetoothSettings();
  }

  Future<void> _openBluetoothSettings() async {
    try {
      final opened = await openAppSettings();
      if (!opened && mounted) {
        _showMessage(_t.text('sensorPermissionSettings'));
      }
    } on Object catch (error) {
      if (mounted) _showMessage(_bleErrorMessage(error));
    }
  }

  Future<void> _openLocationSettings() async {
    try {
      final opened = await Geolocator.openLocationSettings();
      if (!opened && mounted) {
        _showMessage(_t.text('locationServicesDisabled'));
      }
    } on PlatformException catch (error) {
      if (mounted) {
        _showMessage(
          _t.fill('sensorError', {'error': error.message ?? '$error'}),
        );
      }
    } on MissingPluginException {
      if (mounted) _showMessage(_t.text('locationServicesDisabled'));
    } on Object catch (error) {
      if (mounted) _showMessage(_bleErrorMessage(error));
    }
  }

  String _bleErrorMessage(Object error) => switch (error) {
    BluetoothPoweredOffException() => _t.text('bluetoothPoweredOff'),
    BluetoothLocationServicesDisabledException() => _t.text(
      'locationServicesDisabled',
    ),
    BluetoothPermissionDeniedException(permanentlyDenied: true) => _t.text(
      'sensorPermissionSettings',
    ),
    BluetoothPermissionDeniedException() => _t.text('sensorPermissionDenied'),
    UnsupportedError() => _t.text('bluetoothAndroidOnly'),
    MissingPluginException() => _t.text('bluetoothAndroidOnly'),
    _ => _t.fill('sensorError', {'error': '$error'}),
  };

  void _onSensorVitals(SensorVitals vitals) {
    if (!mounted) return;
    setState(() {
      _sensorVitals = vitals;
      _isSensorHardwareConnected = vitals.isSensorHardwareConnected;
      if (vitals.triage != null && vitals.triage != _lastSensorTriage) {
        _lastSensorTriage = vitals.triage;
        _sensorUrgencyPreset = vitals.triage;
      }
    });
  }

  Future<void> _testBeep() async {
    try {
      await _bleService.triggerBuzzer();
    } on StateError catch (error) {
      _showMessage(_t.fill('sensorError', {'error': '$error'}));
    } on FlutterBluePlusException catch (error) {
      _showMessage(_t.fill('sensorError', {'error': '$error'}));
    } on MissingPluginException {
      _showMessage(_t.text('bluetoothAndroidOnly'));
    } on PlatformException catch (error) {
      _showMessage(
        _t.fill('sensorError', {'error': error.message ?? '$error'}),
      );
    }
  }

  void _showMessage(String message) {
    if (!mounted) return;
    final messenger = _scaffoldMessengerKey.currentState;
    if (messenger == null) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: StateError('The Bluetooth status banner is unavailable'),
          context: ErrorDescription('while displaying: $message'),
        ),
      );
      return;
    }
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  void _openHospitalStatusPanel() {
    showModalBottomSheet<void>(
      context: _navigatorContext,
      isScrollControlled: true,
      backgroundColor: _background,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, refreshPanel) => SafeArea(
          child: FractionallySizedBox(
            heightFactor: 0.9,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          _t.text('hospitalDeskTitle'),
                          style: const TextStyle(
                            color: _ink,
                            fontSize: 20,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: _t.text('close'),
                        onPressed: () => Navigator.pop(sheetContext),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      _t.text('hospitalDeskSubtitle'),
                      style: const TextStyle(color: _muted, fontSize: 14),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: ListView.separated(
                    padding: const EdgeInsets.all(12),
                    itemCount: _hospitals.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (context, index) {
                      final hospital = _hospitals[index];
                      return _cardContent(
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              hospital.name,
                              style: const TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                            const SizedBox(height: 8),
                            _readinessDropdown(
                              label: _t.text('bed'),
                              value: hospital.bedStatus,
                              onChanged: (value) {
                                _updateHospitalStatus(hospital, 'bed', value);
                              },
                            ),
                            _readinessDropdown(
                              label: _t.text('oxygenLabel'),
                              value: hospital.oxygenStatus,
                              onChanged: (value) {
                                _updateHospitalStatus(
                                  hospital,
                                  'oxygen',
                                  value,
                                );
                              },
                            ),
                            _readinessDropdown(
                              label: _t.text('blood'),
                              value: hospital.bloodStatus,
                              onChanged: (value) {
                                _updateHospitalStatus(hospital, 'blood', value);
                              },
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _primaryButton(
                        '${_t.text('loadDemoStatus')} • ${_t.text('demoTag')}',
                        color: _green,
                        onPressed: () {
                          if (!_loadDemoStatuses()) refreshPanel(() {});
                        },
                      ),
                      const SizedBox(height: 8),
                      OutlinedButton(
                        onPressed: _testReroute,
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size.fromHeight(58),
                          foregroundColor: _amber,
                          side: const BorderSide(color: _amber, width: 1.5),
                        ),
                        child: Text(
                          _t.text('testRerouteDemo'),
                          style: const TextStyle(fontWeight: FontWeight.w900),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _readinessDropdown({
    required String label,
    required HospitalReadiness value,
    required ValueChanged<HospitalReadiness> onChanged,
  }) => DropdownButtonFormField<HospitalReadiness>(
    key: ValueKey('${label}_$value'),
    initialValue: value,
    decoration: InputDecoration(
      labelText: label,
      isDense: true,
      border: const OutlineInputBorder(),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    ),
    items: [
      DropdownMenuItem<HospitalReadiness>(
        value: HospitalReadiness.ready,
        child: Text(_t.text('readyStatus')),
      ),
      DropdownMenuItem<HospitalReadiness>(
        value: HospitalReadiness.notReady,
        child: Text(_t.text('notReadyStatus')),
      ),
      DropdownMenuItem<HospitalReadiness>(
        value: HospitalReadiness.unknown,
        child: Text(_t.text('statusUnknownOption')),
      ),
    ],
    onChanged: (next) {
      unawaited(HapticFeedback.lightImpact());
      if (next != null) onChanged(next);
    },
  );

  void _updateHospitalStatus(
    HospitalTarget hospital,
    String resource,
    HospitalReadiness value,
  ) {
    final oldRoute = _activeRoute;
    switch (resource) {
      case 'bed':
        hospital.bedStatus = value;
        break;
      case 'oxygen':
        hospital.oxygenStatus = value;
        break;
      case 'blood':
        hospital.bloodStatus = value;
        break;
    }
    final routes = _routeData?.allRoutes ?? const <CandidateRoute>[];
    final updatedRoutes = _optimizeRoutes(routes);
    final nextRoute = updatedRoutes.activeRoute;
    setState(() {
      _routeData = updatedRoutes;
      if (nextRoute != null) _selectedHospitalId = nextRoute.hospital.id;
    });

    if (oldRoute != null &&
        (nextRoute == null || nextRoute.hospital.id != oldRoute.hospital.id)) {
      final reasonKey = resource == 'bed' && value == HospitalReadiness.notReady
          ? 'reasonBedNotReady'
          : resource == 'oxygen' && value == HospitalReadiness.notReady
          ? 'reasonOxygenNotReady'
          : 'reasonStatusChanged';
      _completeRouteChange(
        data: updatedRoutes,
        previous: oldRoute,
        reasonKey: reasonKey,
        blockedRoute: null,
        closePanel: true,
      );
    }
    unawaited(_saveRuralCache());
  }

  bool _loadDemoStatuses() {
    final oldRoute = _activeRoute;
    _routeEngine.applyDemoReadyStatuses(_hospitals);
    final updatedRoutes = _optimizeRoutes(
      _routeData?.allRoutes ?? const <CandidateRoute>[],
    );
    final nextRoute = updatedRoutes.activeRoute;
    setState(() {
      _routeData = updatedRoutes;
      if (nextRoute != null) _selectedHospitalId = nextRoute.hospital.id;
    });
    if (oldRoute != null &&
        nextRoute != null &&
        nextRoute.hospital.id != oldRoute.hospital.id) {
      _completeRouteChange(
        data: updatedRoutes,
        previous: oldRoute,
        reasonKey: 'reasonStatusChanged',
        blockedRoute: null,
        closePanel: true,
      );
      return true;
    }
    unawaited(_saveRuralCache());
    return false;
  }

  void _testReroute() {
    final data = _routeData;
    final active = _activeRoute;
    if (data == null || active == null) {
      _showMessage(_t.text('rerouteUnavailable'));
      return;
    }
    _routeEngine.blockRoute(active);
    final updated = _optimizeRoutes(data.allRoutes);
    _completeRouteChange(
      data: updated,
      previous: active,
      reasonKey: 'reasonBlocked',
      blockedRoute: active,
      closePanel: true,
    );
  }

  void _completeRouteChange({
    required RouteOptimizationResult data,
    required CandidateRoute previous,
    required String reasonKey,
    required CandidateRoute? blockedRoute,
    CandidateRoute? preferredRoute,
    bool closePanel = false,
  }) {
    final nextRoute = preferredRoute ?? data.activeRoute;
    setState(() {
      _previousRoute = previous;
      _blockedRoute = blockedRoute;
      _routeChangeReasonKey = reasonKey;
      _routeData = data;
      _selectedRouteId = nextRoute?.id;
      _selectedHospitalId = nextRoute?.hospital.id;
      _screen = 5;
    });
    _vehicleAnimationController.stop();
    _stopLiveLocationUpdates();
    unawaited(_saveRuralCache());
    if (closePanel) _navigatorKey.currentState?.pop();

    final winner = nextRoute;
    final phrase = winner == null
        ? _t.text('noRoutesLeft')
        : _t.fill('voiceRouteChanged', {
            'hospital': winner.hospital.name,
            'minutes': _eta(winner.durationMinutes),
            'road': winner.summary,
            'reason': _t.text(reasonKey),
          });
    unawaited(_announceRouteChange(phrase));
  }

  Future<void> _announceRouteChange(String phrase) async {
    final actions = <Future<void>>[
      _voice.announceRouteChange(phrase, languageCode: _languageCode),
    ];
    if (_isBleConnected) actions.add(_beepForRouteChange());
    await Future.wait(actions);
  }

  Future<void> _beepForRouteChange() async {
    try {
      await _bleService.triggerBuzzer();
    } on StateError catch (error) {
      _showMessage(_t.fill('sensorError', {'error': '$error'}));
    } on FlutterBluePlusException catch (error) {
      _showMessage(_t.fill('sensorError', {'error': '$error'}));
    } on MissingPluginException {
      _showMessage(_t.text('bluetoothAndroidOnly'));
    } on PlatformException catch (error) {
      _showMessage(
        _t.fill('sensorError', {'error': error.message ?? '$error'}),
      );
    }
  }

  Widget _vitalsCard() => _cardContent(
    Column(
      children: [
        if (_sensorUrgencyPreset != null)
          Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _statusPill(
                '${_t.text('sensorTriage')}: $_sensorUrgencyPreset',
                _red,
                _redTint,
              ),
            ),
          ),
        Row(
          children: [
            Expanded(
              child: Text(
                _sensorVitalsLine(
                  label: _t.text('heartRate'),
                  mockValue: _t.text('heartValue'),
                  liveValue: _sensorVitals?.heartRate.toString(),
                ),
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
            Text(
              _sensorVitalsLine(
                label: _t.text('oxygen'),
                mockValue: _t.text('oxygenValue'),
                liveValue: _sensorVitals?.oxygen.toString(),
                suffix: '%',
              ),
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
            ),
          ],
        ),
        if (_isBleConnected && _sensorVitals?.perfusion != null)
          Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                '${_t.text('perfusion')}: '
                '${_sensorVitals!.perfusion!.toStringAsFixed(2)}',
                style: const TextStyle(
                  color: _muted,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        if (_isBleConnected && _sensorVitals?.fingerDetected != true)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                _t.text(
                  _sensorVitals == null ? 'sensorWaiting' : 'placeFinger',
                ),
                style: const TextStyle(
                  color: _amber,
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
        const SizedBox(height: 10),
        SizedBox(
          height: 34,
          width: double.infinity,
          child: CustomPaint(painter: _PulsePainter()),
        ),
      ],
    ),
  );

  String _sensorVitalsLine({
    required String label,
    required String mockValue,
    required String? liveValue,
    String suffix = '',
  }) {
    final value = _isBleConnected
        ? _sensorVitals?.fingerDetected == true
              ? '$liveValue$suffix'
              : '—'
        : mockValue;
    return '$label: $value';
  }

  void _onVehicleAnimationTick() {
    final route = _activeRoute;
    if (!mounted || _screen != 4 || !_demoMovement || route == null) return;
    _updateVehicleProgress(route, _vehicleAnimationController.value);
  }

  void _updateVehicleProgress(CandidateRoute route, double progress) {
    final position = _positionOnRoute(route.points, progress);
    final bearing = _bearingOnRoute(route.points, progress);
    if (!_hasVehicleBearing) {
      _vehicleBearing = bearing;
      _hasVehicleBearing = true;
    } else {
      final difference = ((bearing - _vehicleBearing + 540) % 360) - 180;
      _vehicleBearing = (_vehicleBearing + difference * 0.18 + 360) % 360;
    }
    _vehicleProgress = progress;
    if (_followAmbulance) {
      _mapController.move(position, _mapController.camera.zoom);
    }
  }

  Future<void> _startLiveLocationUpdates() async {
    await _locationSubscription?.cancel();
    if (!mounted || _screen != 4) return;
    _locationSubscription =
        Geolocator.getPositionStream(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.high,
            distanceFilter: 5,
          ),
        ).listen(
          _onLivePosition,
          onError: (Object error, StackTrace stackTrace) {
            if (mounted) _showMessage(_t.text('locationUpdatesFailed'));
          },
        );
  }

  void _onLivePosition(Position position) {
    if (!mounted || _screen != 4 || _demoControlsUsed) return;
    final route = _activeRoute;
    final location = LatLng(position.latitude, position.longitude);
    if (route == null || route.points.length < 2) return;
    _demoMovement = false;
    _vehicleAnimationController.stop();
    final progress = _progressAlongRoute(route.points, location);
    final bearing = position.speed >= 1 && position.heading.isFinite
        ? position.heading
        : _bearingOnRoute(route.points, progress);
    if (!_hasVehicleBearing) {
      _vehicleBearing = bearing;
      _hasVehicleBearing = true;
    } else {
      final difference = ((bearing - _vehicleBearing + 540) % 360) - 180;
      _vehicleBearing = (_vehicleBearing + difference * 0.25 + 360) % 360;
    }
    setState(() {
      _livePosition = location;
      _liveSpeedKmh = position.speed.isFinite && position.speed > 0
          ? position.speed * 3.6
          : 0;
      _vehicleProgress = progress;
    });
    if (_followAmbulance) {
      _mapController.move(location, _mapController.camera.zoom);
    }
  }

  void _toggleDemoMovement() {
    setState(() {
      _demoControlsUsed = true;
      _demoMovement = !_demoMovement;
      if (_demoMovement) _livePosition = null;
    });
    if (_demoMovement) {
      if (_vehicleAnimationController.value >= 1) {
        _vehicleAnimationController.value = 0;
      }
      _vehicleAnimationController.forward();
    } else {
      _vehicleAnimationController.stop();
    }
  }

  void _resetDemoMovement() {
    setState(() {
      _demoControlsUsed = true;
      _demoMovement = false;
      _vehicleProgress = 0;
      _livePosition = null;
      _hasVehicleBearing = false;
    });
    _vehicleAnimationController
      ..stop()
      ..value = 0;
    final route = _activeRoute;
    if (route != null) _updateVehicleProgress(route, 0);
  }

  void _findRoute() {
    if (_condition == null) {
      _showMessage(_t.text('selectEmergencyCondition'));
      return;
    }
    final cachedPreview = _cachedRouteData == null
        ? null
        : _optimizeRoutes(_cachedRouteData!.allRoutes);
    setState(() {
      _screen = 3;
      _vehicleProgress = 0;
      _livePosition = null;
      _demoMovement = true;
      _demoControlsUsed = false;
      _followAmbulance = false;
      _routeData =
          cachedPreview ??
          RouteOptimizationResult(
            allRoutes: const [],
            bestQualifiedRoute: null,
            fallbackRoute: null,
            statusMessage: _t.text('liveUnavailable'),
          );
    });
    unawaited(_refreshRoutes());
    unawaited(_loadPranaGridResources());
  }

  Future<void> _refreshRoutes() async {
    setState(() {
      _loadingRoutes = true;
      _routesError = null;
    });
    LatLng? requestedOrigin;
    try {
      final phoneLocation = await _readAmbulanceLocation();
      final sensorVitals = _bleService.latestVitals;
      final sensorLatitude = sensorVitals?.latitude;
      final sensorLongitude = sensorVitals?.longitude;
      final sensorLocation =
          sensorLatitude != null &&
              sensorLongitude != null &&
              sensorLatitude >= -90 &&
              sensorLatitude <= 90 &&
              sensorLongitude >= -180 &&
              sensorLongitude <= 180
          ? LatLng(sensorLatitude, sensorLongitude)
          : null;
      final origin =
          phoneLocation ?? sensorLocation ?? RouteEngine.defaultOrigin;
      requestedOrigin = origin;
      final routes = await _routeEngine.fetchAllHospitalRoutes(
        origin: origin,
        hospitals: _hospitals,
      );
      final result = _optimizeRoutes(routes);
      if (!mounted) return;
      setState(() {
        _origin = origin;
        _cachedRouteOrigin = origin;
        _usingFallbackOrigin = phoneLocation == null && sensorLocation == null;
        _routeData = result;
        _cachedRouteData = result;
        _routesUpdatedAt = DateTime.now();
        _selectedHospitalId = result.activeRoute?.hospital.id;
        _connectivityOnline = true;
        _usingRuralCache = false;
        _vehicleProgress = 0;
        _livePosition = phoneLocation;
        _liveSpeedKmh = 0;
        _hasVehicleBearing = false;
        if (phoneLocation != null && !_demoControlsUsed) _demoMovement = false;
      });
      _vehicleAnimationController
        ..stop()
        ..value = 0;
      if (phoneLocation == null && _demoMovement) {
        _vehicleAnimationController.forward();
      } else if (phoneLocation != null) {
        unawaited(_startLiveLocationUpdates());
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _mapController.move(_origin, 12.2);
      });
      await _saveRuralCache();
      if (result.activeRoute case final route?) {
        unawaited(_announceMatchedHospital(route));
      }
    } on RouteFetchException {
      if (mounted) {
        final cachedRoutes =
            _cachedRouteData?.allRoutes ?? const <CandidateRoute>[];
        final cacheOrigin = _cachedRouteOrigin;
        final hasCachedRoutes =
            cachedRoutes.isNotEmpty &&
            cacheOrigin != null &&
            requestedOrigin != null &&
            _distanceMeters(cacheOrigin, requestedOrigin) <= 500;
        final offlineRoutes = hasCachedRoutes
            ? cachedRoutes
                  .map((route) => route.withSource('offline_cache'))
                  .toList()
            : const <CandidateRoute>[];
        final offlineResult = hasCachedRoutes
            ? _optimizeRoutes(offlineRoutes)
            : null;
        setState(() {
          _connectivityOnline = false;
          _usingRuralCache = hasCachedRoutes;
          _routesError = hasCachedRoutes ? null : 'liveUnavailable';
          if (hasCachedRoutes) {
            _routeData = offlineResult;
            _cachedRouteData = offlineResult;
            _selectedHospitalId = _routeData?.activeRoute?.hospital.id;
          } else {
            _routeData = null;
            _selectedHospitalId = null;
          }
        });
      }
    } finally {
      if (mounted) setState(() => _loadingRoutes = false);
    }
  }

  Future<LatLng?> _readAmbulanceLocation() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) return null;
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        return null;
      }
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 8),
        ),
      );
      return LatLng(position.latitude, position.longitude);
    } on LocationServiceDisabledException {
      return null;
    } on PermissionDeniedException {
      return null;
    } on TimeoutException {
      return null;
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  CandidateRoute? _routeForHospital(
    RouteOptimizationResult data,
    HospitalTarget hospital,
  ) {
    for (final route in data.allRoutes) {
      if (route.hospital.id == hospital.id) return route;
    }
    return null;
  }

  RouteOptimizationResult _optimizeRoutes(List<CandidateRoute> routes) =>
      _routeEngine.optimizeRoutes(
        routes: routes,
        hospitals: _hospitals,
        condition: _condition,
        bloodGroup: _blood,
        insuranceSchemes: _insuranceRequirements,
        insuranceRequired: _insuranceAvailable,
      );

  CandidateRoute? _nextQualifiedHospitalRoute(
    RouteOptimizationResult data,
    CandidateRoute best,
  ) {
    for (final route in data.allRoutes) {
      if (route.hospital.id != best.hospital.id && route.hospital.isQualified) {
        return route;
      }
    }
    return null;
  }

  String _eta(double minutes) => minutes.round().toString();

  String _updatedClock() {
    final value = _routesUpdatedAt;
    if (value == null) return '--:--';
    return '${value.hour.toString().padLeft(2, '0')}:'
        '${value.minute.toString().padLeft(2, '0')}';
  }

  Widget _routesUnavailableAlert() => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: _redTint,
      borderRadius: BorderRadius.circular(PranaDriveTheme.radiusCard),
      border: Border.all(color: _red, width: 2),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          _t.text('liveUnavailable'),
          style: const TextStyle(
            color: _red,
            fontSize: 17,
            fontWeight: FontWeight.w900,
          ),
        ),
        const SizedBox(height: 10),
        _primaryButton(
          _t.text('retry'),
          onPressed: () => unawaited(_refreshRoutes()),
          color: _red,
        ),
      ],
    ),
  );

  List<HospitalTarget> _matchedHospitalTargets(RouteOptimizationResult data) {
    final routedIds = data.allRoutes.map((route) => route.hospital.id).toSet();
    return [
      ...data.allRoutes.map((route) => route.hospital),
      ..._schemeFilteredHospitals.where(
        (hospital) => !routedIds.contains(hospital.id),
      ),
    ];
  }

  Widget _matchedHospitalsScreen() {
    final data = _routeData ?? _cachedRouteData;
    final cardData =
        data ??
        RouteOptimizationResult(
          allRoutes: const [],
          bestQualifiedRoute: null,
          fallbackRoute: null,
        );
    final condition = _condition;
    final active = _activeRoute ?? data?.activeRoute;
    final matches = data == null
        ? _schemeFilteredHospitals
        : _matchedHospitalTargets(data);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 8),
        if (condition != null) ...[
          _heading(_t.text(condition.translationKey)),
          const SizedBox(height: 6),
          Text(
            _t.text(condition.requirementsTranslationKey),
            style: const TextStyle(color: _muted, fontWeight: FontWeight.w700),
          ),
        ],
        const SizedBox(height: 12),
        if (_loadingRoutes) const LinearProgressIndicator(color: _teal),
        if (_connectivityOnline == false && _usingRuralCache)
          _statusPill(_t.text('offlineCacheStatus'), _amber, _amberTint),
        _pranaGridDeliveryPill(),
        SizedBox(
          height: 310,
          child: _map(data: data, activeRoute: active, showVehicle: true),
        ),
        if (active != null) ...[
          const SizedBox(height: 10),
          _roadBlockedButton(active),
        ],
        const SizedBox(height: 12),
        if (matches.isNotEmpty) ...[
          _heading(_t.text('nearbyHospitals')),
          const SizedBox(height: 8),
          for (final hospital in matches) ...[
            _hospitalCard(cardData, hospital, compactList: true),
            const SizedBox(height: 12),
          ],
          const SizedBox(height: 12),
          if (active != null)
            _primaryButton(
              _t.text('startNavigation'),
              color: _green,
              onPressed: () {
                _selectedHospitalId = active.hospital.id;
                _selectedRouteId = active.id;
                _setScreen(4);
              },
            ),
        ] else if (!_loadingRoutes) ...[
          _cardContent(
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  _t.text('noConditionHospitalMatch'),
                  style: const TextStyle(
                    color: _red,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  _t.text('resourceSnapshotWarning'),
                  style: const TextStyle(color: _muted),
                ),
                const SizedBox(height: 8),
                for (final hospital in _hospitals)
                  if (data?.rejectedHospitals[hospital.id] case final reason?)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 5),
                      child: _statusPill(
                        '${hospital.shortName} • ${_t.text('skipped')}: $reason',
                        _red,
                        _redTint,
                      ),
                    ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: _loadingRoutes ? null : () => unawaited(_refreshRoutes()),
          icon: const Icon(Icons.refresh_rounded),
          label: Text(_t.text('refreshRoutes')),
        ),
      ],
    );
  }

  Future<void> _announceMatchedHospital(CandidateRoute route) async {
    final hospital = route.hospital;
    final reasons = <String>[];
    if ((hospital.icuBedsAvailable ?? 0) > 0) {
      reasons.add(_t.text('icuAvailable'));
    }
    if (hospital.oxygenAvailable == true) {
      reasons.add(_t.text('oxygenAvailable'));
    }
    if ((hospital.ventilatorsAvailable ?? 0) > 0) {
      reasons.add(_t.text('ventilatorAvailable'));
    }
    reasons.addAll(hospital.specialistsOnDuty);
    if (hospital.acceptedSchemes.any(
      (scheme) => _insuranceRequirements.any(
        (required) => required.toLowerCase() == scheme.toLowerCase(),
      ),
    )) {
      reasons.add(_t.text('insuranceAccepted'));
    }
    await _voice.speakInLanguage(
      _t.fill('voiceMatchedHospital', {
        'hospital': hospital.name,
        'reason': reasons.isEmpty
            ? _t.text('conditionResourcesMatched')
            : reasons.join(', '),
        'eta': _eta(route.durationMinutes),
      }),
      _languageCode,
    );
  }

  Widget _driveScreen() {
    final data = _routeData;
    final active = _activeRoute;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            _statusPill(
              _t.text(
                _connectivityOnline == true
                    ? 'onlineCacheStatus'
                    : _connectivityOnline == false && _usingRuralCache
                    ? 'offlineCacheStatus'
                    : _connectivityOnline == false
                    ? 'offlineNoCacheStatus'
                    : 'checkingCacheStatus',
              ),
              _connectivityOnline == true
                  ? _green
                  : _connectivityOnline == false
                  ? _amber
                  : _muted,
              _connectivityOnline == true
                  ? _greenTint
                  : _connectivityOnline == false
                  ? _amberTint
                  : _border,
            ),
            if (_trafficOverlay && _hasLiveTraffic(_activeRoute)) ...[
              _statusPill(
                _trafficStatusText(_activeRoute!),
                _teal,
                PranaDriveTheme.elevatedSurface,
              ),
              _trafficLegend(),
            ],
          ],
        ),
        Align(
          alignment: Alignment.centerRight,
          child: ActionChip(
            avatar: const Icon(Icons.local_hospital_outlined, size: 18),
            label: Text(_t.text('hospitalStatus')),
            onPressed: _openHospitalStatusPanel,
            side: const BorderSide(color: _border),
            backgroundColor: _card,
            labelStyle: const TextStyle(
              color: _teal,
              fontSize: 14,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        const SizedBox(height: 10),
        if (_routesError != null) ...[
          _routesUnavailableAlert(),
          const SizedBox(height: 10),
        ],
        SizedBox(
          height: 360,
          child: AnimatedBuilder(
            animation: _vehicleAnimationController,
            builder: (context, _) => _map(
              data: data,
              activeRoute: active,
              blockedRoute: _blockedRoute,
              showVehicle: true,
            ),
          ),
        ),
        const SizedBox(height: 10),
        _signalClearanceControls(),
        _pranaGridDeliveryPill(),
        if (active != null) ...[
          const SizedBox(height: 10),
          AnimatedBuilder(
            animation: _vehicleAnimationController,
            builder: (context, _) => _routeGuidancePanel(active),
          ),
          const SizedBox(height: 6),
          _routeAlternatives(active),
        ],
        if (_voiceListening || _voiceTranscript.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Row(
              children: [
                Icon(
                  Icons.graphic_eq_rounded,
                  color: _voiceListening ? _red : _teal,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _voiceTranscript.isEmpty
                        ? _t.text('micListening')
                        : _voiceTranscript,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: _voiceListening ? _red : _muted,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
        if (_usingFallbackOrigin && _routesError == null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              _t.text('fallbackOrigin'),
              style: const TextStyle(color: _muted, fontSize: 14),
            ),
          ),
        const SizedBox(height: 10),
        SizedBox(
          height: 260,
          child: data == null
              ? Center(
                  child: _loadingRoutes
                      ? const CircularProgressIndicator(color: _teal)
                      : Text(_t.text('liveUnavailable')),
                )
              : ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: _schemeFilteredHospitals.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 10),
                  itemBuilder: (context, index) =>
                      _hospitalCard(data, _schemeFilteredHospitals[index]),
                ),
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: _toggleListening,
          icon: Icon(
            _voiceListening ? Icons.stop_circle_outlined : Icons.mic,
            color: _teal,
          ),
          label: Text(
            _t.text(_voiceListening ? 'micListening' : 'micStart'),
            textAlign: TextAlign.center,
          ),
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(56),
            foregroundColor: _teal,
            textStyle: const TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 15,
            ),
            side: const BorderSide(color: _border, width: 1.5),
          ),
        ),
        const SizedBox(height: 8),
        _roadBlockedButton(active),
        const SizedBox(height: 8),
        OutlinedButton(
          onPressed: active == null ? null : _withHaptic(() => _setScreen(6)),
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(62),
            foregroundColor: _green,
            side: const BorderSide(color: _green, width: 2),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(PranaDriveTheme.radiusCard),
            ),
          ),
          child: Text(
            _t.text('reachedHospital'),
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
          ),
        ),
      ],
    );
  }

  Widget _signalClearanceControls() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      FilledButton.icon(
        onPressed: _requestSignalClearance,
        icon: const Icon(Icons.traffic_rounded),
        label: Text(
          _t.text('requestSignalClearance'),
          textAlign: TextAlign.center,
        ),
        style: FilledButton.styleFrom(
          backgroundColor: _teal,
          foregroundColor: Colors.white,
          minimumSize: const Size.fromHeight(58),
          textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
        ),
      ),
      const SizedBox(height: 6),
      ValueListenableBuilder<SignalClearanceState>(
        valueListenable: _signalClearanceService.state,
        builder: (context, state, _) {
          final (label, color, background) = switch (state.phase) {
            SignalClearancePhase.waiting => (
              _t.text('signalClearanceWaiting'),
              _amber,
              _amberTint,
            ),
            SignalClearancePhase.approved => (
              _t.fill('signalClearanceApproved', {
                'seconds': '${state.secondsLeft}',
              }),
              _green,
              _greenTint,
            ),
            SignalClearancePhase.offlineQueued => (
              _t.text('signalClearanceQueued'),
              _amber,
              _amberTint,
            ),
            SignalClearancePhase.expired => (
              _t.text('signalClearanceExpired'),
              _muted,
              const Color(0xFFE2E8F0),
            ),
            SignalClearancePhase.idle => (
              _t.text('signalClearanceIdle'),
              _muted,
              const Color(0xFFE2E8F0),
            ),
          };
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _statusPill(label, color, background),
              if (state.phase == SignalClearancePhase.offlineQueued)
                OutlinedButton.icon(
                  onPressed: _signalClearanceService.retrySync,
                  icon: const Icon(Icons.sync_rounded),
                  label: Text(_t.text('retrySignalSync')),
                ),
            ],
          );
        },
      ),
    ],
  );

  void _requestSignalClearance() {
    unawaited(HapticFeedback.lightImpact());
    if (_bleService.isConnected) unawaited(_bleService.tryTriggerBuzzer());
    unawaited(
      _signalClearanceService.request(
        ambulanceId: _ambulance ?? '108-TN01',
        junctionId: 'J1',
        holdSeconds: 60,
        requestedBy: 'PranaDrive-Driver',
      ),
    );
  }

  Widget _routeAlternatives(CandidateRoute active) {
    final alternatives =
        (_routeData?.allRoutes ?? const <CandidateRoute>[])
            .where((route) => route.hospital.id == active.hospital.id)
            .toList()
          ..sort((a, b) => a.durationMinutes.compareTo(b.durationMinutes));
    if (alternatives.length < 2) return const SizedBox.shrink();
    return SizedBox(
      height: 46,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          for (var index = 0; index < alternatives.length; index++)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                selected: alternatives[index].id == active.id,
                label: Text(
                  '${index == 0 ? 'Fastest' : 'Route ${index + 1}'} • '
                  '${_eta(alternatives[index].durationMinutes)} min • '
                  '${alternatives[index].distanceKm.toStringAsFixed(1)} km',
                ),
                onSelected: (_) => setState(() {
                  _selectedHospitalId = active.hospital.id;
                  _selectedRouteId = alternatives[index].id;
                }),
              ),
            ),
        ],
      ),
    );
  }

  Widget _routeGuidancePanel(CandidateRoute route) {
    var maneuverIndex = route.guidanceSteps.indexWhere(
      (step) => step.type != 'depart',
    );
    if (maneuverIndex < 0 && route.guidanceSteps.isNotEmpty) {
      maneuverIndex = 0;
    }
    final maneuver = maneuverIndex < 0
        ? null
        : route.guidanceSteps[maneuverIndex];
    final distanceToManeuver = maneuverIndex < 0
        ? 0.0
        : route.guidanceSteps
              .take(maneuverIndex)
              .fold(0.0, (total, step) => total + step.distanceMeters);
    final remainingFraction = (1 - _vehicleProgress).clamp(0.0, 1.0);
    final remainingKm = route.distanceKm * remainingFraction;
    final remainingMinutes = route.durationMinutes * remainingFraction;
    final maneuverText = maneuver == null
        ? _t.text('continueToHospital')
        : _t.text(_maneuverTranslationKey(maneuver));
    final roadName = maneuver?.roadName.isNotEmpty == true
        ? maneuver!.roadName
        : route.summary;
    return _cardContent(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.alt_route_rounded, color: _teal, size: 25),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _t.text('routeGuidance'),
                  style: const TextStyle(
                    color: _teal,
                    fontSize: 17,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            maneuverText,
            style: const TextStyle(
              color: _ink,
              fontSize: 20,
              fontWeight: FontWeight.w900,
            ),
          ),
          if (roadName.isNotEmpty) ...[
            const SizedBox(height: 3),
            Text(
              '${_t.text('roadName')}: $roadName',
              style: const TextStyle(
                color: _muted,
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
          if (distanceToManeuver > 0) ...[
            const SizedBox(height: 3),
            Text(
              _t.fill('maneuverIn', {
                'distance': _formatDistance(distanceToManeuver / 1000),
              }),
              style: const TextStyle(
                color: _teal,
                fontSize: 15,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _statusPill(
                _t.fill('remainingRoute', {
                  'distance': _formatDistance(remainingKm),
                  'minutes': _eta(remainingMinutes),
                }),
                _teal,
                PranaDriveTheme.elevatedSurface,
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _repeatRouteFor(route),
                  icon: const Icon(Icons.volume_up_rounded),
                  label: Text(_t.text('repeatRoute')),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(52),
                    foregroundColor: _teal,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _recenterMap,
                  icon: const Icon(Icons.my_location_rounded),
                  label: Text(_t.text('recenterMap')),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(52),
                    foregroundColor: _teal,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  String _maneuverTranslationKey(RouteManeuver maneuver) {
    if (maneuver.type == 'arrive') return 'maneuverArrive';
    if (maneuver.type == 'depart') return 'maneuverDepart';
    if (maneuver.type == 'roundabout' || maneuver.type == 'rotary') {
      return 'maneuverRoundabout';
    }
    return switch (maneuver.modifier.toLowerCase()) {
      'left' => 'maneuverLeft',
      'right' => 'maneuverRight',
      'slight left' => 'maneuverSlightLeft',
      'slight right' => 'maneuverSlightRight',
      'sharp left' => 'maneuverSharpLeft',
      'sharp right' => 'maneuverSharpRight',
      'uturn' => 'maneuverUTurn',
      _ => 'maneuverContinue',
    };
  }

  String _formatDistance(double kilometers) => kilometers < 1
      ? '${(kilometers * 1000).round()} m'
      : '${kilometers.toStringAsFixed(1)} km';

  void _repeatRouteFor(CandidateRoute route) {
    unawaited(
      _voice.speakInLanguage(
        _t.fill('voiceRoute', {
          'hospital': route.hospital.name,
          'minutes': _eta(route.durationMinutes),
          'road': route.summary,
        }),
        _languageCode,
      ),
    );
  }

  Future<void> _toggleListening() async {
    if (_voiceListening) {
      await _voice.stopListening();
      if (mounted) setState(() => _voiceListening = false);
      return;
    }
    await _voice.greetHowCanIHelp(_languageCode);
    final listening = await _voice.listen(
      _handleVoiceCommand,
      languageCode: _languageCode,
      onDevice: _connectivityOnline == false,
      onListeningChanged: (value) {
        if (mounted) {
          setState(() {
            _voiceListening = value;
            if (!value) _voiceTranscript = '';
          });
        }
      },
      onTranscript: (transcript) {
        if (mounted) setState(() => _voiceTranscript = transcript);
      },
    );
    if (mounted && !listening) {
      setState(() => _voiceListening = false);
      _showMessage(_t.text('micUnavailable'));
    }
  }

  Future<void> _readCurrentChoices() async {
    final options = switch (_screen) {
      0 => [..._driversByVehicle.keys, _t.text('checkAmbulance')],
      1 => [
        _t.text('pickName'),
        ...?_driversByVehicle[_ambulance],
        _t.text('startDuty'),
      ],
      2 => [
        _t.text(_isBleConnected ? 'sensorConnected' : 'sensorOff'),
        ...EmergencyCondition.values.map(
          (condition) => _t.text(condition.translationKey),
        ),
        _t.text('scanCard'),
        _t.text('findRoute'),
      ],
      3 => [
        ...?_routeData?.allRoutes.map((route) => route.hospital.shortName),
        _t.text('startNavigation'),
      ],
      4 => [
        ..._hospitals.map((hospital) => hospital.shortName),
        _t.text('satelliteView'),
        _t.text('trafficView'),
        _t.text('requestSignalClearance'),
        _t.text('repeatRoute'),
        _t.text('roadBlocked'),
        _t.text('reachedHospital'),
      ],
      5 => [_t.text('okGotIt')],
      6 => [_t.text('doneReady')],
      _ => [_t.text('checkAmbulance')],
    };
    await _voice.speakInLanguage(
      _t.fill('voiceAvailableOptions', {'options': options.join(', ')}),
      _languageCode,
    );
  }

  void _handleVoiceCommand(String command) {
    if (!mounted) return;
    final words = command.toLowerCase().replaceAll(
      RegExp(r'[^\w\s]', unicode: true),
      ' ',
    );
    bool matches(Iterable<String> phrases) => phrases.any((phrase) {
      final normalized = phrase.toLowerCase().replaceAll(
        RegExp(r'[^\w\s]', unicode: true),
        ' ',
      );
      return normalized.trim().isNotEmpty && words.contains(normalized.trim());
    });

    if (matches(['repeat', _t.text('repeatRoute'), 'ಮತ್ತೆ', 'மீண்டும்'])) {
      if (_screen == 4) _repeatRoute();
      return;
    }
    if (matches([
      'go back',
      'previous',
      'back',
      'பின்னால்',
      'వెనక్కి',
      'തിരികെ',
      'ಹಿಂದೆ',
    ])) {
      unawaited(_handleSystemBack());
      return;
    }
    if (matches(['read options', 'available options', 'help'])) {
      unawaited(_readCurrentChoices());
      return;
    }
    if (_screen >= 2 && matches(['end shift', _t.text('endShift')])) {
      unawaited(_confirmEndShift());
      return;
    }
    final spokenCondition = _conditionFromCommand(words);
    if (spokenCondition != null && _screen >= 2) {
      setState(() => _condition = spokenCondition);
      if (_screen == 2) {
        _findRoute();
      } else if (_screen == 3 || _screen == 4) {
        unawaited(_refreshRoutes());
      }
      return;
    }
    if (_screen == 0) {
      final vehicle = _driversByVehicle.keys
          .where((number) => matches([number]))
          .firstOrNull;
      if (vehicle != null) {
        _ambulanceController.text = vehicle;
        setState(() {});
        return;
      }
      if (matches([_t.text('checkAmbulance'), 'check ambulance']) &&
          _driversByVehicle.containsKey(
            _ambulanceController.text.trim().toUpperCase(),
          )) {
        setState(() {
          _ambulance = _ambulanceController.text.trim().toUpperCase();
          _screen = 1;
        });
        return;
      }
    }
    if (_screen == 4) {
      if (matches([
        'request signal clearance',
        'clear traffic signal',
        'clear signal j1',
        _t.text('requestSignalClearance'),
      ])) {
        _requestSignalClearance();
        return;
      }
      if (matches([
        'select fastest route',
        'fastest route',
        'shortest route',
      ])) {
        final fastest =
            (_routeData?.allRoutes ?? const <CandidateRoute>[])
                .where((route) => !route.hospital.isExplicitlyBlocked)
                .toList()
              ..sort((a, b) => a.durationMinutes.compareTo(b.durationMinutes));
        if (fastest.isNotEmpty) {
          setState(() {
            _selectedRouteId = fastest.first.id;
            _selectedHospitalId = fastest.first.hospital.id;
          });
          if (_screen == 3) {
            unawaited(
              _notifyPranaGridHospital(fastest.first.hospital, fastest.first),
            );
          }
        }
        return;
      }
      final hospital = _hospitals.cast<HospitalTarget?>().firstWhere(
        (candidate) =>
            candidate != null && matches([candidate.name, candidate.shortName]),
        orElse: () => null,
      );
      if (hospital != null) {
        setState(() {
          _selectedHospitalId = hospital.id;
          _selectedRouteId = null;
        });
        if (_screen == 3) {
          final route = _routeData == null
              ? null
              : _routeForHospital(_routeData!, hospital);
          unawaited(_notifyPranaGridHospital(hospital, route));
        }
        _recenterMap();
        return;
      }
      if (matches(['satellite off', 'street map', _t.text('streetView')])) {
        setState(() => _satelliteView = false);
        return;
      }
      if (matches([
        'satellite on',
        'satellite view',
        _t.text('satelliteView'),
      ])) {
        setState(() => _satelliteView = true);
        return;
      }
      if (matches(['traffic off'])) {
        setState(() => _trafficOverlay = false);
        return;
      }
      if (matches(['traffic on', _t.text('trafficView')])) {
        setState(() => _trafficOverlay = true);
        return;
      }
      if (matches(['toggle traffic', 'traffic'])) {
        setState(() => _trafficOverlay = !_trafficOverlay);
        return;
      }
      if (matches([
        'road blocked',
        'change route',
        _t.text('roadBlocked'),
        _t.text('changeRoute'),
      ])) {
        _handleRoadBlocked();
        return;
      }
      if (matches([
            'reached hospital',
            'arrived',
            _t.text('reachedHospital'),
          ]) &&
          _activeRoute != null) {
        _setScreen(6);
        return;
      }
      if (matches(['map', 'show route', 'recenter', _t.text('recenterMap')])) {
        _recenterMap();
        return;
      }
    }
    if (_screen == 1) {
      final driver = (_driversByVehicle[_ambulance] ?? const <String>[])
          .where((name) => matches([name]))
          .firstOrNull;
      if (driver != null) {
        setState(() => _driver = driver);
        return;
      }
      if (matches(['start duty', 'begin shift', _t.text('startDuty')]) &&
          _driver != null) {
        setState(() => _screen = 2);
        return;
      }
    } else if (_screen == 2) {
      if (matches(['connect sensor', 'connect bluetooth', 'sensor'])) {
        unawaited(_toggleSensor());
        return;
      }
      if (matches([
        'scan qr',
        'scan card',
        'patient card',
        _t.text('scanCard'),
      ])) {
        unawaited(_scanPatientCard());
        return;
      }
      if (matches(['find route', 'navigate', _t.text('findRoute')])) {
        _findRoute();
        return;
      }
    } else if (_screen == 3) {
      final route = (_routeData?.allRoutes ?? const <CandidateRoute>[])
          .where(
            (candidate) => matches([
              candidate.hospital.name,
              candidate.hospital.shortName,
            ]),
          )
          .firstOrNull;
      if (route != null) {
        setState(() {
          _selectedRouteId = route.id;
          _selectedHospitalId = route.hospital.id;
        });
        _setScreen(4);
        return;
      }
      if (matches(['start navigation', _t.text('startNavigation')]) &&
          _activeRoute != null) {
        _setScreen(4);
        return;
      }
    } else if (_screen == 5 &&
        matches(['continue', 'okay', _t.text('okGotIt')])) {
      _setScreen(4);
      return;
    } else if (_screen == 6 &&
        matches(['done', 'next patient', _t.text('doneReady')])) {
      setState(() {
        _screen = 2;
        _routeEngine.clearBlockedRoutes();
        _blockedRoute = null;
        _previousRoute = null;
        _routeData = null;
        _selectedHospitalId = null;
      });
      return;
    }
    unawaited(_handleAssistantFallback(command));
  }

  EmergencyCondition? _conditionFromCommand(String normalizedWords) {
    const aliases = <EmergencyCondition, List<String>>{
      EmergencyCondition.cardiac: ['heart attack', 'cardiac', 'chest pain'],
      EmergencyCondition.stroke: ['stroke', 'brain emergency'],
      EmergencyCondition.trauma: ['road accident', 'accident', 'trauma'],
      EmergencyCondition.respiratory: [
        'breathing problem',
        'respiratory',
        'low oxygen',
      ],
      EmergencyCondition.bleeding: [
        'bleeding',
        'rare blood',
        'severe bleeding',
      ],
      EmergencyCondition.burns: ['burns', 'burn injury'],
      EmergencyCondition.pregnancy: ['pregnancy', 'delivery', 'childbirth'],
      EmergencyCondition.other: [
        'other emergency',
        'other critical',
        'unknown emergency',
      ],
    };
    for (final condition in EmergencyCondition.values) {
      final phrases = [
        ...aliases[condition]!,
        _t.text(condition.translationKey),
      ];
      for (final phrase in phrases) {
        final normalized = phrase.toLowerCase().replaceAll(
          RegExp(r'[^\w\s]', unicode: true),
          ' ',
        );
        if (normalizedWords.contains(normalized.trim())) return condition;
      }
    }
    return null;
  }

  Future<void> _handleAssistantFallback(String command) async {
    final data = _routeData;
    final routes = data?.allRoutes ?? const <CandidateRoute>[];
    final vitals = _sensorVitals;
    final action = await _routeAgent.respond(
      command: command,
      language: PranaTranslations.languages[_languageCode] ?? 'English',
      online: _connectivityOnline != false,
      context: {
        'screen': _screen,
        'currentCondition': _condition?.name,
        'conditionOptions': EmergencyCondition.values
            .map((condition) => condition.name)
            .toList(),
        'options': _screen == 4
            ? [
                'fastest route',
                'satellite view',
                'show traffic',
                ..._hospitals.map((h) => h.name),
              ]
            : _screen == 2
            ? EmergencyCondition.values
                  .map((condition) => condition.name)
                  .toList()
            : ['connect sensor', 'scan QR', 'end shift'],
        'hospitals': _hospitals
            .map(
              (h) => {
                'id': h.id,
                'name': h.name,
                'specialties': h.specialties,
                'capabilities': h.capabilities,
                'icuBeds': h.icuBedsAvailable,
                'oxygenAvailable': h.oxygenAvailable,
                'ventilators': h.ventilatorsAvailable,
                'bloodStock': h.bloodStock,
                'acceptedSchemes': h.acceptedSchemes,
                'specialistsOnDuty': h.specialistsOnDuty,
              },
            )
            .toList(),
        'routes': routes
            .map(
              (r) => {
                'id': r.id,
                'hospitalId': r.hospital.id,
                'hospital': r.hospital.name,
                'distanceKm': r.distanceKm,
                'etaMinutes': r.durationMinutes,
              },
            )
            .toList(),
        'vitals': {
          'hr': vitals?.hr,
          'spo2': vitals?.spo2,
          't': vitals?.triage,
          's': vitals?.scheme,
        },
      },
    );
    if (!mounted) return;
    if (action.action == 'select_condition' && action.target != null) {
      final selected = EmergencyCondition.values
          .where((condition) => condition.name == action.target)
          .firstOrNull;
      if (selected != null) {
        setState(() => _condition = selected);
        if (_screen == 2) {
          _findRoute();
        } else if (_screen == 3 || _screen == 4) {
          await _refreshRoutes();
        }
      }
    } else if (action.action == 'select_route') {
      final requested = routes
          .where((route) => route.id == action.target)
          .firstOrNull;
      final fastest =
          routes.where((r) => !r.hospital.isExplicitlyBlocked).toList()
            ..sort((a, b) => a.durationMinutes.compareTo(b.durationMinutes));
      final selected = requested ?? fastest.firstOrNull;
      if (selected != null) {
        setState(() {
          _selectedRouteId = selected.id;
          _selectedHospitalId = selected.hospital.id;
        });
        if (_screen == 3) {
          unawaited(_notifyPranaGridHospital(selected.hospital, selected));
        }
      }
    } else if (action.action == 'select_hospital' && action.target != null) {
      final hospital = _hospitals
          .where(
            (item) =>
                item.id == action.target ||
                item.name == action.target ||
                item.shortName == action.target,
          )
          .firstOrNull;
      setState(() {
        _selectedHospitalId = hospital?.id ?? action.target;
        _selectedRouteId = null;
      });
      if (_screen == 3 && hospital != null) {
        final route = _routeData == null
            ? null
            : _routeForHospital(_routeData!, hospital);
        unawaited(_notifyPranaGridHospital(hospital, route));
      }
    }
    if (action.speech.isNotEmpty) {
      await _voice.speakInLanguage(action.speech, _languageCode);
    }
  }

  void _repeatRoute() {
    final winning = _activeRoute;
    if (winning == null) return;
    unawaited(
      _voice.speakInLanguage(
        _t.fill('voiceRoute', {
          'hospital': winning.hospital.name,
          'minutes': _eta(winning.durationMinutes),
          'road': winning.summary,
        }),
        _languageCode,
      ),
    );
  }

  Widget _hospitalCard(
    RouteOptimizationResult data,
    HospitalTarget hospital, {
    bool compactList = false,
  }) {
    final route = _routeForHospital(data, hospital);
    final isBest = route?.id == data.bestQualifiedRoute?.id;
    final isSelected = hospital.id == _selectedHospitalId;
    return InkWell(
      borderRadius: BorderRadius.circular(PranaDriveTheme.radiusCard),
      onTap: () {
        unawaited(HapticFeedback.lightImpact());
        setState(() {
          _selectedHospitalId = hospital.id;
          _selectedRouteId = route?.id;
        });
        if (_screen == 3) unawaited(_notifyPranaGridHospital(hospital, route));
        if (route != null && route.points.length > 1) {
          _mapController.fitCamera(
            CameraFit.bounds(
              bounds: LatLngBounds.fromPoints(route.points),
              padding: const EdgeInsets.all(32),
            ),
          );
        } else {
          _mapController.move(hospital.location, 12.8);
        }
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        width: compactList ? double.infinity : 310,
        height: compactList ? 286 : null,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: isBest ? _greenTint : _card,
          borderRadius: BorderRadius.circular(PranaDriveTheme.radiusCard),
          border: Border.all(
            color: isBest ? const Color(0xFF16A34A) : _border,
            width: isBest ? 2.5 : 1,
          ),
          boxShadow: isBest
              ? const [
                  BoxShadow(
                    color: Color(0x4416A34A),
                    blurRadius: 16,
                    spreadRadius: 1,
                  ),
                ]
              : isSelected
              ? const [BoxShadow(color: Color(0x220F4C5C), blurRadius: 8)]
              : const [],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (isBest)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  _t.text('bestBadge'),
                  style: const TextStyle(
                    color: _green,
                    fontSize: 14,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            if (_patientSchemes.isNotEmpty &&
                hospital.acceptedInsuranceSchemes.isNotEmpty &&
                _hospitalMatchesPatientSchemes(hospital))
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: _statusPill('Insurance compatible', _green, _greenTint),
              ),
            Text(
              hospital.name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900),
            ),
            const SizedBox(height: 4),
            if (route == null)
              Text(
                _t.text('noRoute'),
                style: const TextStyle(
                  color: _muted,
                  fontWeight: FontWeight.w700,
                ),
              )
            else ...[
              Text(
                '${_eta(route.durationMinutes)} ${_t.text('minutes')} • '
                '${route.distanceKm.toStringAsFixed(1)} ${_t.text('distance')}',
                style: TextStyle(
                  color: isBest ? _green : _ink,
                  fontSize: 17,
                  fontWeight: FontWeight.w900,
                ),
              ),
              Text(
                route.summary.isEmpty
                    ? _t.text('noRoadDetails')
                    : _t.fill('via', {'road': route.summary}),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: _muted, fontSize: 13),
              ),
            ],
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                _availabilityChip(
                  'ICU / Beds',
                  hospital.bedsAvailable != null ||
                          hospital.icuBedsAvailable != null
                      ? (hospital.bedsAvailable ??
                                hospital.icuBedsAvailable ??
                                0) >
                            0
                      : hospital.bedStatus == HospitalReadiness.unknown
                      ? null
                      : hospital.bedStatus == HospitalReadiness.ready,
                ),
                _availabilityChip(
                  'Oxygen',
                  hospital.oxygenAvailable ??
                      (hospital.oxygenStatus == HospitalReadiness.unknown
                          ? null
                          : hospital.oxygenStatus == HospitalReadiness.ready),
                ),
                _availabilityChip(
                  'Blood $_blood',
                  hospital.bloodStock.containsKey(_blood)
                      ? (hospital.bloodStock[_blood] ?? 0) > 0
                      : hospital.bloodStatus == HospitalReadiness.unknown
                      ? null
                      : hospital.bloodStatus == HospitalReadiness.ready,
                ),
                _availabilityChip(
                  'Insurance',
                  !_insuranceAvailable ||
                      _hospitalMatchesPatientSchemes(hospital),
                ),
              ],
            ),
            const Spacer(),
            const Divider(height: 12),
            if (_pranaGridSnapshot?.isLive == false)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  _pranaGridSnapshot == null
                      ? _t.text('statusNotKnown')
                      : 'Cached availability • Offline',
                  style: const TextStyle(color: _muted, fontSize: 11),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _resourceStatus(String label, HospitalReadiness status) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(
        status == HospitalReadiness.unknown
            ? Icons.help_outline_rounded
            : status == HospitalReadiness.ready
            ? Icons.check_circle
            : Icons.cancel,
        color: status == HospitalReadiness.unknown
            ? _muted
            : status == HospitalReadiness.ready
            ? _green
            : _red,
        size: 17,
      ),
      const SizedBox(width: 3),
      Text(
        label,
        style: TextStyle(
          color: status == HospitalReadiness.unknown
              ? _muted
              : status == HospitalReadiness.ready
              ? _green
              : _red,
          fontSize: 12,
          fontWeight: FontWeight.w800,
        ),
      ),
    ],
  );

  Widget _roadBlockedButton(CandidateRoute? active) => OutlinedButton.icon(
    onPressed: active == null ? null : _withHaptic(_handleRoadBlocked),
    icon: const Icon(Icons.warning_amber_rounded, size: 24),
    label: Text(
      _t.text('roadBlocked'),
      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
    ),
    style: OutlinedButton.styleFrom(
      backgroundColor: Colors.white,
      foregroundColor: _red,
      minimumSize: const Size.fromHeight(56),
      side: const BorderSide(color: _red, width: 1.5),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(PranaDriveTheme.radiusControl),
      ),
    ),
  );

  LatLng? _roadBlockedLocation() {
    if (_livePosition case final location?) return location;
    final vitals = _sensorVitals;
    final latitude = vitals?.latitude;
    final longitude = vitals?.longitude;
    if (latitude != null &&
        longitude != null &&
        latitude >= -90 &&
        latitude <= 90 &&
        longitude >= -180 &&
        longitude <= 180) {
      return LatLng(latitude, longitude);
    }
    if (!_usingFallbackOrigin) return _origin;
    return null;
  }

  Future<void> _sendRoadBlockedReport(CandidateRoute route) async {
    final ambulanceId = _ambulance?.trim().isNotEmpty == true
        ? _ambulance!.trim()
        : '108-TN01';
    final location = _roadBlockedLocation();
    await _pranaGridService.sendRoadBlockedReport({
      'ambulance_id': ambulanceId,
      'driver_name': _driver ?? '',
      'hospital_id': route.hospital.id,
      'hospital_name': route.hospital.name,
      'lat': location?.latitude,
      'lon': location?.longitude,
      'route_description': route.summary,
      'reason': 'road_blocked',
      'timestamp': DateTime.now().toUtc().toIso8601String(),
    });
  }

  void _handleRoadBlocked() {
    final data = _routeData;
    final active = _activeRoute;
    if (data == null || active == null) return;
    unawaited(_sendRoadBlockedReport(active));
    _routeEngine.blockRoute(active);
    final updated = _optimizeRoutes(data.allRoutes);
    final nextFastest = _routeEngine.fastestAvailableRoute(updated.allRoutes);
    _completeRouteChange(
      data: updated,
      previous: active,
      reasonKey: 'reasonBlocked',
      blockedRoute: active,
      preferredRoute: nextFastest,
    );
  }

  void _setScreen(int screen) {
    setState(() => _screen = screen);
    if (screen == 4 && _demoMovement) {
      _vehicleAnimationController.forward();
    } else if (screen != 4) {
      _vehicleAnimationController.stop();
      _stopLiveLocationUpdates();
    }
    if (screen == 4 && !_usingFallbackOrigin && !_demoControlsUsed) {
      unawaited(_startLiveLocationUpdates());
    }
  }

  Widget _routeChangedScreen() {
    final data = _routeData;
    final blocked = _blockedRoute;
    final previous = _previousRoute;
    if (data == null) return _driveScreen();
    final winner = _activeRoute ?? data.activeRoute;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: _amberTint,
            borderRadius: BorderRadius.circular(PranaDriveTheme.radiusCard),
            border: Border.all(color: _amber, width: 2),
          ),
          child: Text(
            _t.text('routeChanged'),
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: _amber,
              fontWeight: FontWeight.w900,
              fontSize: 25,
            ),
          ),
        ),
        const SizedBox(height: 8),
        _pranaGridDeliveryPill(),
        const SizedBox(height: 12),
        SizedBox(
          height: 300,
          child: _map(
            data: data,
            activeRoute: winner,
            blockedRoute: blocked,
            showVehicle: false,
          ),
        ),
        const SizedBox(height: 12),
        _cardContent(
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (previous != null)
                Text(
                  '${_t.text('old')}: ${previous.hospital.name} '
                  '(${_eta(previous.durationMinutes)} ${_t.text('minutes')})',
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: _muted,
                  ),
                ),
              const SizedBox(height: 8),
              Text(
                winner == null
                    ? _t.text('noRoutesLeft')
                    : '${_t.text('new')}: ${winner.hospital.name} '
                          '(${_eta(winner.durationMinutes)} ${_t.text('minutes')})',
                style: const TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w900,
                  color: _green,
                ),
              ),
              if (winner == null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(_t.text('liveUnavailable')),
                ),
              const SizedBox(height: 8),
              Text(
                _t.text(_routeChangeReasonKey),
                style: const TextStyle(
                  color: _amber,
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _primaryButton(
          _t.text('okGotIt'),
          color: _amber,
          onPressed: () => _setScreen(4),
        ),
      ],
    );
  }

  Widget _arrivalScreen() {
    final route = _activeRoute;
    if (route == null) return _readyScreen();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 18),
        const CircleAvatar(
          radius: 45,
          backgroundColor: _greenTint,
          child: Icon(Icons.check_rounded, color: _green, size: 54),
        ),
        const SizedBox(height: 14),
        _heading(_t.text('reachedHospital'), center: true),
        const SizedBox(height: 8),
        Text(
          route.hospital.name,
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 23,
            fontWeight: FontWeight.w900,
            color: _teal,
          ),
        ),
        const SizedBox(height: 14),
        _cardContent(
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '${_t.text('patient')}: ${_condition == null ? '' : _t.text(_condition!.translationKey)}',
                style: const TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '${_t.text('time')}: ${_eta(route.durationMinutes)} ${_t.text('minutes')} • ${route.distanceKm.toStringAsFixed(1)} ${_t.text('distance')}',
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _resourceStatus(_t.text('bed'), route.hospital.bedStatus),
                  _resourceStatus(
                    _t.text('oxygenLabel'),
                    route.hospital.oxygenStatus,
                  ),
                  _resourceStatus(_t.text('blood'), route.hospital.bloodStatus),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        _primaryButton(
          _t.text('doneReady'),
          color: _green,
          onPressed: () => setState(() {
            _screen = 2;
            _routeEngine.clearBlockedRoutes();
            _blockedRoute = null;
            _previousRoute = null;
            _routeData = null;
            _selectedHospitalId = null;
          }),
        ),
      ],
    );
  }

  bool _hasLiveTraffic(CandidateRoute? route) =>
      route != null &&
      route.source == 'google_traffic' &&
      route.trafficSegments.isNotEmpty &&
      _connectivityOnline != false;

  String _trafficStatusText(CandidateRoute route) {
    final delay = route.trafficDelayMinutes;
    return delay == null || delay < 1
        ? 'Live traffic: Normal'
        : 'Live traffic: +${delay.round()} min delay';
  }

  Color _trafficColor(String speed) => switch (speed) {
    'SLOW' => const Color(0xFFF59E0B),
    'TRAFFIC_JAM' => const Color(0xFFDC2626),
    _ => const Color(0xFF16A34A),
  };

  Widget _trafficLegend() => Wrap(
    spacing: 7,
    children: [
      for (final entry in const [
        ('Normal', Color(0xFF16A34A)),
        ('Slow', Color(0xFFF59E0B)),
        ('Jam', Color(0xFFDC2626)),
      ])
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 9,
              height: 9,
              decoration: BoxDecoration(
                color: entry.$2,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 3),
            Text(entry.$1, style: const TextStyle(fontSize: 11, color: _muted)),
          ],
        ),
    ],
  );

  Widget _map({
    RouteOptimizationResult? data,
    CandidateRoute? activeRoute,
    CandidateRoute? blockedRoute,
    required bool showVehicle,
  }) {
    final currentData = data ?? _routeData;
    final markers = <Marker>[];
    final routeLines = <Polyline>[];
    final bestLines = <Polyline>[];
    final best = currentData?.bestQualifiedRoute;
    final colorTraffic =
        showVehicle && _trafficOverlay && _hasLiveTraffic(activeRoute);

    for (final route in currentData?.allRoutes ?? const <CandidateRoute>[]) {
      if (route.points.length < 2) continue;
      final isBest = route.id == best?.id;
      final isPreview = route.id == activeRoute?.id;
      final isVehicleRoute = showVehicle && isPreview;
      if (colorTraffic) {
        if (isVehicleRoute) {
          for (final segment in route.trafficSegments) {
            if (segment.points.length < 2) continue;
            bestLines.add(
              Polyline(
                points: segment.points,
                color: _trafficColor(segment.speed),
                strokeWidth: 7,
              ),
            );
          }
        } else {
          routeLines.add(
            Polyline(
              points: route.points,
              color: const Color(0xFF64748B).withValues(alpha: 0.65),
              strokeWidth: 4,
            ),
          );
        }
        continue;
      }
      if (isVehicleRoute) {
        final (passed, remaining) = _splitRouteAtProgress(
          route.points,
          _vehicleProgress,
        );
        if (passed.length > 1) {
          bestLines.add(
            Polyline(
              points: passed,
              color: const Color(0xFF64748B).withValues(alpha: 0.4),
              strokeWidth: 6,
            ),
          );
        }
        if (remaining.length > 1) {
          bestLines.add(
            Polyline(
              points: remaining,
              color: _teal.withValues(alpha: 0.18),
              strokeWidth: 12,
            ),
          );
          bestLines.add(
            Polyline(
              points: remaining,
              color: const Color(0xFF16A34A),
              strokeWidth: 7,
            ),
          );
        }
      } else if (isBest) {
        bestLines.add(
          Polyline(
            points: route.points,
            color: _teal.withValues(alpha: 0.35),
            strokeWidth: 12,
          ),
        );
        bestLines.add(
          Polyline(
            points: route.points,
            color: const Color(0xFF16A34A),
            strokeWidth: 6,
          ),
        );
      } else {
        routeLines.add(
          Polyline(
            points: route.points,
            color: route.hospital.isExplicitlyBlocked
                ? _red.withValues(alpha: 0.55)
                : const Color(0xFF64748B).withValues(alpha: 0.55),
            strokeWidth: 4,
          ),
        );
        if (isPreview) {
          bestLines.add(
            Polyline(
              points: route.points,
              color: _teal.withValues(alpha: 0.82),
              strokeWidth: 7,
            ),
          );
        }
      }
    }

    if (blockedRoute != null && blockedRoute.points.length > 1) {
      routeLines.add(
        Polyline(
          points: blockedRoute.points,
          color: _red.withValues(alpha: 0.78),
          strokeWidth: 8,
        ),
      );
    }
    routeLines.addAll(bestLines);

    if (_screen == 3 || _screen == 4 || _screen == 5) {
      final visibleHospitals = currentData == null
          ? _screen == 3
                ? _schemeFilteredHospitals
                : _schemeFilteredHospitals
          : currentData.allRoutes.isEmpty && _screen == 3
          ? _schemeFilteredHospitals
          : _matchedHospitalTargets(currentData);
      for (final hospital in visibleHospitals) {
        final route = currentData == null
            ? null
            : _routeForHospital(currentData, hospital);
        final isBest = route?.id == best?.id;
        final label = route == null
            ? _t.text('noRoute')
            : isBest
            ? _t.fill('markerBest', {'minutes': _eta(route.durationMinutes)})
            : hospital.isExplicitlyBlocked
            ? _t.fill('markerNotReady', {
                'minutes': _eta(route.durationMinutes),
              })
            : hospital.isQualified
            ? _t.fill('markerOkay', {'minutes': _eta(route.durationMinutes)})
            : _t.fill('markerUnknown', {
                'minutes': _eta(route.durationMinutes),
              });
        markers.add(
          Marker(
            point: hospital.location,
            width: 188,
            height: 64,
            alignment: Alignment.bottomCenter,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: isBest ? _greenTint : _card,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: isBest ? _green : _border),
                    boxShadow: const [
                      BoxShadow(color: Color(0x220F172A), blurRadius: 4),
                    ],
                  ),
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: isBest ? _green : _ink,
                      fontSize: 11,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
                const SizedBox(height: 3),
                Container(
                  width: isBest ? 38 : 32,
                  height: isBest ? 38 : 32,
                  decoration: BoxDecoration(
                    color: PranaDriveTheme.elevatedSurface,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: isBest ? const Color(0xFF16A34A) : _teal,
                      width: isBest ? 4 : 2,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: isBest
                            ? const Color(0xAA16A34A)
                            : const Color(0x330F172A),
                        blurRadius: isBest ? 14 : 5,
                      ),
                    ],
                  ),
                  child: Icon(
                    Icons.local_hospital_rounded,
                    color: isBest ? _green : _teal,
                    size: 19,
                  ),
                ),
              ],
            ),
          ),
        );
      }
    }

    final vehicleRoute = activeRoute?.points ?? const <LatLng>[];
    final vehiclePosition = !_demoMovement && _livePosition != null
        ? _livePosition!
        : vehicleRoute.length > 1
        ? _positionOnRoute(vehicleRoute, _vehicleProgress)
        : _origin;

    markers.add(
      Marker(
        point: _origin,
        width: 138,
        height: 54,
        alignment: Alignment.bottomCenter,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: PranaDriveTheme.elevatedSurface,
                borderRadius: BorderRadius.circular(9),
                border: Border.all(color: _amber, width: 1.5),
                boxShadow: const [
                  BoxShadow(color: Color(0x220F172A), blurRadius: 4),
                ],
              ),
              child: Text(
                _t.text('startPoint'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: _ink,
                  fontSize: 11,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
            const SizedBox(height: 3),
            Container(
              width: 18,
              height: 18,
              decoration: BoxDecoration(
                color: _amber,
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 3),
                boxShadow: const [
                  BoxShadow(color: Color(0x550F172A), blurRadius: 5),
                ],
              ),
            ),
          ],
        ),
      ),
    );

    if (showVehicle) {
      markers.add(
        Marker(
          point: vehiclePosition,
          width: 54,
          height: 54,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Container(
                width: 46 + _pulsePhase * 8,
                height: 46 + _pulsePhase * 8,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: _green.withValues(
                      alpha: 0.3 + math.sin(_pulsePhase * math.pi) * 0.25,
                    ),
                    width: 2,
                  ),
                ),
              ),
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: _teal,
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 3),
                  boxShadow: const [
                    BoxShadow(color: Color(0x5522C55E), blurRadius: 9),
                  ],
                ),
                child: Transform.rotate(
                  angle: _vehicleBearing * math.pi / 180,
                  child: const Icon(
                    Icons.medical_services_rounded,
                    color: Colors.white,
                    size: 24,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: Stack(
        children: [
          ColoredBox(
            color: _background,
            child: FlutterMap(
              key: ValueKey('map-screen-$_screen'),
              mapController: _mapController,
              options: MapOptions(
                initialCenter: _origin,
                initialZoom: currentData == null ? 13.8 : 12.2,
                onPositionChanged: (_, hasGesture) {
                  if (hasGesture && _followAmbulance && mounted) {
                    setState(() => _followAmbulance = false);
                  }
                },
              ),
              children: [
                TileLayer(
                  urlTemplate: _satelliteView
                      ? 'https://server.arcgisonline.com/ArcGIS/rest/services/'
                            'World_Imagery/MapServer/tile/{z}/{y}/{x}'
                      : 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                  tileProvider: NetworkTileProvider(
                    cachingProvider: _mapTileCache,
                    silenceExceptions: true,
                  ),
                  userAgentPackageName: 'com.pranalink.pranadrive',
                ),
                if (routeLines.isNotEmpty) PolylineLayer(polylines: routeLines),
                MarkerLayer(markers: markers),
              ],
            ),
          ),
          if (currentData != null && _screen == 4)
            Positioned(
              left: 8,
              right: 8,
              top: 8,
              child: _optimizationBanner(currentData),
            ),
          if (_screen == 4)
            Positioned(
              left: 8,
              top: currentData != null ? 66 : 8,
              child: Wrap(
                spacing: 5,
                children: [
                  _mapToggle(
                    label: _t.text(
                      _satelliteView ? 'streetView' : 'satelliteView',
                    ),
                    icon: _satelliteView
                        ? Icons.map_outlined
                        : Icons.satellite_alt_rounded,
                    selected: _satelliteView,
                    onSelected: (selected) {
                      setState(() => _satelliteView = selected);
                    },
                  ),
                  _mapToggle(
                    label: _t.text('trafficView'),
                    icon: Icons.traffic_rounded,
                    selected: _trafficOverlay,
                    onSelected: (selected) {
                      setState(() => _trafficOverlay = selected);
                    },
                  ),
                ],
              ),
            ),
          if (_screen == 4)
            Positioned(
              right: 8,
              bottom: 8,
              child: Row(
                children: [
                  Tooltip(
                    message: _t.text('resetMovement'),
                    child: IconButton.filledTonal(
                      onPressed: _withHaptic(_resetDemoMovement),
                      style: IconButton.styleFrom(
                        backgroundColor: PranaDriveTheme.elevatedSurface,
                        foregroundColor: _teal,
                      ),
                      icon: const Icon(Icons.restart_alt_rounded),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Tooltip(
                    message: _t.text(
                      _demoMovement ? 'drivePause' : 'drivePlay',
                    ),
                    child: IconButton.filledTonal(
                      onPressed: _withHaptic(_toggleDemoMovement),
                      style: IconButton.styleFrom(
                        backgroundColor: PranaDriveTheme.elevatedSurface,
                        foregroundColor: _teal,
                      ),
                      icon: Icon(
                        _demoMovement ? Icons.pause : Icons.play_arrow,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          Positioned(
            top: 148,
            right: 8,
            child: Column(
              children: [
                _mapControl(
                  tooltip: _t.text('zoomIn'),
                  icon: Icons.add_rounded,
                  onPressed: () => _zoomMap(1),
                ),
                const SizedBox(height: 6),
                _mapControl(
                  tooltip: _t.text('zoomOut'),
                  icon: Icons.remove_rounded,
                  onPressed: () => _zoomMap(-1),
                ),
                const SizedBox(height: 6),
                _mapControl(
                  tooltip: _t.text('recenterMap'),
                  icon: Icons.my_location_rounded,
                  onPressed: _recenterMap,
                ),
                const SizedBox(height: 6),
                _mapControl(
                  tooltip: _t.text(
                    _followAmbulance ? 'stopFollowing' : 'followAmbulance',
                  ),
                  icon: _followAmbulance
                      ? Icons.gps_fixed_rounded
                      : Icons.gps_not_fixed_rounded,
                  onPressed: _toggleFollow,
                  selected: _followAmbulance,
                ),
              ],
            ),
          ),
          Positioned(
            right: 106,
            bottom: 8,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
              decoration: BoxDecoration(
                color: PranaDriveTheme.elevatedSurface.withValues(alpha: 0.98),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                _satelliteView
                    ? 'Imagery © Esri, Maxar, Earthstar Geographics'
                    : '© OpenStreetMap contributors',
                style: const TextStyle(color: _muted, fontSize: 9),
              ),
            ),
          ),
          if (_usingFallbackOrigin)
            Positioned(
              left: 8,
              bottom: _screen == 4 ? 96 : 8,
              child: _statusPill(
                'Anna University, CEG',
                _teal,
                PranaDriveTheme.elevatedSurface,
              ),
            ),
          if (_screen == 4)
            Positioned(
              left: 8,
              bottom: activeRoute == null ? 8 : 52,
              child: _statusPill(
                _t.text(
                  _connectivityOnline == true
                      ? 'onlineCacheStatus'
                      : _connectivityOnline == false && _usingRuralCache
                      ? 'offlineCacheStatus'
                      : _connectivityOnline == false
                      ? 'offlineNoCacheStatus'
                      : 'checkingCacheStatus',
                ),
                _connectivityOnline == true
                    ? _green
                    : _connectivityOnline == false
                    ? _amber
                    : _muted,
                _connectivityOnline == true
                    ? _greenTint
                    : _connectivityOnline == false
                    ? _amberTint
                    : PranaDriveTheme.elevatedSurface,
              ),
            ),
          if (_screen == 4 && activeRoute != null)
            Positioned(
              left: 8,
              bottom: 8,
              child: _routeProgressChip(activeRoute),
            ),
        ],
      ),
    );
  }

  Widget _mapControl({
    required String tooltip,
    required IconData icon,
    required VoidCallback onPressed,
    bool selected = false,
  }) => Material(
    color: selected ? _teal : _card,
    elevation: 3,
    borderRadius: BorderRadius.circular(12),
    child: IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      icon: Icon(icon, color: selected ? Colors.white : _teal),
      constraints: const BoxConstraints.tightFor(
        width: PranaDriveTheme.minimumControlHeight,
        height: PranaDriveTheme.minimumControlHeight,
      ),
      padding: EdgeInsets.zero,
    ),
  );

  Widget _mapToggle({
    required String label,
    required IconData icon,
    required bool selected,
    required ValueChanged<bool> onSelected,
  }) => FilterChip(
    label: Text(label),
    avatar: Icon(icon, size: 16),
    selected: selected,
    onSelected: onSelected,
    visualDensity: VisualDensity.compact,
    backgroundColor: _card,
    selectedColor: PranaDriveTheme.elevatedSurface,
    labelStyle: const TextStyle(
      color: _teal,
      fontSize: 11,
      fontWeight: FontWeight.w800,
    ),
    side: const BorderSide(color: _border),
    padding: EdgeInsets.zero,
  );

  void _zoomMap(double amount) {
    final camera = _mapController.camera;
    final zoom = (camera.zoom + amount).clamp(3.0, 18.0).toDouble();
    _mapController.move(camera.center, zoom);
  }

  void _recenterMap() {
    final route = _activeRoute;
    final routePoints = route?.points ?? const <LatLng>[];
    final location = !_demoMovement && _livePosition != null
        ? _livePosition!
        : routePoints.length > 1
        ? _positionOnRoute(routePoints, _vehicleProgress)
        : _origin;
    _mapController.move(location, route == null ? 15.0 : 13.5);
  }

  void _toggleFollow() {
    setState(() => _followAmbulance = !_followAmbulance);
    if (_followAmbulance) _recenterMap();
  }

  Widget _routeProgressChip(CandidateRoute route) {
    final progress = (_vehicleProgress * 100).round();
    final remainingDistance = route.distanceKm * (1 - _vehicleProgress);
    final speed = !_demoMovement && _liveSpeedKmh > 0
        ? _liveSpeedKmh
        : route.durationMinutes > 0
        ? route.distanceKm / route.durationMinutes * 60
        : 0.0;
    final remainingMinutes = !_demoMovement && _liveSpeedKmh > 1
        ? remainingDistance / _liveSpeedKmh * 60
        : route.durationMinutes * (1 - _vehicleProgress);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
      decoration: BoxDecoration(
        color: PranaDriveTheme.elevatedSurface.withValues(alpha: 0.98),
        borderRadius: BorderRadius.circular(10),
        boxShadow: const [BoxShadow(color: Color(0x220F172A), blurRadius: 5)],
      ),
      child: Text(
        _t.fill('routeProgress', {
          'progress': '$progress',
          'speed': speed.round().toString(),
          'minutes': _eta(remainingMinutes),
        }),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          color: _teal,
          fontSize: 11,
          fontWeight: FontWeight.w900,
        ),
      ),
    );
  }

  Widget _optimizationBanner(RouteOptimizationResult data) {
    final best = data.bestQualifiedRoute;
    final active = best ?? data.fallbackRoute;
    final comparison = best == null
        ? null
        : _nextQualifiedHospitalRoute(data, best);
    final minutesSaved = comparison == null
        ? null
        : comparison.durationMinutes - best!.durationMinutes;
    final summary = active == null
        ? _t.text('noRoutesLeft')
        : best == null
        ? '${active.hospital.name} • ${_eta(active.durationMinutes)} '
              '${_t.text('minutes')} • ${_t.text('statusNotKnown')}'
        : comparison == null
        ? _t.fill('bestSummaryWithoutComparison', {
            'hospital': best.hospital.name,
            'minutes': _eta(best.durationMinutes),
            'distance': best.distanceKm.toStringAsFixed(1),
          })
        : _t.fill('bestSummary', {
            'hospital': best.hospital.name,
            'minutes': _eta(best.durationMinutes),
            'distance': best.distanceKm.toStringAsFixed(1),
            'saved': (minutesSaved ?? 0).toStringAsFixed(1),
            'comparison': comparison.hospital.name,
          });
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: PranaDriveTheme.elevatedSurface.withValues(alpha: 0.98),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: active == null ? _amber : _green, width: 1.5),
        boxShadow: const [BoxShadow(color: Color(0x220F172A), blurRadius: 8)],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            _t.text('optimizationOutput'),
            style: const TextStyle(
              color: _teal,
              fontSize: 11,
              fontWeight: FontWeight.w900,
            ),
          ),
          Text(
            summary,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: active == null ? _amber : _green,
              fontSize: 14,
              fontWeight: FontWeight.w900,
            ),
          ),
          Row(
            children: [
              Expanded(
                child: Text(
                  _t.fill('updated', {'time': _updatedClock()}),
                  style: const TextStyle(
                    color: _muted,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              TextButton.icon(
                onPressed: _loadingRoutes
                    ? null
                    : () => unawaited(_refreshRoutes()),
                icon: _loadingRoutes
                    ? const SizedBox(
                        width: 15,
                        height: 15,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.refresh_rounded, size: 18),
                label: Text(_t.text('refreshRoutes')),
                style: TextButton.styleFrom(
                  minimumSize: const Size(44, 40),
                  foregroundColor: _teal,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  textStyle: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  LatLng _positionOnRoute(List<LatLng> route, double progress) {
    if (route.isEmpty) return _origin;
    if (route.length < 2) return route.first;
    final lengths = _routeSegmentLengths(route);
    final total = _measuredRouteDistance;
    if (total == 0) return route.first;
    var target = total * progress.clamp(0.0, 1.0);
    for (var index = 0; index < lengths.length; index++) {
      final segmentLength = lengths[index];
      if (target <= segmentLength || index == lengths.length - 1) {
        final fraction = segmentLength == 0 ? 0.0 : target / segmentLength;
        return _interpolatePoint(route[index], route[index + 1], fraction);
      }
      target -= segmentLength;
    }
    return route.last;
  }

  (List<LatLng>, List<LatLng>) _splitRouteAtProgress(
    List<LatLng> route,
    double progress,
  ) {
    if (route.length < 2) return (const [], route);
    final lengths = _routeSegmentLengths(route);
    final total = _measuredRouteDistance;
    if (total == 0) return (const [], route);
    var target = total * progress.clamp(0.0, 1.0);
    final passed = <LatLng>[route.first];
    final remaining = <LatLng>[];
    for (var index = 0; index < lengths.length; index++) {
      final a = route[index];
      final b = route[index + 1];
      final segmentLength = lengths[index];
      if (target >= segmentLength && segmentLength > 0) {
        passed.add(b);
        target -= segmentLength;
        continue;
      }
      final fraction = segmentLength == 0 ? 0.0 : target / segmentLength;
      final split = _interpolatePoint(a, b, fraction);
      if (passed.last != split) passed.add(split);
      remaining.add(split);
      remaining.addAll(route.skip(index + 1));
      break;
    }
    if (remaining.isEmpty) return (passed, const []);
    return (passed, remaining);
  }

  double _progressAlongRoute(List<LatLng> route, LatLng location) {
    if (route.length < 2) return 0;
    final lengths = _routeSegmentLengths(route);
    final total = _measuredRouteDistance;
    if (total == 0) return 0;
    var traversed = 0.0;
    var closestDistanceSquared = double.infinity;
    var closestProgress = 0.0;
    for (var index = 0; index < lengths.length; index++) {
      final a = route[index];
      final b = route[index + 1];
      final meanLatitude = (a.latitude + b.latitude + location.latitude) / 3;
      final scaleX = math.cos(meanLatitude * math.pi / 180);
      final ax = a.longitude * scaleX;
      final ay = a.latitude;
      final bx = b.longitude * scaleX;
      final by = b.latitude;
      final px = location.longitude * scaleX;
      final py = location.latitude;
      final dx = bx - ax;
      final dy = by - ay;
      final denominator = dx * dx + dy * dy;
      final fraction = denominator == 0
          ? 0.0
          : (((px - ax) * dx + (py - ay) * dy) / denominator).clamp(0.0, 1.0);
      final offsetX = px - (ax + dx * fraction);
      final offsetY = py - (ay + dy * fraction);
      final distanceSquared = offsetX * offsetX + offsetY * offsetY;
      if (distanceSquared < closestDistanceSquared) {
        closestDistanceSquared = distanceSquared;
        closestProgress = (traversed + lengths[index] * fraction) / total;
      }
      traversed += lengths[index];
    }
    return closestProgress.clamp(0.0, 1.0);
  }

  double _bearingOnRoute(List<LatLng> route, double progress) {
    if (route.length < 2) return 0;
    final lengths = _routeSegmentLengths(route);
    final total = _measuredRouteDistance;
    if (total == 0) return 0;
    var target = total * progress.clamp(0.0, 1.0);
    for (var index = 0; index < lengths.length; index++) {
      if (target <= lengths[index] || index == lengths.length - 1) {
        final from = route[index];
        final to = route[index + 1];
        final fromLat = from.latitude * math.pi / 180;
        final toLat = to.latitude * math.pi / 180;
        final longitudeDelta = (to.longitude - from.longitude) * math.pi / 180;
        final y = math.sin(longitudeDelta) * math.cos(toLat);
        final x =
            math.cos(fromLat) * math.sin(toLat) -
            math.sin(fromLat) * math.cos(toLat) * math.cos(longitudeDelta);
        return (math.atan2(y, x) * 180 / math.pi + 360) % 360;
      }
      target -= lengths[index];
    }
    return 0;
  }

  List<double> _routeSegmentLengths(List<LatLng> route) {
    if (identical(route, _measuredRoutePoints)) return _measuredRouteLengths;
    final lengths = [
      for (var index = 0; index < route.length - 1; index++)
        _distanceMeters(route[index], route[index + 1]),
    ];
    _measuredRoutePoints = route;
    _measuredRouteLengths = lengths;
    _measuredRouteDistance = lengths.fold<double>(
      0,
      (sum, length) => sum + length,
    );
    return lengths;
  }

  double _distanceMeters(LatLng a, LatLng b) {
    final meanLatitude = (a.latitude + b.latitude) / 2 * math.pi / 180;
    final deltaLatitude = (b.latitude - a.latitude) * math.pi / 180;
    final deltaLongitude =
        (b.longitude - a.longitude) * math.pi / 180 * math.cos(meanLatitude);
    return math.sqrt(
          deltaLatitude * deltaLatitude + deltaLongitude * deltaLongitude,
        ) *
        6371000;
  }

  LatLng _interpolatePoint(LatLng a, LatLng b, double fraction) => LatLng(
    a.latitude + (b.latitude - a.latitude) * fraction,
    a.longitude + (b.longitude - a.longitude) * fraction,
  );

  Widget _topBar({String? title}) => Row(
    children: [
      if (_screen >= 2)
        SizedBox(
          height: PranaDriveTheme.minimumControlHeight,
          child: TextButton.icon(
            onPressed: _confirmEndShift,
            icon: const Icon(Icons.logout_rounded, size: 18),
            label: Text(_t.text('endShift')),
            style: TextButton.styleFrom(
              foregroundColor: PranaDriveTheme.redBright,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              textStyle: const TextStyle(fontWeight: FontWeight.w900),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(
                  PranaDriveTheme.radiusControl,
                ),
              ),
            ),
          ),
        )
      else
        const CircleAvatar(
          backgroundColor: _teal,
          child: Icon(Icons.local_hospital_rounded, color: Colors.white),
        ),
      const SizedBox(width: 6),
      Expanded(
        child: Text(
          title ?? '$_ambulance • ${_driver ?? ''}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w900,
            color: _ink,
          ),
        ),
      ),
      IconButton(
        tooltip: _t.text('readChoices'),
        onPressed: () => unawaited(_readCurrentChoices()),
        icon: const Icon(Icons.volume_up_rounded, color: _teal),
        visualDensity: VisualDensity.compact,
        constraints: const BoxConstraints.tightFor(
          width: PranaDriveTheme.minimumControlHeight,
          height: PranaDriveTheme.minimumControlHeight,
        ),
      ),
      IconButton(
        tooltip: _t.text('voiceAssistant'),
        onPressed: _toggleListening,
        icon: Icon(
          _voiceListening ? Icons.mic_rounded : Icons.mic_none_rounded,
          color: _voiceListening ? _red : _teal,
        ),
        visualDensity: VisualDensity.compact,
        constraints: const BoxConstraints.tightFor(
          width: PranaDriveTheme.minimumControlHeight,
          height: PranaDriveTheme.minimumControlHeight,
        ),
      ),
      if (_voiceListening && _voiceTranscript.isNotEmpty)
        Container(
          constraints: const BoxConstraints(maxWidth: 110),
          margin: const EdgeInsets.only(right: 4),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          decoration: BoxDecoration(
            color: _redTint,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Text(
            _voiceTranscript,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: _red, fontSize: 11),
          ),
        ),
      PopupMenuButton<String>(
        tooltip: _t.text('language'),
        onSelected: (value) {
          if (value.startsWith('voice:')) {
            final index = int.parse(value.substring('voice:'.length));
            final voices = _voice.voicesForLanguage(_languageCode);
            if (index < voices.length) {
              unawaited(_voice.selectVoice(_languageCode, voices[index]));
            }
          } else {
            setState(() => _languageCode = value);
          }
        },
        itemBuilder: (context) => [
          ...PranaTranslations.languages.entries.map(
            (entry) =>
                PopupMenuItem(value: entry.key, child: Text(entry.value)),
          ),
          if (_voice.voicesForLanguage(_languageCode).isNotEmpty) ...[
            const PopupMenuDivider(),
            ..._voice
                .voicesForLanguage(_languageCode)
                .indexed
                .map(
                  (entry) => PopupMenuItem(
                    value: 'voice:${entry.$1}',
                    child: Text(
                      '${_t.text('selectVoice')}: '
                      '${entry.$2['name'] ?? entry.$2['locale'] ?? ''}',
                    ),
                  ),
                ),
          ],
        ],
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
          decoration: BoxDecoration(
            color: PranaDriveTheme.elevatedSurface,
            borderRadius: BorderRadius.circular(PranaDriveTheme.radiusControl),
          ),
          child: Text(
            PranaTranslations.languages[_languageCode]!,
            style: const TextStyle(
              color: _teal,
              fontSize: 12,
              fontWeight: FontWeight.w900,
            ),
          ),
        ),
      ),
    ],
  );

  Widget _heading(String text, {bool center = false}) => Text(
    text,
    textAlign: center ? TextAlign.center : TextAlign.start,
    style: TextStyle(fontSize: 25, fontWeight: FontWeight.w900, color: _ink),
  );

  Widget _primaryButton(
    String label, {
    required VoidCallback onPressed,
    bool enabled = true,
    Color color = _teal,
  }) => SizedBox(
    height: 68,
    child: FilledButton(
      onPressed: enabled ? _withHaptic(onPressed) : null,
      style: FilledButton.styleFrom(
        backgroundColor: color,
        disabledBackgroundColor: _border,
        foregroundColor: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(PranaDriveTheme.radiusCard),
        ),
      ),
      child: Text(
        label,
        textAlign: TextAlign.center,
        style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w900),
      ),
    ),
  );

  Widget _cardContent(Widget child) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: _card,
      borderRadius: BorderRadius.circular(PranaDriveTheme.radiusCard),
      border: Border.all(color: _border),
      boxShadow: const [
        BoxShadow(
          color: Color(0x120F172A),
          blurRadius: 12,
          offset: Offset(0, 4),
        ),
      ],
    ),
    child: child,
  );

  Widget _statusPill(String label, Color color, Color tint) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
    decoration: BoxDecoration(
      color: tint,
      borderRadius: BorderRadius.circular(24),
      border: Border.all(color: color.withValues(alpha: 0.35)),
    ),
    child: Text(
      label,
      style: TextStyle(color: color, fontSize: 14, fontWeight: FontWeight.w900),
    ),
  );

  VoidCallback _withHaptic(VoidCallback action) => () {
    unawaited(HapticFeedback.lightImpact());
    action();
  };

  InputDecoration _inputDecoration(String label) => InputDecoration(
    hintText: label,
    filled: true,
    fillColor: PranaDriveTheme.elevatedSurface,
    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(PranaDriveTheme.radiusCard),
      borderSide: const BorderSide(color: _border, width: 1.5),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(PranaDriveTheme.radiusCard),
      borderSide: const BorderSide(color: _teal, width: 2),
    ),
  );
}

extension on String {
  String ifEmpty(String fallback) => isEmpty ? fallback : this;
}

class _PulsePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = _green
      ..strokeWidth = 3
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;
    final path = ui.Path()..moveTo(0, size.height * 0.55);
    final points = <Offset>[
      Offset(size.width * 0.18, size.height * 0.55),
      Offset(size.width * 0.23, size.height * 0.35),
      Offset(size.width * 0.27, size.height * 0.78),
      Offset(size.width * 0.32, size.height * 0.08),
      Offset(size.width * 0.37, size.height * 0.62),
      Offset(size.width * 0.45, size.height * 0.55),
      Offset(size.width * 0.65, size.height * 0.55),
      Offset(size.width * 0.70, size.height * 0.35),
      Offset(size.width * 0.74, size.height * 0.78),
      Offset(size.width * 0.79, size.height * 0.08),
      Offset(size.width * 0.84, size.height * 0.62),
      Offset(size.width, size.height * 0.55),
    ];
    for (final point in points) {
      path.lineTo(point.dx, point.dy);
    }
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
