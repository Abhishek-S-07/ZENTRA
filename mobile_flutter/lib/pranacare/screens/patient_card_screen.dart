import 'package:material_ui/material_ui.dart';
import '../models/pranacare_models.dart';
import '../pranacare_theme.dart';
import '../state/pranacare_controller.dart';
import '../widgets/status_badges.dart';

/// Dedicated mobile-friendly view displayed when scanning a Patient QR Code
/// or navigating directly to `/patient-card/<patient_id>`.
class PatientCardScreen extends StatefulWidget {
  final PranaCareController controller;
  final String rawPayload;
  final PatientCardData? initialData;

  const PatientCardScreen({
    super.key,
    required this.controller,
    required this.rawPayload,
    this.initialData,
  });

  @override
  State<PatientCardScreen> createState() => _PatientCardScreenState();
}

class _PatientCardScreenState extends State<PatientCardScreen> {
  bool _loading = true;
  bool _invalid = false;
  PatientCardData? _card;

  @override
  void initState() {
    super.initState();
    _loadCard();
  }

  Future<void> _loadCard() async {
    final parsed =
        widget.initialData ?? PatientCardData.parseQrPayload(widget.rawPayload);
    if (parsed == null) {
      if (mounted) {
        setState(() {
          _invalid = true;
          _loading = false;
        });
      }
      return;
    }

    // Show embedded fallback immediately if available while refreshing from backend
    if (parsed.fullName.isNotEmpty && mounted) {
      setState(() => _card = parsed);
    }

    final live = await widget.controller.api.fetchPatientCardById(parsed.patientId);
    if (!mounted) return;

    if (live != null) {
      setState(() {
        _card = live;
        _loading = false;
      });
      return;
    }

    // Offline fallback: use embedded payload or matching local profile
    if (parsed.fullName.isNotEmpty) {
      setState(() {
        _card = parsed;
        _loading = false;
      });
    } else if (parsed.patientId == widget.controller.patientCardId) {
      setState(() {
        _card = widget.controller.buildLocalPatientCard();
        _loading = false;
      });
    } else {
      setState(() {
        _invalid = true;
        _loading = false;
      });
    }
  }

  void _speakCard() {
    final card = _card;
    if (card == null) return;
    final eligibleText = card.eligibleSchemes.isEmpty
        ? 'No eligible schemes.'
        : 'Eligible schemes: ${card.eligibleSchemes.join(', ')}.';
    final appliedText = card.appliedSchemes.isEmpty
        ? 'No schemes applied yet.'
        : 'Applied schemes: ${card.appliedSchemes.map((s) => '${s.name} (${s.status})').join(', ')}.';
    widget.controller.speakText(
      '${card.fullName}, Age ${card.age}. Blood group ${card.bloodGroup}. $eligibleText $appliedText',
      onUnavailable: () {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(widget.controller.tr('tts_unavailable'))),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: PranaCareTheme.card,
        foregroundColor: PranaCareTheme.primary,
        elevation: 0,
        title: const Text(
          'Patient Health Card',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        actions: [
          if (_card != null)
            IconButton(
              tooltip: widget.controller.tr('read_aloud'),
              onPressed: _speakCard,
              icon: const Icon(Icons.volume_up),
            ),
        ],
      ),
      body: Container(
        decoration: const BoxDecoration(gradient: PranaCareTheme.canvasGradient),
        child: _loading && _card == null
            ? const Center(child: CircularProgressIndicator())
            : _invalid || _card == null
                ? _buildInvalidState(context)
                : _buildCardContent(context, _card!),
      ),
    );
  }

  Widget _buildInvalidState(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Container(
          padding: const EdgeInsets.all(20),
          decoration: PranaCareTheme.cardDecoration(
            gradient: PranaCareTheme.redSoftGradient,
            borderColor: PranaCareTheme.criticalRed,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.qr_code_2_outlined,
                size: 52,
                color: PranaCareTheme.criticalRed,
              ),
              const SizedBox(height: 12),
              const Text(
                'Invalid or Expired QR Code',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: PranaCareTheme.criticalRedText,
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'This code does not match a valid PranaLink patient card. Please scan again.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 14,
                  color: PranaCareTheme.criticalRedText,
                ),
              ),
              const SizedBox(height: 16),
              GradientActionButton(
                label: 'Go Back',
                icon: Icons.arrow_back,
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCardContent(BuildContext context, PatientCardData card) {
    final isUnknown = card.bloodGroup.toUpperCase() == 'UNKNOWN';

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 1. Basic Details Card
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
                      child: StatusPill(
                        label: card.isFromFallback
                            ? 'Offline QR Summary'
                            : 'Live Verified',
                        icon: card.isFromFallback
                            ? Icons.offline_pin_outlined
                            : Icons.verified_outlined,
                        backgroundColor: card.isFromFallback
                            ? PranaCareTheme.alertAmberBg
                            : PranaCareTheme.verifiedGreenBg,
                        textColor: card.isFromFallback
                            ? PranaCareTheme.alertAmberText
                            : PranaCareTheme.verifiedGreenText,
                      ),
                    ),
                    Text(
                      card.patientId,
                      style: const TextStyle(
                        fontSize: 12,
                        fontFamily: 'monospace',
                        color: PranaCareTheme.textSecondary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Text(
                  card.fullName,
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    color: PranaCareTheme.textPrimary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Age: ${card.age} years',
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: PranaCareTheme.textSecondary,
                  ),
                ),
                const SizedBox(height: 14),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  decoration: BoxDecoration(
                    gradient: isUnknown
                        ? const LinearGradient(
                            colors: [PranaCareTheme.alertAmber, Color(0xFFB45309)],
                          )
                        : PranaCareTheme.criticalGradient,
                    borderRadius: BorderRadius.circular(PranaCareTheme.radius),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.water_drop, color: Colors.white, size: 28),
                      const SizedBox(width: 10),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'BLOOD GROUP',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: Colors.white70,
                            ),
                          ),
                          Text(
                            card.bloodGroup,
                            style: const TextStyle(
                              fontSize: 24,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 14),

          // 2. Eligible Schemes Card
          Container(
            padding: const EdgeInsets.all(16),
            decoration: PranaCareTheme.cardDecoration(
              gradient: PranaCareTheme.cardGradient,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Eligible Schemes',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: PranaCareTheme.textPrimary,
                  ),
                ),
                const SizedBox(height: 10),
                if (card.eligibleSchemes.isEmpty)
                  const Text(
                    'No eligible schemes found',
                    style: TextStyle(color: PranaCareTheme.textSecondary),
                  )
                else
                  for (final schemeName in card.eligibleSchemes)
                    Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: PranaCareTheme.canvas,
                        borderRadius: BorderRadius.circular(PranaCareTheme.radius),
                        border: Border.all(color: PranaCareTheme.border),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              schemeName,
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          StatusPill.verified('Eligible'),
                        ],
                      ),
                    ),
              ],
            ),
          ),

          const SizedBox(height: 14),

          // 3. Already Applied Schemes Card
          Container(
            padding: const EdgeInsets.all(16),
            decoration: PranaCareTheme.cardDecoration(
              gradient: PranaCareTheme.cardGradient,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Already Applied Schemes',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: PranaCareTheme.textPrimary,
                  ),
                ),
                const SizedBox(height: 10),
                if (card.appliedSchemes.isEmpty)
                  const Text(
                    'No schemes applied yet',
                    style: TextStyle(color: PranaCareTheme.textSecondary),
                  )
                else
                  for (final item in card.appliedSchemes)
                    Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: PranaCareTheme.canvas,
                        borderRadius: BorderRadius.circular(PranaCareTheme.radius),
                        border: Border.all(color: PranaCareTheme.border),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  item.name,
                                  style: const TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                if (item.date != null && item.date!.isNotEmpty) ...[
                                  const SizedBox(height: 2),
                                  Text(
                                    'Applied on ${item.date}',
                                    style: const TextStyle(
                                      fontSize: 13,
                                      color: PranaCareTheme.textSecondary,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          _buildAppliedStatusPill(item.status),
                        ],
                      ),
                    ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  StatusPill _buildAppliedStatusPill(String status) {
    final lower = status.toLowerCase();
    if (lower == 'approved') {
      return StatusPill.verified(status);
    }
    if (lower == 'pending') {
      return StatusPill.warning(status, icon: Icons.hourglass_bottom);
    }
    return StatusPill.info(status, icon: Icons.check_circle_outline);
  }
}
