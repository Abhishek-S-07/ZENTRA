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
import 'package:mobile_flutter/pranadrive/route_engine.dart';
import 'package:mobile_flutter/pranadrive/translations.dart';
import 'package:mobile_flutter/pranadrive/voice_assistant.dart';
import 'package:mobile_flutter/services/maps_helper.dart';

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

  final _ambulanceController = TextEditingController();
  final _routeEngine = RouteEngine();
  final List<HospitalTarget> _hospitals = RouteEngine.defaultChennaiHospitals();
  final _bleService = BleService();
  final _voice = VoiceAssistant();
  final _mapController = MapController();
  StreamSubscription<SensorVitals>? _sensorSubscription;
  StreamSubscription<bool>? _sensorConnectionSubscription;
  SensorVitals? _sensorVitals;
  CandidateRoute? _previousRoute;
  int _screen = 0;
  String _languageCode = 'en-IN';
  String? _ambulance;
  String? _driver;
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
  bool _isSensorHardwareConnected = true;
  bool _sensorConnecting = false;
  bool _voiceListening = false;
  bool _demoMovement = true;
  bool _confirmRoadBlock = false;
  bool _exitDialogOpen = false;
  int? _lastSensorTriage;
  int? _lastSensorPayment;
  double _vehicleProgress = 0;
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
    _sensorSubscription = _bleService.vitals.listen(
      _onSensorVitals,
      onError: (Object error, StackTrace stackTrace) {
        _showMessage(_t.fill('sensorError', {'error': '$error'}));
      },
    );
    _sensorConnectionSubscription = _bleService.connectionChanges.listen((
      connected,
    ) {
      if (mounted) setState(() => _isBleConnected = connected);
    });
    _animationTimer = Timer.periodic(const Duration(milliseconds: 100), (_) {
      if ((_screen == 2 || _screen == 4) && mounted) {
        setState(() {
          _pulsePhase = (_pulsePhase + 0.04) % 1;
          if (_screen == 4 && _activeRoute != null && _demoMovement) {
            _vehicleProgress = (_vehicleProgress + 0.012) % 1;
          }
        });
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _confirmTimer?.cancel();
    _animationTimer?.cancel();
    _ambulanceController.dispose();
    _routeEngine.dispose();
    unawaited(_sensorSubscription?.cancel());
    unawaited(_sensorConnectionSubscription?.cancel());
    unawaited(_bleService.dispose());
    unawaited(_voice.stop());
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed || !mounted) return;
    final latestVitals = _bleService.latestVitals;
    setState(() {
      _isBleConnected = _bleService.isConnected;
      if (latestVitals != null) {
        _sensorVitals = latestVitals;
        _isSensorHardwareConnected = latestVitals.isSensorHardwareConnected;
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

  Future<void> _handleSystemBack() async {
    if (_screen != 0) {
      setState(() {
        _screen = switch (_screen) {
          1 => 0,
          2 => 1,
          3 => 2,
          4 => 3,
          5 || 6 => 4,
          _ => 0,
        };
      });
      return;
    }

    if (_exitDialogOpen) return;
    _exitDialogOpen = true;
    try {
      final shouldExit = await showDialog<bool>(
        context: context,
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
      const SizedBox(height: 12),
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
              () => setState(() {
                _blood = 'O+';
                _payment = 'Govt Card';
              }),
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
                if (_sensorConnecting)
                  const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                else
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
                    _sensorConnecting
                        ? _t.text('sensorConnecting')
                        : _t.text(
                            _isBleConnected ? 'sensorConnected' : 'sensorOff',
                          ),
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
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: connected ? _greenTint : _redTint,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: connected ? _green : _red, width: 1.5),
      ),
      child: Row(
        children: [
          Icon(
            connected ? Icons.check_circle_rounded : Icons.warning_rounded,
            color: connected ? _green : _red,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              _t.text(
                connected
                    ? 'sensorHardwareConnected'
                    : 'sensorHardwareNotDetected',
              ),
              style: TextStyle(
                color: connected ? _green : _red,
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
    var scanFuture = _bleService.scanNearbyDevices();
    try {
      return await showModalBottomSheet<NearbyBleDevice>(
        context: context,
        isScrollControlled: true,
        backgroundColor: _background,
        builder: (sheetContext) => StatefulBuilder(
          builder: (context, setSheetState) => FutureBuilder<List<NearbyBleDevice>>(
            future: scanFuture,
            builder: (context, snapshot) {
              final scanning =
                  snapshot.connectionState == ConnectionState.waiting;
              final devices = snapshot.data ?? const <NearbyBleDevice>[];
              return SafeArea(
                child: SizedBox(
                  height: math
                      .min(MediaQuery.of(sheetContext).size.height * 0.82, 640)
                      .toDouble(),
                  child: Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                _t.text('selectSensorDevice'),
                                style: const TextStyle(
                                  color: _ink,
                                  fontSize: 20,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ),
                            TextButton.icon(
                              onPressed: scanning
                                  ? null
                                  : () => setSheetState(
                                      () => scanFuture = _bleService
                                          .scanNearbyDevices(),
                                    ),
                              icon: const Icon(Icons.refresh_rounded),
                              label: Text(_t.text('rescan')),
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        child: scanning
                            ? Center(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const CircularProgressIndicator(
                                      color: _teal,
                                    ),
                                    const SizedBox(height: 12),
                                    Text(_t.text('scanningDevices')),
                                  ],
                                ),
                              )
                            : snapshot.hasError
                            ? Center(
                                child: Padding(
                                  padding: const EdgeInsets.all(20),
                                  child: Text(
                                    '${_t.text('scanFailed')}\n'
                                    '${snapshot.error}',
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      color: _red,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              )
                            : devices.isEmpty
                            ? Center(child: Text(_t.text('noNearbyDevices')))
                            : ListView.separated(
                                padding: const EdgeInsets.fromLTRB(
                                  12,
                                  4,
                                  12,
                                  12,
                                ),
                                itemCount: devices.length,
                                separatorBuilder: (_, _) =>
                                    const SizedBox(height: 8),
                                itemBuilder: (context, index) {
                                  final device = devices[index];
                                  return Material(
                                    color: device.matchesPranaDrive
                                        ? _greenTint
                                        : Colors.white,
                                    borderRadius: BorderRadius.circular(16),
                                    child: ListTile(
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(16),
                                        side: BorderSide(
                                          color: device.matchesPranaDrive
                                              ? _green
                                              : _border,
                                          width: device.matchesPranaDrive
                                              ? 2
                                              : 1,
                                        ),
                                      ),
                                      leading: Icon(
                                        device.matchesPranaDrive
                                            ? Icons.sensors_rounded
                                            : Icons.bluetooth_rounded,
                                        color: device.matchesPranaDrive
                                            ? _green
                                            : _teal,
                                      ),
                                      title: Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              device.name,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                fontWeight: FontWeight.w900,
                                              ),
                                            ),
                                          ),
                                          if (device.matchesPranaDrive)
                                            Padding(
                                              padding: const EdgeInsets.only(
                                                left: 6,
                                              ),
                                              child: Text(
                                                _t.text('pranaDriveDevice'),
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
                                        '${_t.text('deviceId')}: ${device.id}\n'
                                        '${_t.text('signalStrength')}: '
                                        '${device.rssi} dBm',
                                      ),
                                      trailing: const Icon(Icons.chevron_right),
                                      onTap: () =>
                                          Navigator.pop(sheetContext, device),
                                    ),
                                  );
                                },
                              ),
                      ),
                      Padding(
                        padding: const EdgeInsets.all(12),
                        child: OutlinedButton(
                          onPressed: () => Navigator.pop(sheetContext),
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size.fromHeight(54),
                            foregroundColor: _teal,
                          ),
                          child: Text(_t.text('close')),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      );
    } finally {
      await _bleService.stopScan();
    }
  }

  Future<void> _toggleSensor() async {
    if (_sensorConnecting) return;
    if (_isBleConnected) {
      try {
        await _bleService.disconnect();
      } on FlutterBluePlusException catch (error) {
        _showMessage(_t.fill('sensorError', {'error': '$error'}));
      } on MissingPluginException {
        _showMessage(_t.text('bluetoothAndroidOnly'));
      } on PlatformException catch (error) {
        _showMessage(
          _t.fill('sensorError', {'error': error.message ?? '$error'}),
        );
      }
      return;
    }

    if (!_bleService.isSupported) {
      _showMessage(_t.text('bluetoothAndroidOnly'));
      return;
    }
    setState(() => _sensorConnecting = true);
    try {
      final selectedDevice = await _showNearbyDevicePicker();
      if (selectedDevice == null) return;
      await _bleService.connect(selectedDevice.device);
      if (mounted) {
        setState(() {
          _isBleConnected = true;
          _isSensorHardwareConnected =
              _bleService.latestVitals?.isSensorHardwareConnected ?? true;
        });
      }
    } on UnsupportedError {
      _showMessage(_t.text('bluetoothAndroidOnly'));
    } on StateError catch (error) {
      final message = '$error';
      _showMessage(
        message.contains('permissions')
            ? _t.text('sensorPermissionNeeded')
            : _t.fill('sensorError', {'error': message}),
      );
    } on TimeoutException catch (error) {
      _showMessage(_t.fill('sensorError', {'error': '$error'}));
    } on FlutterBluePlusException catch (error) {
      _showMessage(_t.fill('sensorError', {'error': '$error'}));
    } on MissingPluginException {
      _showMessage(_t.text('bluetoothAndroidOnly'));
    } on PlatformException catch (error) {
      _showMessage(
        _t.fill('sensorError', {'error': error.message ?? '$error'}),
      );
    } finally {
      if (mounted) setState(() => _sensorConnecting = false);
    }
  }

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
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  void _openHospitalStatusPanel() {
    showModalBottomSheet<void>(
      context: context,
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
    if (closePanel) Navigator.of(context).pop();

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

  void _findRoute() {
    setState(() {
      _screen = 4;
      _vehicleProgress = 0;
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
      });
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
          child: _map(
            data: data,
            activeRoute: active,
            blockedRoute: _blockedRoute,
            showVehicle: true,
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
                  itemCount: _hospitals.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 10),
                  itemBuilder: (context, index) =>
                      _hospitalCard(data, _hospitals[index]),
                ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: _sideAction(
                _t.text('openMaps'),
                Icons.map_rounded,
                () => unawaited(_openMaps()),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _sideAction(
                _t.text('repeat'),
                Icons.volume_up_rounded,
                () {
                  final winning = active;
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
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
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
          onPressed: active == null
              ? null
              : _withHaptic(() => setState(() => _screen = 6)),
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
          onPressed: () => setState(() => _screen = 4),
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
      if (isBest) {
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
    final vehiclePosition = vehicleRoute.length > 1
        ? _positionOnRoute(vehicleRoute, _vehicleProgress)
        : _origin;
    if (showVehicle) {
      markers.add(
        Marker(
          point: vehiclePosition,
          width: 54,
          height: 54,
          child: Container(
            decoration: BoxDecoration(
              color: _teal,
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: 3),
              boxShadow: [
                BoxShadow(
                  color: _green,
                  blurRadius: 8 + math.sin(_pulsePhase * 2 * math.pi).abs() * 8,
                ),
              ],
            ),
            child: Transform.rotate(
              angle: _vehicleBearing(vehicleRoute, _vehicleProgress),
              child: const Icon(
                Icons.local_shipping_rounded,
                color: Colors.white,
                size: 27,
              ),
            ),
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
            ),
            children: [
              TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'com.pranadrive.mobile_flutter',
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
              child: Tooltip(
                message: _t.text(_demoMovement ? 'drivePause' : 'drivePlay'),
                child: IconButton.filledTonal(
                  onPressed: _withHaptic(
                    () => setState(() => _demoMovement = !_demoMovement),
                  ),
                  style: IconButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: _teal,
                  ),
                  icon: Icon(_demoMovement ? Icons.pause : Icons.play_arrow),
                ),
              ),
            ),
          if (_usingFallbackOrigin)
            Positioned(
              left: 8,
              bottom: 8,
              child: _statusPill('Anna University, CEG', _teal, Colors.white),
            ),
        ],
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
    if (route.length < 2) return route.first;
    final scaled = progress * (route.length - 1);
    final index = math.min(scaled.floor(), route.length - 2).toInt();
    final fraction = scaled - index;
    final a = route[index];
    final b = route[index + 1];
    return LatLng(
      a.latitude + (b.latitude - a.latitude) * fraction,
      a.longitude + (b.longitude - a.longitude) * fraction,
    );
  }

  double _vehicleBearing(List<LatLng> route, double progress) {
    if (route.length < 2) return 0;
    final index = math.min(
      (progress * (route.length - 1)).floor(),
      route.length - 2,
    );
    final start = route[index];
    final end = route[index + 1];
    return math.atan2(
      end.longitude - start.longitude,
      end.latitude - start.latitude,
    );
  }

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
