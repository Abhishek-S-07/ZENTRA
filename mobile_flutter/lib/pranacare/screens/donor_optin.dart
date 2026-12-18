import 'package:material_ui/material_ui.dart';
import '../pranacare_theme.dart';
import '../state/pranacare_controller.dart';
import '../widgets/status_badges.dart';

/// Screen 3: Blood Donor Opt-In, NBTC Eligibility Engine, & Urgent Alerts.
class DonorOptInScreen extends StatefulWidget {
  final PranaCareController controller;

  const DonorOptInScreen({super.key, required this.controller});

  @override
  State<DonorOptInScreen> createState() => _DonorOptInScreenState();
}

class _DonorOptInScreenState extends State<DonorOptInScreen> {
  static const List<String> _bloodGroups = [
    'O+', 'O-', 'A+', 'A-', 'B+', 'B-', 'AB+', 'AB-'
  ];

  static const List<String> _months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
  ];

  String _formatDate(DateTime dt) {
    final dd = dt.day.toString().padLeft(2, '0');
    final mmm = _months[dt.month - 1];
    return '$dd $mmm ${dt.year}';
  }

  void _showSnack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _pickDob() async {
    final c = widget.controller;
    final picked = await showDatePicker(
      context: context,
      initialDate: c.donorDob,
      firstDate: DateTime(1950),
      lastDate: DateTime.now(),
    );
    if (picked != null) {
      setState(() => c.donorDob = picked);
    }
  }

  Future<void> _pickLastDonation() async {
    final c = widget.controller;
    final picked = await showDatePicker(
      context: context,
      initialDate: c.donorLastDonation ?? DateTime.now().subtract(const Duration(days: 100)),
      firstDate: DateTime(2010),
      lastDate: DateTime.now(),
    );
    if (picked != null) {
      setState(() {
        c.donorLastDonation = picked;
        c.donorNeverDonated = false;
      });
    }
  }

  void _showVoiceDialog() {
    final c = widget.controller;
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(c.tr('voice_dialog_title')),
        content: Text(c.tr('voice_dialog_body')),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(c.tr('close')),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final eligibility = c.evaluateEligibility();
    final req = c.urgentRequest;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 1. Top Urgent Alert Card (unless snoozed)
          if (!req.dismissed) ...[
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                gradient: PranaCareTheme.redSoftGradient,
                borderRadius: BorderRadius.circular(PranaCareTheme.radius),
                border: const Border(
                  left: BorderSide(color: PranaCareTheme.criticalRed, width: 4),
                  top: BorderSide(color: PranaCareTheme.criticalRed),
                  right: BorderSide(color: PranaCareTheme.criticalRed),
                  bottom: BorderSide(color: PranaCareTheme.criticalRed),
                ),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x14DC2626),
                    blurRadius: 8,
                    offset: Offset(0, 2),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(
                        Icons.emergency_share,
                        color: PranaCareTheme.criticalRed,
                        size: 24,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              c.tr('urgent_request_title'),
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                color: PranaCareTheme.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              c.tr('urgent_request_sub'),
                              style: const TextStyle(
                                fontSize: 14,
                                color: PranaCareTheme.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                        tooltip: c.tr('read_aloud'),
                        onPressed: () => c.speakText(
                          '${c.tr('urgent_request_title')}. ${c.tr('urgent_request_sub')}',
                          onUnavailable: () => _showSnack(c.tr('tts_unavailable')),
                        ),
                        icon: const Icon(
                          Icons.volume_up,
                          color: PranaCareTheme.primary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (req.respondedYes)
                    StatusPill.verified(c.tr('donor_confirmed'))
                  else
                    Row(
                      children: [
                        Expanded(
                          flex: 3,
                          child: GradientActionButton(
                            label: c.tr('yes_can_donate'),
                            icon: Icons.check_circle,
                            gradient: PranaCareTheme.verifiedGradient,
                            onPressed: () {
                              c.respondToUrgentRequest(accepted: true);
                              _showSnack(c.tr('donor_confirmed'));
                            },
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          flex: 2,
                          child: OutlinedButton(
                            onPressed: () {
                              c.respondToUrgentRequest(accepted: false);
                              _showSnack(c.tr('donor_snoozed'));
                            },
                            style: OutlinedButton.styleFrom(
                              foregroundColor: PranaCareTheme.textSecondary,
                              side: const BorderSide(
                                color: PranaCareTheme.textSecondary,
                              ),
                            ),
                            child: Text(
                              c.tr('not_now'),
                              textAlign: TextAlign.center,
                            ),
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ),
            const SizedBox(height: 14),
          ],

          // 2. Willing to Donate Blood Toggle Card
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: PranaCareTheme.card,
              borderRadius: BorderRadius.circular(PranaCareTheme.radius),
              border: Border.all(color: PranaCareTheme.border),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.shield_outlined,
                  color: PranaCareTheme.primary,
                  size: 24,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        c.tr('willing_to_donate'),
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        c.tr('donor_privacy_sub'),
                        style: const TextStyle(
                          fontSize: 13,
                          color: PranaCareTheme.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                Switch(
                  value: c.willingToDonate,
                  activeThumbColor: PranaCareTheme.primary,
                  onChanged: (v) => setState(() => c.willingToDonate = v),
                ),
              ],
            ),
          ),

          const SizedBox(height: 14),

          // 3. Eligibility Form Card
          Container(
            padding: const EdgeInsets.all(16),
            decoration: PranaCareTheme.cardDecoration(
              gradient: PranaCareTheme.cardGradient,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  c.tr('eligibility_form'),
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 14),

                // Blood Group Grid
                Text(
                  c.tr('blood_group'),
                  style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
                ),
                const SizedBox(height: 8),
                GridView.count(
                  crossAxisCount: 4,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  mainAxisSpacing: 8,
                  crossAxisSpacing: 8,
                  childAspectRatio: 1.7,
                  children: _bloodGroups.map((bg) {
                    final active = c.donorBloodGroup == bg;
                    return InkWell(
                      onTap: () => setState(() => c.donorBloodGroup = bg),
                      borderRadius: BorderRadius.circular(10),
                      child: Container(
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: active
                              ? PranaCareTheme.primaryContainer
                              : PranaCareTheme.card,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: active
                                ? PranaCareTheme.primary
                                : PranaCareTheme.borderStrong,
                            width: active ? 1.8 : 1,
                          ),
                        ),
                        child: Text(
                          bg,
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 15,
                            color: active
                                ? PranaCareTheme.primary
                                : PranaCareTheme.textPrimary,
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),

                const SizedBox(height: 14),

                // Sex Selector
                Text(
                  c.tr('sex'),
                  style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: _ChoiceBox(
                        label: c.tr('male'),
                        selected: c.donorSex == 'MALE',
                        onTap: () => setState(() => c.donorSex = 'MALE'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _ChoiceBox(
                        label: c.tr('female'),
                        selected: c.donorSex == 'FEMALE',
                        onTap: () => setState(() => c.donorSex = 'FEMALE'),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 14),

                // DOB & Last Donation Pickers
                Row(
                  children: [
                    Expanded(
                      child: _DatePickerTile(
                        label: '${c.tr('dob_label')} (${c.donorAge}y)',
                        value: _formatDate(c.donorDob),
                        onTap: _pickDob,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _DatePickerTile(
                        label: c.tr('last_donation_label'),
                        value: c.donorNeverDonated
                            ? c.tr('never_donated')
                            : (c.donorLastDonation == null
                                ? c.tr('never_donated')
                                : _formatDate(c.donorLastDonation!)),
                        onTap: c.donorNeverDonated ? null : _pickLastDonation,
                      ),
                    ),
                  ],
                ),

                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: Text(c.tr('never_donated')),
                  value: c.donorNeverDonated,
                  activeColor: PranaCareTheme.primary,
                  onChanged: (v) => setState(() => c.donorNeverDonated = v ?? false),
                ),

                const SizedBox(height: 6),

                // Coarse Zone Dropdown
                Text(
                  c.tr('area_label'),
                  style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
                ),
                const SizedBox(height: 6),
                DropdownButtonFormField<String>(
                  initialValue: c.donorZone,
                  isExpanded: true,
                  items: PranaCareController.chennaiZones.map((z) {
                    return DropdownMenuItem(
                      value: z['code'],
                      child: Text(z['label']!),
                    );
                  }).toList(),
                  onChanged: (v) {
                    if (v != null) setState(() => c.donorZone = v);
                  },
                ),

                const SizedBox(height: 8),

                // 24h Emergency Shift Checkbox
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: Text(c.tr('no_shift_24h')),
                  value: c.noEmergencyShift24h,
                  activeColor: PranaCareTheme.primary,
                  onChanged: (v) =>
                      setState(() => c.noEmergencyShift24h = v ?? true),
                ),

                // Unticked DPDP Consent Checkbox
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: Text(c.tr('dpdp_donor_consent')),
                  value: c.donorDpdpConsent,
                  activeColor: PranaCareTheme.primary,
                  onChanged: (v) =>
                      setState(() => c.donorDpdpConsent = v ?? false),
                ),

                const SizedBox(height: 10),

                // Live Auto-Calculated NBTC Eligibility Status Banner
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: PranaCareTheme.cardDecoration(
                    gradient: eligibility.eligible
                        ? PranaCareTheme.greenSoftGradient
                        : PranaCareTheme.amberSoftGradient,
                    borderColor: eligibility.eligible
                        ? PranaCareTheme.verifiedGreen
                        : PranaCareTheme.alertAmber,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        c.tr('eligibility_status'),
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 15,
                          color: eligibility.eligible
                              ? PranaCareTheme.verifiedGreenText
                              : PranaCareTheme.alertAmberText,
                        ),
                      ),
                      const SizedBox(height: 6),
                      if (eligibility.eligible)
                        StatusPill.verified(c.tr('eligible'))
                      else
                        StatusPill.warning(
                          '${c.tr('eligible_again_on')} ${_formatDate(eligibility.nextEligibleDate)}',
                        ),
                      const SizedBox(height: 8),
                      if (!eligibility.eligible)
                        for (final r in eligibility.reasons)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: Text(
                              '• $r',
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: PranaCareTheme.alertAmberText,
                              ),
                            ),
                          ),
                      Text(
                        c.tr('nbtc_rules_note'),
                        style: TextStyle(
                          fontSize: 13,
                          color: eligibility.eligible
                              ? PranaCareTheme.verifiedGreenText
                              : PranaCareTheme.alertAmberText,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        c.tr('clinical_check_note'),
                        style: TextStyle(
                          fontSize: 12,
                          color: eligibility.eligible
                              ? PranaCareTheme.verifiedGreenText
                              : PranaCareTheme.alertAmberText,
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 14),

                // Bottom Action Row: Opt In + 52px Tap to Speak mic button
                Row(
                  children: [
                    Expanded(
                      child: GradientActionButton(
                        label: c.tr('check_optin_btn'),
                        icon: Icons.volunteer_activism_outlined,
                        onPressed: !eligibility.eligible
                            ? null
                            : () async {
                                if (!c.donorDpdpConsent) {
                                  _showSnack(c.tr('consent_required_snack'));
                                  return;
                                }
                                final ok = await c.submitDonorOptIn();
                                if (ok) {
                                  _showSnack(c.tr('optin_success'));
                                }
                              },
                      ),
                    ),
                    const SizedBox(width: 10),
                    InkWell(
                      onTap: _showVoiceDialog,
                      borderRadius: BorderRadius.circular(26),
                      child: Container(
                        constraints: const BoxConstraints(
                          minWidth: 52,
                          minHeight: 52,
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: PranaCareTheme.canvas,
                          borderRadius: BorderRadius.circular(26),
                          border: Border.all(color: PranaCareTheme.borderStrong),
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const Icon(
                              Icons.mic,
                              size: 20,
                              color: PranaCareTheme.primary,
                            ),
                            Text(
                              c.tr('tap_to_speak'),
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: PranaCareTheme.primary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ChoiceBox extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _ChoiceBox({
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
        constraints: const BoxConstraints(minHeight: 48),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected
              ? PranaCareTheme.primaryContainer
              : PranaCareTheme.card,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected
                ? PranaCareTheme.primary
                : PranaCareTheme.borderStrong,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontWeight: FontWeight.w600,
            color: selected
                ? PranaCareTheme.primary
                : PranaCareTheme.textPrimary,
          ),
        ),
      ),
    );
  }
}

class _DatePickerTile extends StatelessWidget {
  final String label;
  final String value;
  final VoidCallback? onTap;

  const _DatePickerTile({
    required this.label,
    required this.value,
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
          color: onTap == null ? PranaCareTheme.slateBg : PranaCareTheme.card,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: PranaCareTheme.borderStrong),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              label,
              style: const TextStyle(
                fontSize: 11,
                color: PranaCareTheme.textSecondary,
              ),
            ),
            const SizedBox(height: 2),
            Row(
              children: [
                Expanded(
                  child: Text(
                    value,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const Icon(
                  Icons.calendar_today_outlined,
                  size: 16,
                  color: PranaCareTheme.textSecondary,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
