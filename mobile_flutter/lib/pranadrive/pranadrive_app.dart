import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:mobile_flutter/pranadrive/ble_service.dart';
import 'package:mobile_flutter/pranadrive/patient_qr_payload.dart';
import 'package:mobile_flutter/pranadrive/patient_qr_scanner.dart';
import 'package:mobile_flutter/pranadrive/route_engine.dart';
import 'package:mobile_flutter/pranadrive/translations.dart';
import 'package:mobile_flutter/pranadrive/voice_assistant.dart';
import 'package:mobile_flutter/services/maps_helper.dart';
import 'package:permission_handler/permission_handler.dart';

const _background = Color(0xFFF4F7F9);
const _card = Color(0xFFFFFFFF);
const _teal = Color(0xFF0F4C5C);
const _green = Color(0xFF15803D);
const _greenTint = Color(0xFFDCFCE7);
const _amber = Color(0xFFD97706);
const _amberTint = Color(0xFFFEF3C7);
const _red = Color(0xFFDC2626);
const _redTint = Color(0xFFFEE2E2);
const _ink = Color(0xFF0F172A);
const _muted = Color(0xFF475569);
const _border = Color(0xFFE2E8F0);
const _demoPatientQrPayload =
    '{"patientId":"DEMO-1042","name":"Demo Patient",'
    '"bloodGroup":"O+","scheme":"Govt Card"}';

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

  Widget _diagnosticsPanel(BleScanDiagnostics diagnostics) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.white,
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
      color: nearby.matchesPranaDrive ? _greenTint : Colors.white,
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
                child: Text(
                  widget.pranaDriveLabel,
                  style: const TextStyle(
                    color: _green,
                    fontSize: 11,
                    fontWeight: FontWeight.w900,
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
  static const _bloodGroups = ['O+', 'O-', 'A+', 'B+', 'AB+', 'Not Known'];
  static const _payments = ['Govt Card', 'Private', 'Not Sure'];

  final _navigatorKey = GlobalKey<NavigatorState>();
  final _scaffoldMessengerKey = GlobalKey<ScaffoldMessengerState>();
  final _ambulanceController = TextEditingController();
  final _routeEngine = RouteEngine();
  final List<HospitalTarget> _hospitals = RouteEngine.defaultChennaiHospitals();
  final _bleService = BleService();
  final _voice = VoiceAssistant();
  final _mapController = MapController();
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
  String _severity = 'Very Serious';
  String _blood = 'O+';
  String _payment = 'Govt Card';
  LatLng _origin = RouteEngine.defaultOrigin;
  bool _usingFallbackOrigin = true;
  RouteOptimizationResult? _routeData;
  String? _selectedHospitalId;
  CandidateRoute? _blockedRoute;
  DateTime? _routesUpdatedAt;
  String? _routesError;
  String _routeChangeReasonKey = 'reasonBlocked';
  bool _loadingRoutes = false;
  bool _isBleConnected = false;
  bool? _isSensorHardwareConnected;
  bool _voiceListening = false;
  bool _demoMovement = true;
  bool _demoControlsUsed = false;
  bool _followAmbulance = false;
  bool _hasVehicleBearing = false;
  bool _confirmRoadBlock = false;
  bool _exitDialogOpen = false;
  bool _cameraScannerOpening = false;
  bool _waitingForCameraSettings = false;
  int? _lastSensorTriage;
  int? _lastSensorPayment;
  double _vehicleProgress = 0;
  double _vehicleBearing = 0;
  double _liveSpeedKmh = 0;
  LatLng? _livePosition;
  List<LatLng>? _measuredRoutePoints;
  List<double> _measuredRouteLengths = const [];
  double _measuredRouteDistance = 0;
  double _pulsePhase = 0;
  Timer? _confirmTimer;
  Timer? _animationTimer;

  PranaTranslations get _t => PranaTranslations(_languageCode);

  CandidateRoute? get _activeRoute {
    final data = _routeData;
    if (data == null) return null;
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
    _confirmTimer?.cancel();
    _animationTimer?.cancel();
    _vehicleAnimationController.dispose();
    _ambulanceController.dispose();
    _routeEngine.dispose();
    unawaited(_sensorSubscription?.cancel());
    unawaited(_sensorConnectionSubscription?.cancel());
    unawaited(_locationSubscription?.cancel());
    unawaited(_bleService.dispose());
    unawaited(_voice.stop());
    super.dispose();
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
    final theme = ThemeData(
      useMaterial3: true,
      scaffoldBackgroundColor: _background,
      colorScheme: ColorScheme.fromSeed(
        seedColor: _teal,
        brightness: Brightness.light,
      ).copyWith(primary: _teal, error: _red, surface: _background),
      textTheme: const TextTheme(
        headlineLarge: TextStyle(
          color: _ink,
          fontSize: 28,
          fontWeight: FontWeight.w900,
        ),
        headlineMedium: TextStyle(
          color: _ink,
          fontSize: 24,
          fontWeight: FontWeight.w800,
        ),
        titleLarge: TextStyle(
          color: _ink,
          fontSize: 20,
          fontWeight: FontWeight.w800,
        ),
        bodyLarge: TextStyle(
          color: _ink,
          fontSize: 18,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
    return MaterialApp(
      title: 'PranaDrive',
      debugShowCheckedModeBanner: false,
      navigatorKey: _navigatorKey,
      scaffoldMessengerKey: _scaffoldMessengerKey,
      theme: theme,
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
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
                  child: _screenBody(),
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

  Widget _screenBody() {
    switch (_screen) {
      case 0:
        return _vehicleEntryScreen();
      case 1:
        return _driverScreen();
      case 2:
        return _readyScreen();
      case 3:
        return _patientScreen();
      case 4:
        return _driveScreen();
      case 5:
        return _routeChangedScreen();
      default:
        return _arrivalScreen();
    }
  }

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
        _topBar(),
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
      borderRadius: BorderRadius.circular(18),
      onTap: () => setState(() => _driver = name),
      child: _cardContent(
        Row(
          children: [
            CircleAvatar(
              radius: 24,
              backgroundColor: selected ? _teal : const Color(0xFFE6F4F7),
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
      _topBar(),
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
      _primaryButton(
        _t.text('newPatient'),
        onPressed: () => setState(() {
          _routeEngine.clearBlockedRoutes();
          _routeData = null;
          _selectedHospitalId = null;
          _blockedRoute = null;
          _previousRoute = null;
          _severity = 'Very Serious';
          _blood = 'O+';
          _payment = 'Govt Card';
          _patientName = null;
          _patientId = null;
          _confirmRoadBlock = false;
          _screen = 3;
        }),
      ),
    ],
  );

  Widget _patientScreen() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _topBar(),
      const SizedBox(height: 8),
      _sensorControl(),
      const SizedBox(height: 12),
      if (_isBleConnected) ...[
        _sensorHardwareStatus(),
        const SizedBox(height: 8),
      ],
      if (_patientName != null || _patientId != null) ...[
        _patientQrDetails(),
        const SizedBox(height: 10),
      ],
      _heading(_t.text('aboutPatient')),
      const SizedBox(height: 12),
      _severityButton('Very Serious', _t.text('verySerious'), _red, _redTint),
      const SizedBox(height: 8),
      _severityButton('Medium', _t.text('medium'), _amber, _amberTint),
      const SizedBox(height: 8),
      _severityButton('Minor', _t.text('minor'), _green, _greenTint),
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
        title: _t.text('cardPayment'),
        values: _payments,
        selected: _payment,
        onSelected: (value) => setState(() => _payment = value),
      ),
      const SizedBox(height: 12),
      _vitalsCard(),
      const SizedBox(height: 14),
      _primaryButton(_t.text('findRoute'), onPressed: _findRoute),
    ],
  );

  Widget _severityButton(String value, String label, Color color, Color tint) {
    final selected = _severity == value;
    return SizedBox(
      height: 68,
      child: OutlinedButton(
        onPressed: _withHaptic(() => setState(() => _severity = value)),
        style: OutlinedButton.styleFrom(
          foregroundColor: color,
          backgroundColor: selected ? tint : Colors.white,
          side: BorderSide(color: color, width: selected ? 3 : 2),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              selected ? Icons.check_circle : Icons.circle_outlined,
              size: 24,
            ),
            const SizedBox(width: 10),
            Flexible(
              child: Text(
                label,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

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
            backgroundColor: Colors.white,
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
                    _selectionLabel(value),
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
                  backgroundColor: Colors.white,
                ),
              )
              .toList(),
        ),
      ],
    ),
  );

  String _selectionLabel(String value) => switch (value) {
    'Not Known' => _t.text('unknown'),
    'Govt Card' => _t.text('govtCard'),
    'Private' => _t.text('private'),
    'Not Sure' => _t.text('notSure'),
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
          ),
        ),
      );
      if (!mounted || rawValue == null) return;
      _applyPatientQrPayload(rawValue);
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

  void _applyPatientQrPayload(String rawValue) {
    try {
      final payload = PatientQrPayload.parse(rawValue);
      final bloodGroup = payload.bloodGroup?.toUpperCase().replaceAll(' ', '');
      final matchedBlood = _bloodGroups.where(
        (group) => group.toUpperCase() == bloodGroup,
      );
      final matchedPayment = _paymentFromScheme(payload.scheme);
      setState(() {
        _patientId = payload.patientId;
        _patientName = payload.name;
        if (matchedBlood.isNotEmpty) _blood = matchedBlood.first;
        if (matchedPayment != null) _payment = matchedPayment;
      });
      if (payload.name == null &&
          payload.patientId == null &&
          payload.bloodGroup == null &&
          payload.scheme == null) {
        _showMessage(_t.text('patientQrEmpty'));
      }
    } on FormatException {
      _showMessage(_t.text('patientQrInvalid'));
    }
  }

  String? _paymentFromScheme(String? scheme) {
    if (scheme == null) return null;
    final normalized = scheme.trim().toLowerCase();
    if (normalized.contains('gov')) return 'Govt Card';
    if (normalized.contains('private')) return 'Private';
    if (normalized.contains('sure') || normalized.contains('unknown')) {
      return 'Not Sure';
    }
    return null;
  }

  String _severityLabel() => switch (_severity) {
    'Very Serious' => _t.text('verySerious'),
    'Medium' => _t.text('medium'),
    _ => _t.text('minor'),
  };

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
              color: _isBleConnected ? _greenTint : Colors.white,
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
        _severity = switch (vitals.triage) {
          1 => 'Very Serious',
          2 => 'Medium',
          3 => 'Minor',
          _ => _severity,
        };
      }
      if (vitals.paymentCard != null &&
          vitals.paymentCard != _lastSensorPayment) {
        _lastSensorPayment = vitals.paymentCard;
        _payment = switch (vitals.paymentCard) {
          0 => 'Govt Card',
          1 => 'Private',
          2 => 'Not Sure',
          _ => _payment,
        };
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
    final updatedRoutes = _routeEngine.optimizeRoutes(
      routes: routes,
      hospitals: _hospitals,
    );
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
  }

  bool _loadDemoStatuses() {
    final oldRoute = _activeRoute;
    _routeEngine.applyDemoReadyStatuses(_hospitals);
    final updatedRoutes = _routeEngine.optimizeRoutes(
      routes: _routeData?.allRoutes ?? const <CandidateRoute>[],
      hospitals: _hospitals,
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
    final updated = _routeEngine.optimizeRoutes(
      routes: data.allRoutes,
      hospitals: _hospitals,
    );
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
    bool closePanel = false,
  }) {
    setState(() {
      _previousRoute = previous;
      _blockedRoute = blockedRoute;
      _routeChangeReasonKey = reasonKey;
      _routeData = data;
      _selectedHospitalId = data.activeRoute?.hospital.id;
      _confirmRoadBlock = false;
      _screen = 5;
    });
    _vehicleAnimationController.stop();
    _stopLiveLocationUpdates();
    if (closePanel) _navigatorKey.currentState?.pop();

    final winner = data.activeRoute;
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
    setState(() {
      _screen = 4;
      _vehicleProgress = 0;
      _livePosition = null;
      _demoMovement = true;
      _demoControlsUsed = false;
      _followAmbulance = false;
      _routeData ??= RouteOptimizationResult(
        allRoutes: const [],
        bestQualifiedRoute: null,
        fallbackRoute: null,
        statusMessage: _t.text('liveUnavailable'),
      );
    });
    unawaited(_refreshRoutes());
  }

  Future<void> _refreshRoutes() async {
    setState(() {
      _loadingRoutes = true;
      _routesError = null;
    });
    try {
      final location = await _readAmbulanceLocation();
      final origin = location ?? RouteEngine.defaultOrigin;
      final routes = await _routeEngine.fetchAllHospitalRoutes(
        origin: origin,
        hospitals: _hospitals,
      );
      final result = _routeEngine.optimizeRoutes(
        routes: routes,
        hospitals: _hospitals,
      );
      if (!mounted) return;
      setState(() {
        _origin = origin;
        _usingFallbackOrigin = location == null;
        _routeData = result;
        _routesUpdatedAt = DateTime.now();
        _selectedHospitalId = result.activeRoute?.hospital.id;
        _vehicleProgress = 0;
        _livePosition = location;
        _liveSpeedKmh = 0;
        _hasVehicleBearing = false;
        if (location != null && !_demoControlsUsed) _demoMovement = false;
      });
      _vehicleAnimationController
        ..stop()
        ..value = 0;
      if (location == null && _demoMovement) {
        _vehicleAnimationController.forward();
      } else if (location != null) {
        unawaited(_startLiveLocationUpdates());
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _mapController.move(_origin, 12.2);
      });
    } on RouteFetchException {
      if (mounted) {
        setState(() => _routesError = 'liveUnavailable');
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

  HospitalTarget get _mapsDestination {
    for (final hospital in _hospitals) {
      if (hospital.id == _selectedHospitalId) return hospital;
    }
    final active = _activeRoute;
    if (active != null) return active.hospital;
    return _hospitals.first;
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

  Future<void> _openMaps() async {
    final hospital = _mapsDestination;
    await openGoogleMaps(
      hospital.location.latitude,
      hospital.location.longitude,
      hospital.name,
    );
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
      borderRadius: BorderRadius.circular(18),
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
        Row(
          children: [
            Expanded(
              child: _primaryButton(
                _t.text('retry'),
                onPressed: () => unawaited(_refreshRoutes()),
                color: _red,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _sideAction(
                _t.text('openMaps'),
                Icons.map_rounded,
                () => unawaited(_openMaps()),
              ),
            ),
          ],
        ),
      ],
    ),
  );

  Widget _driveScreen() {
    final data = _routeData;
    final active = _activeRoute;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _topBar(title: _t.text('driveHospital')),
        Align(
          alignment: Alignment.centerRight,
          child: ActionChip(
            avatar: const Icon(Icons.local_hospital_outlined, size: 18),
            label: Text(_t.text('hospitalStatus')),
            onPressed: _openHospitalStatusPanel,
            side: const BorderSide(color: _border),
            backgroundColor: Colors.white,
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
        if (active != null) ...[
          const SizedBox(height: 10),
          AnimatedBuilder(
            animation: _vehicleAnimationController,
            builder: (context, _) => _routeGuidancePanel(active),
          ),
        ],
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
                  itemCount: _hospitals.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 10),
                  itemBuilder: (context, index) =>
                      _hospitalCard(data, _hospitals[index]),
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
        SizedBox(
          height: 68,
          child: FilledButton(
            onPressed: active == null ? null : _withHaptic(_handleRoadBlocked),
            style: FilledButton.styleFrom(
              backgroundColor: _confirmRoadBlock ? _red : _amber,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
              ),
            ),
            child: Text(
              _confirmRoadBlock ? _t.text('yesChange') : _t.text('roadBlocked'),
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w900),
            ),
          ),
        ),
        const SizedBox(height: 8),
        OutlinedButton(
          onPressed: active == null ? null : _withHaptic(() => _setScreen(6)),
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(62),
            foregroundColor: _green,
            side: const BorderSide(color: _green, width: 2),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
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
                const Color(0xFFE6F4F7),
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
                  onPressed: () => unawaited(_openMaps()),
                  icon: const Icon(Icons.map_rounded),
                  label: Text(_t.text('openInMaps')),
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
    final listening = await _voice.listen(
      _handleVoiceCommand,
      onListeningChanged: (value) {
        if (mounted) setState(() => _voiceListening = value);
      },
    );
    if (mounted && !listening) {
      setState(() => _voiceListening = false);
      _showMessage(_t.text('micUnavailable'));
    }
  }

  void _handleVoiceCommand(String command) {
    if (!mounted) return;
    if (command == 'blocked') _handleRoadBlocked();
    if (command == 'repeat') _repeatRoute();
    if (command == 'map') unawaited(_openMaps());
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

  Widget _hospitalCard(RouteOptimizationResult data, HospitalTarget hospital) {
    final route = _routeForHospital(data, hospital);
    final isBest = route?.id == data.bestQualifiedRoute?.id;
    final isSelected = hospital.id == _selectedHospitalId;
    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: () {
        unawaited(HapticFeedback.lightImpact());
        setState(() => _selectedHospitalId = hospital.id);
        _mapController.move(hospital.location, 12.8);
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        width: 310,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: isBest ? const Color(0xFFF0FDF4) : Colors.white,
          borderRadius: BorderRadius.circular(18),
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
            const Spacer(),
            const Divider(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                _resourceStatus(_t.text('bed'), hospital.bedStatus),
                _resourceStatus(_t.text('oxygenLabel'), hospital.oxygenStatus),
                _resourceStatus(_t.text('blood'), hospital.bloodStatus),
              ],
            ),
            if (hospital.bedStatus == HospitalReadiness.unknown ||
                hospital.oxygenStatus == HospitalReadiness.unknown ||
                hospital.bloodStatus == HospitalReadiness.unknown)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  _t.text('statusNotKnown'),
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

  void _handleRoadBlocked() {
    final data = _routeData;
    final active = _activeRoute;
    if (data == null || active == null) return;
    if (!_confirmRoadBlock) {
      setState(() => _confirmRoadBlock = true);
      _confirmTimer?.cancel();
      _confirmTimer = Timer(const Duration(seconds: 3), () {
        if (mounted) setState(() => _confirmRoadBlock = false);
      });
      return;
    }
    _confirmTimer?.cancel();
    _routeEngine.blockRoute(active);
    final updated = _routeEngine.optimizeRoutes(
      routes: data.allRoutes,
      hospitals: _hospitals,
    );
    _completeRouteChange(
      data: updated,
      previous: active,
      reasonKey: 'reasonBlocked',
      blockedRoute: active,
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
    final winner = data.activeRoute;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: _amberTint,
            borderRadius: BorderRadius.circular(18),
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
                '${_t.text('patient')}: ${_severityLabel()}',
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

    for (final route in currentData?.allRoutes ?? const <CandidateRoute>[]) {
      if (route.points.length < 2) continue;
      final isBest = route.id == best?.id;
      final isPreview = route.id == activeRoute?.id;
      final isVehicleRoute = showVehicle && isPreview;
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

    if (_screen == 4 || _screen == 5) {
      for (final hospital in _hospitals) {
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
                    color: isBest ? _greenTint : Colors.white,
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
                    color: Colors.white,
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
                color: Colors.white,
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
          FlutterMap(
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
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'com.pranalink.pranadrive',
              ),
              if (routeLines.isNotEmpty) PolylineLayer(polylines: routeLines),
              MarkerLayer(markers: markers),
            ],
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
              right: 8,
              bottom: 8,
              child: Row(
                children: [
                  Tooltip(
                    message: _t.text('resetMovement'),
                    child: IconButton.filledTonal(
                      onPressed: _withHaptic(_resetDemoMovement),
                      style: IconButton.styleFrom(
                        backgroundColor: Colors.white,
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
                        backgroundColor: Colors.white,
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
                color: Colors.white.withValues(alpha: 0.9),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Text(
                '© OpenStreetMap',
                style: TextStyle(color: _muted, fontSize: 9),
              ),
            ),
          ),
          if (_usingFallbackOrigin)
            Positioned(
              left: 8,
              bottom: _screen == 4 ? 48 : 8,
              child: _statusPill('Anna University, CEG', _teal, Colors.white),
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
    color: selected ? _teal : Colors.white,
    elevation: 3,
    borderRadius: BorderRadius.circular(12),
    child: IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      icon: Icon(icon, color: selected ? Colors.white : _teal),
      constraints: const BoxConstraints.tightFor(width: 44, height: 44),
      padding: EdgeInsets.zero,
    ),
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
        color: Colors.white.withValues(alpha: 0.96),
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
        color: Colors.white.withValues(alpha: 0.96),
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
      const CircleAvatar(
        backgroundColor: _teal,
        child: Icon(Icons.local_hospital_rounded, color: Colors.white),
      ),
      const SizedBox(width: 10),
      Expanded(
        child: Text(
          title ?? '$_ambulance • ${_driver ?? ''}',
          maxLines: 2,
          style: const TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w900,
            color: _ink,
          ),
        ),
      ),
      PopupMenuButton<String>(
        tooltip: _t.text('language'),
        onSelected: (value) => setState(() => _languageCode = value),
        itemBuilder: (context) => PranaTranslations.languages.entries
            .map(
              (entry) =>
                  PopupMenuItem(value: entry.key, child: Text(entry.value)),
            )
            .toList(),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: const Color(0xFFE6F4F7),
            borderRadius: BorderRadius.circular(22),
          ),
          child: Text(
            PranaTranslations.languages[_languageCode]!,
            style: const TextStyle(
              color: _teal,
              fontSize: 14,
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
    style: const TextStyle(
      fontSize: 25,
      fontWeight: FontWeight.w900,
      color: _ink,
    ),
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
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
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
      borderRadius: BorderRadius.circular(18),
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
    fillColor: Colors.white,
    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(18),
      borderSide: const BorderSide(color: _border, width: 1.5),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(18),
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
