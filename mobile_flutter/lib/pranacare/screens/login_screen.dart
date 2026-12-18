import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../pranacare_config.dart';
import '../pranacare_theme.dart';
import '../state/pranacare_controller.dart';
import '../widgets/pranacare_header.dart';
import '../widgets/status_badges.dart';

/// Entry screen: Simulated ABDM M1 Verification + Emergency Bypass.
///
/// Designed for both tech-savvy users and low-literacy/elderly users:
/// - Prominent audio-first Read Aloud in the header and login card
/// - Clear icons and step-by-step fields
/// - Unmistakable Amber gradient Emergency Bypass button
class LoginScreen extends StatefulWidget {
  final PranaCareController controller;

  const LoginScreen({super.key, required this.controller});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final TextEditingController _abhaCtrl = TextEditingController(
    text: PranaCareConfig.defaultAbhaId,
  );
  final TextEditingController _aadhaarCtrl = TextEditingController();
  final TextEditingController _otpCtrl = TextEditingController();

  bool _useAbhaMode = true;
  bool _otpSent = false;
  bool _loading = false;
  String? _errorText;

  @override
  void dispose() {
    _abhaCtrl.dispose();
    _aadhaarCtrl.dispose();
    _otpCtrl.dispose();
    super.dispose();
  }

  void _showSnack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg)),
    );
  }

  Future<void> _handleAbhaLogin() async {
    setState(() {
      _loading = true;
      _errorText = null;
    });
    await widget.controller.loginWithAbha(_abhaCtrl.text);
    if (mounted) setState(() => _loading = false);
  }

  void _handleSendTestOtp() {
    final digits = _aadhaarCtrl.text.replaceAll(RegExp(r'\D'), '');
    if (digits.length != 12) {
      setState(() => _errorText = widget.controller.tr('invalid_aadhaar'));
      return;
    }
    setState(() {
      _otpSent = true;
      _errorText = null;
    });
    _showSnack(widget.controller.tr('otp_sent_snack'));
  }

  void _handleVerifyOtp() {
    final digits = _aadhaarCtrl.text.replaceAll(RegExp(r'\D'), '');
    if (digits.length != 12) {
      setState(() => _errorText = widget.controller.tr('invalid_aadhaar'));
      return;
    }
    if (_otpCtrl.text.trim() != PranaCareConfig.demoSandboxOtp) {
      setState(() => _errorText = widget.controller.tr('invalid_otp'));
      return;
    }
    _aadhaarCtrl.clear();
    _otpCtrl.clear();
    widget.controller.loginWithSandboxOtp();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;

    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(gradient: PranaCareTheme.canvasGradient),
        child: Column(
          children: [
            PranaCareHeader(
              controller: c,
              onReadAloud: () => c.speakText(
                '${c.tr('login_heading')}. ${c.tr('login_subtitle')}. ${c.tr('skip_emergency')}.',
                onUnavailable: () => _showSnack(c.tr('tts_unavailable')),
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Transparency Pill
                    StatusPill.info(
                      c.tr('sandbox_pill'),
                      icon: Icons.verified_user_outlined,
                    ),
                    const SizedBox(height: 14),

                    // Instant Emergency Bypass Card (Top-most for stressed/elderly users)
                    InkWell(
                      onTap: c.skipEmergencyAccess,
                      borderRadius: BorderRadius.circular(PranaCareTheme.radius),
                      child: Container(
                        constraints: const BoxConstraints(minHeight: 68),
                        padding: const EdgeInsets.all(14),
                        decoration: PranaCareTheme.cardDecoration(
                          gradient: PranaCareTheme.amberSoftGradient,
                          borderColor: PranaCareTheme.alertAmber,
                          borderWidth: 1.5,
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 44,
                              height: 44,
                              decoration: BoxDecoration(
                                color: PranaCareTheme.alertAmber,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: const Icon(
                                Icons.emergency_outlined,
                                color: Colors.white,
                                size: 24,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    c.tr('skip_emergency'),
                                    style: const TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w700,
                                      color: PranaCareTheme.alertAmberText,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    c.tr('skip_emergency_sub'),
                                    style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w500,
                                      color: PranaCareTheme.alertAmberText,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const Icon(
                              Icons.arrow_forward_ios_rounded,
                              size: 18,
                              color: PranaCareTheme.alertAmberText,
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),

                    // Main Sign-In Card
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: PranaCareTheme.cardDecoration(
                        gradient: PranaCareTheme.cardGradient,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  c.tr('login_heading'),
                                  style: const TextStyle(
                                    fontSize: 20,
                                    fontWeight: FontWeight.w700,
                                    color: PranaCareTheme.textPrimary,
                                  ),
                                ),
                              ),
                              IconButton(
                                tooltip: c.tr('read_aloud'),
                                onPressed: () => c.speakText(
                                  '${c.tr('login_heading')}. ${c.tr('login_subtitle')}',
                                  onUnavailable: () =>
                                      _showSnack(c.tr('tts_unavailable')),
                                ),
                                icon: const Icon(
                                  Icons.volume_up,
                                  color: PranaCareTheme.primary,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            c.tr('login_subtitle'),
                            style: const TextStyle(
                              fontSize: 15,
                              color: PranaCareTheme.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 16),

                          // Simple Icon-Led Option Switcher
                          Row(
                            children: [
                              Expanded(
                                child: _ModeButton(
                                  icon: Icons.badge_outlined,
                                  label: c.tr('abha_tab'),
                                  selected: _useAbhaMode,
                                  onTap: () => setState(() {
                                    _useAbhaMode = true;
                                    _errorText = null;
                                  }),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: _ModeButton(
                                  icon: Icons.sms_outlined,
                                  label: c.tr('aadhaar_tab'),
                                  selected: !_useAbhaMode,
                                  onTap: () => setState(() {
                                    _useAbhaMode = false;
                                    _errorText = null;
                                  }),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 16),

                          if (_useAbhaMode) ...[
                            TextField(
                              controller: _abhaCtrl,
                              decoration: InputDecoration(
                                labelText: c.tr('abha_label'),
                                prefixIcon: const Icon(Icons.badge_outlined),
                              ),
                            ),
                            const SizedBox(height: 14),
                            GradientActionButton(
                              label: c.tr('verify_abha_btn'),
                              icon: Icons.verified_outlined,
                              loading: _loading,
                              onPressed: _handleAbhaLogin,
                            ),
                          ] else ...[
                            TextField(
                              controller: _aadhaarCtrl,
                              keyboardType: TextInputType.number,
                              maxLength: 12,
                              inputFormatters: [
                                FilteringTextInputFormatter.digitsOnly,
                              ],
                              decoration: InputDecoration(
                                labelText: c.tr('aadhaar_label'),
                                prefixIcon: const Icon(Icons.pin_outlined),
                                counterText: '',
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              c.tr('aadhaar_privacy_note'),
                              style: const TextStyle(
                                fontSize: 12,
                                color: PranaCareTheme.textSecondary,
                              ),
                            ),
                            const SizedBox(height: 12),
                            SizedBox(
                              width: double.infinity,
                              child: OutlinedButton.icon(
                                onPressed: _handleSendTestOtp,
                                icon: const Icon(Icons.send_to_mobile_outlined),
                                label: Text(
                                  c.tr('send_test_otp'),
                                  textAlign: TextAlign.center,
                                ),
                              ),
                            ),
                            if (_otpSent) ...[
                              const SizedBox(height: 12),
                              TextField(
                                controller: _otpCtrl,
                                keyboardType: TextInputType.number,
                                maxLength: 6,
                                inputFormatters: [
                                  FilteringTextInputFormatter.digitsOnly,
                                ],
                                decoration: InputDecoration(
                                  labelText: c.tr('otp_label'),
                                  hintText: PranaCareConfig.demoSandboxOtp,
                                  counterText: '',
                                ),
                              ),
                              const SizedBox(height: 12),
                              GradientActionButton(
                                label: c.tr('verify_otp_btn'),
                                icon: Icons.login,
                                onPressed: _handleVerifyOtp,
                              ),
                            ],
                          ],

                          if (_errorText != null) ...[
                            const SizedBox(height: 10),
                            Text(
                              _errorText!,
                              style: const TextStyle(
                                color: PranaCareTheme.criticalRed,
                                fontWeight: FontWeight.w600,
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ModeButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _ModeButton({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        constraints: const BoxConstraints(minHeight: 54),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: selected
              ? PranaCareTheme.primaryContainer
              : PranaCareTheme.canvas,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected ? PranaCareTheme.primary : PranaCareTheme.border,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              size: 18,
              color: selected
                  ? PranaCareTheme.primary
                  : PranaCareTheme.textSecondary,
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                textAlign: TextAlign.center,
                softWrap: true,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: selected
                      ? PranaCareTheme.primary
                      : PranaCareTheme.textSecondary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
