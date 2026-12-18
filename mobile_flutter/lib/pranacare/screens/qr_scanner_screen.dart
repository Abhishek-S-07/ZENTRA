import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import '../pranacare_theme.dart';
import '../state/pranacare_controller.dart';
import '../widgets/status_badges.dart';
import 'patient_card_screen.dart';

/// In-app QR Scanner with debounce lock and clean camera permission fallback.
class QrScannerScreen extends StatefulWidget {
  final PranaCareController controller;

  const QrScannerScreen({super.key, required this.controller});

  @override
  State<QrScannerScreen> createState() => _QrScannerScreenState();
}

class _QrScannerScreenState extends State<QrScannerScreen> {
  final MobileScannerController _scannerController = MobileScannerController();
  bool _hasScanned = false;

  @override
  void dispose() {
    _scannerController.dispose();
    super.dispose();
  }

  void _handleDecodedValue(String raw) {
    if (_hasScanned) return;
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return;

    setState(() => _hasScanned = true);
    _scannerController.stop();

    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => PatientCardScreen(
          controller: widget.controller,
          rawPayload: trimmed,
        ),
      ),
    );
  }

  Future<void> _openManualTestDialog() async {
    final inputCtrl = TextEditingController(
      text: widget.controller.buildPatientQrPayload(),
    );
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Test / Paste QR Payload'),
        content: TextField(
          controller: inputCtrl,
          maxLines: 3,
          decoration: const InputDecoration(
            labelText: 'QR Route or JSON Payload',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(inputCtrl.text),
            child: const Text('Open Patient Card'),
          ),
        ],
      ),
    );
    inputCtrl.dispose();
    if (result != null && result.trim().isNotEmpty && mounted) {
      _handleDecodedValue(result);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: PranaCareTheme.card,
        foregroundColor: PranaCareTheme.primary,
        title: const Text(
          'Scan Patient QR',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        actions: [
          TextButton.icon(
            onPressed: _openManualTestDialog,
            icon: const Icon(Icons.paste),
            label: const Text('Test / Paste'),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: MobileScanner(
              controller: _scannerController,
              onDetect: (capture) {
                if (_hasScanned) return;
                for (final barcode in capture.barcodes) {
                  final raw = barcode.rawValue;
                  if (raw != null && raw.trim().isNotEmpty) {
                    _handleDecodedValue(raw);
                    break;
                  }
                }
              },
              errorBuilder: (context, error) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Container(
                      padding: const EdgeInsets.all(20),
                      decoration: PranaCareTheme.cardDecoration(
                        gradient: PranaCareTheme.amberSoftGradient,
                        borderColor: PranaCareTheme.alertAmber,
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.no_photography_outlined,
                            size: 48,
                            color: PranaCareTheme.alertAmberText,
                          ),
                          const SizedBox(height: 12),
                          const Text(
                            'Camera Unavailable or Permission Denied',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                              color: PranaCareTheme.alertAmberText,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Allow camera access in settings, or use the button below to test a QR payload directly. (${error.errorCode.name})',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 14,
                              color: PranaCareTheme.alertAmberText,
                            ),
                          ),
                          const SizedBox(height: 16),
                          GradientActionButton(
                            label: 'Test / Paste QR Payload',
                            icon: Icons.qr_code_scanner,
                            onPressed: _openManualTestDialog,
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            color: PranaCareTheme.card,
            child: const Text(
              'Point the camera at a PranaLink Patient QR Code to view profile & scheme status.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                color: PranaCareTheme.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
