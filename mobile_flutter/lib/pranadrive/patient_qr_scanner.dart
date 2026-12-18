import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:mobile_flutter/pranadrive/pranadrive_theme.dart';

class PatientQrScanner extends StatefulWidget {
  const PatientQrScanner({
    required this.title,
    required this.demoLabel,
    required this.retryLabel,
    required this.cameraErrorLabel,
    required this.checkingLabel,
    required this.permissionNeededLabel,
    required this.permissionSettingsLabel,
    required this.settingsLabel,
    required this.demoPayload,
    required this.pasteLabel,
    super.key,
  });

  final String title;
  final String demoLabel;
  final String retryLabel;
  final String cameraErrorLabel;
  final String checkingLabel;
  final String permissionNeededLabel;
  final String permissionSettingsLabel;
  final String settingsLabel;
  final String demoPayload;
  final String pasteLabel;

  @override
  State<PatientQrScanner> createState() => _PatientQrScannerState();
}

class _PatientQrScannerState extends State<PatientQrScanner>
    with WidgetsBindingObserver {
  late final MobileScannerController _controller;
  bool _completed = false;
  bool _isInitializing = true;
  bool _initializationInProgress = false;
  bool _cameraStartFailed = false;
  bool _cameraPermissionDenied = false;
  bool _cameraPermissionPermanentlyDenied = false;
  bool _cameraPermissionGranted = false;
  bool _waitingForSettings = false;
  PermissionStatus? _cameraPermissionStatus;
  MobileScannerException? _cameraStartException;
  String? _cameraStartFailureDetails;
  Future<void>? _lifecycleStop;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _controller = MobileScannerController(
      autoStart: false,
      facing: CameraFacing.back,
      formats: const [BarcodeFormat.qrCode],
    );

    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_initializeScanner());
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (_waitingForSettings) {
        _waitingForSettings = false;
        unawaited(_resumeScanner());
      } else if (_cameraPermissionGranted) {
        unawaited(_resumeScanner());
      }
    } else if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      if (_controller.value.isRunning || _controller.value.isStarting) {
        final stop = _stopScannerForLifecycle();
        _lifecycleStop = stop;
        unawaited(stop);
      }
    }
  }

  Future<void> _stopScannerForLifecycle() async {
    try {
      await _controller.stop();
    } on Object catch (error) {
      _showCameraStartError(error);
    }
  }

  Future<void> _resumeScanner() async {
    await _lifecycleStop;
    _lifecycleStop = null;
    await _initializeScanner();
  }

  Future<void> _initializeScanner() async {
    if (!mounted ||
        _completed ||
        _initializationInProgress ||
        _controller.value.isRunning ||
        _controller.value.isStarting) {
      return;
    }
    _initializationInProgress = true;
    setState(() {
      _isInitializing = true;
      _cameraStartFailed = false;
      _cameraPermissionDenied = false;
      _cameraPermissionPermanentlyDenied = false;
      _cameraStartFailureDetails = null;
      _cameraStartException = null;
    });
    try {
      if (!kIsWeb) {
        var permission = await Permission.camera.status;
        if (mounted) setState(() => _cameraPermissionStatus = permission);
        if (!permission.isGranted) {
          permission = await Permission.camera.request();
          if (mounted) setState(() => _cameraPermissionStatus = permission);
        }
        if (!permission.isGranted) {
          if (mounted) {
            setState(() {
              _cameraPermissionDenied = true;
              _cameraPermissionPermanentlyDenied =
                  permission.isPermanentlyDenied;
              _isInitializing = false;
            });
          }
          return;
        }
      }
      _cameraPermissionGranted = true;
      await _controller.start();
      if (!mounted) return;
      final error = _controller.value.error;
      if (error != null) {
        _showCameraStartError(error);
      } else {
        setState(() {
          _cameraStartFailed = false;
          _isInitializing = false;
        });
      }
    } on MobileScannerException catch (error) {
      _showCameraStartError(error);
    } on PlatformException catch (error) {
      _showCameraStartError(error);
    } on MissingPluginException catch (error) {
      _showCameraStartError(error);
    } on UnsupportedError catch (error) {
      _showCameraStartError(error);
    } on Object catch (error) {
      _showCameraStartError(error);
    } finally {
      _initializationInProgress = false;
      if (mounted && _isInitializing && !_cameraPermissionDenied) {
        setState(() => _isInitializing = false);
      }
    }
  }

  void _showCameraStartError([Object? error]) {
    if (!mounted) return;
    setState(() {
      _cameraStartFailed = true;
      _cameraStartException = error is MobileScannerException ? error : null;
      _cameraStartFailureDetails = error?.toString();
      _isInitializing = false;
    });
  }

  void _retryScanner() => unawaited(_initializeScanner());

  Future<void> _openCameraSettings() async {
    _waitingForSettings = true;
    final opened = await openAppSettings();
    if (!opened && mounted) {
      _waitingForSettings = false;
      setState(() {
        _cameraPermissionDenied = true;
        _cameraPermissionPermanentlyDenied = true;
      });
    }
  }

  void _useDemoPayload() {
    _completed = true;
    Navigator.of(context).pop(widget.demoPayload);
  }

  Future<void> _pastePayload() async {
    final controller = TextEditingController();
    try {
      await _controller.stop();
    } on Object {
      // Keep the manual input path available if the camera already stopped.
    }
    if (!mounted) {
      controller.dispose();
      return;
    }
    final value = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(widget.pasteLabel),
        content: TextField(
          controller: controller,
          autofocus: true,
          minLines: 3,
          maxLines: 7,
          decoration: const InputDecoration(
            hintText: 'Paste PranaCare QR route or JSON payload',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.pop(dialogContext, controller.text.trim()),
            child: Text(widget.pasteLabel),
          ),
        ],
      ),
    );
    controller.dispose();
    if (value != null && value.isNotEmpty && mounted) {
      _completed = true;
      await _controller.stop();
      if (mounted) Navigator.of(context).pop(value);
    } else if (mounted && !_completed) {
      try {
        await _controller.start();
      } on Object catch (error) {
        _showCameraStartError(error);
      }
    }
  }

  void _onDetect(BarcodeCapture capture) {
    if (!mounted || _completed) return;
    for (final barcode in capture.barcodes) {
      final rawValue = barcode.rawValue ?? barcode.displayValue;
      if (rawValue == null || rawValue.trim().isEmpty) continue;
      _completed = true;
      unawaited(_controller.stop());
      Navigator.of(context).pop(rawValue);
      return;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_controller.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.title)),
    body: Column(
      children: [
        Expanded(
          child: Stack(
            fit: StackFit.expand,
            children: [
              MobileScanner(
                controller: _controller,
                onDetect: _onDetect,
                errorBuilder: (context, error) =>
                    _cameraErrorView(error: error),
              ),
              if (_isInitializing)
                Positioned.fill(
                  child: ColoredBox(
                    color: PranaDriveTheme.background.withValues(alpha: 0.96),
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const CircularProgressIndicator(
                            color: PranaDriveTheme.brand,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            widget.checkingLabel,
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: PranaDriveTheme.text),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              if (_cameraPermissionDenied || _cameraStartFailed)
                Positioned.fill(child: _cameraErrorView()),
              if (!_isInitializing &&
                  !_cameraPermissionDenied &&
                  !_cameraStartFailed)
                Center(
                  child: Container(
                    width: 260,
                    height: 190,
                    decoration: BoxDecoration(
                      border: Border.all(color: Colors.white, width: 3),
                      borderRadius: BorderRadius.circular(20),
                    ),
                  ),
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: _pastePayload,
                  icon: const Icon(Icons.content_paste_rounded),
                  label: Text(widget.pasteLabel),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(52),
                    textStyle: const TextStyle(fontWeight: FontWeight.w900),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: _useDemoPayload,
                  icon: const Icon(Icons.science_outlined),
                  label: Text(widget.demoLabel),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(52),
                    textStyle: const TextStyle(fontWeight: FontWeight.w900),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _cameraErrorView({MobileScannerException? error}) => ColoredBox(
    color: PranaDriveTheme.background,
    child: Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              _cameraPermissionDenied
                  ? _cameraPermissionPermanentlyDenied
                        ? widget.permissionSettingsLabel
                        : widget.permissionNeededLabel
                  : widget.cameraErrorLabel,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: PranaDriveTheme.text,
                fontSize: 18,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              'Camera permission: '
              '${_cameraPermissionStatus?.toString().split('.').last ?? 'unknown'}\n'
              'Initialized: ${_controller.value.isInitialized}  •  '
              'Running: ${_controller.value.isRunning}\n'
              'Error code: '
              '${(error ?? _cameraStartException ?? _controller.value.error)?.errorCode.name ?? 'none'}\n'
              'Message: '
              '${error?.errorDetails?.message ?? _cameraStartException?.errorDetails?.message ?? _cameraStartFailureDetails ?? 'none'}',
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: PranaDriveTheme.mutedText,
                fontSize: 12,
              ),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                if (_cameraPermissionDenied &&
                    !_cameraPermissionPermanentlyDenied)
                  FilledButton.icon(
                    onPressed: _retryScanner,
                    icon: const Icon(Icons.refresh_rounded),
                    label: Text(widget.retryLabel),
                  ),
                if (_cameraPermissionDenied)
                  FilledButton.icon(
                    onPressed: _openCameraSettings,
                    icon: const Icon(Icons.settings_rounded),
                    label: Text(widget.settingsLabel),
                  )
                else
                  FilledButton.icon(
                    onPressed: _retryScanner,
                    icon: const Icon(Icons.refresh_rounded),
                    label: Text(widget.retryLabel),
                  ),
                OutlinedButton.icon(
                  onPressed: _useDemoPayload,
                  icon: const Icon(Icons.science_outlined),
                  label: Text(widget.demoLabel),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}
