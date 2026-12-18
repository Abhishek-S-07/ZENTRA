import 'package:material_ui/material_ui.dart';
import '../pranacare_theme.dart';
import '../state/pranacare_controller.dart';
import '../widgets/health_upload_sheet.dart';
import '../widgets/scheme_edit_sheet.dart';
import '../widgets/status_badges.dart';

/// Screen 2: Scheme Wallet & DPDP Consent Access History.
class SchemeWalletScreen extends StatelessWidget {
  final PranaCareController controller;

  const SchemeWalletScreen({super.key, required this.controller});

  void _showSnack(BuildContext context, String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  void _viewLinkedDoc(BuildContext context, String docName) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(docName),
        content: Text(
          'Linked insurance document for ${controller.primaryScheme.title}.\n'
          '${controller.primaryScheme.policySubtitle}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(controller.tr('close')),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmWithdraw(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(controller.tr('withdraw_access')),
        content: Text(controller.tr('withdraw_confirm')),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(controller.tr('cancel')),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: PranaCareTheme.criticalRed,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(controller.tr('withdraw')),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      controller.withdrawConsentAccess();
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final primary = c.primaryScheme;
    final secondary = c.secondaryScheme;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 1. Primary Scheme Card (CMCHIS)
          Container(
            padding: const EdgeInsets.all(16),
            decoration: PranaCareTheme.cardDecoration(
              gradient: PranaCareTheme.cardGradient,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: const BoxDecoration(
                        color: PranaCareTheme.verifiedGreenBg,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.account_balance,
                        color: PranaCareTheme.verifiedGreenText,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            primary.title,
                            style: const TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                              color: PranaCareTheme.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            primary.policySubtitle,
                            style: const TextStyle(
                              fontSize: 13,
                              fontFamily: 'monospace',
                              color: PranaCareTheme.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    primary.verified
                        ? StatusPill.verified(c.tr('eligible'))
                        : StatusPill.warning(c.tr('not_verified')),
                    if (primary.linkedDocName != null)
                      InkWell(
                        onTap: () => _viewLinkedDoc(context, primary.linkedDocName!),
                        borderRadius: BorderRadius.circular(999),
                        child: Container(
                          constraints: const BoxConstraints(minHeight: 40),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: PranaCareTheme.canvas,
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(color: PranaCareTheme.border),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.attach_file,
                                size: 16,
                                color: PranaCareTheme.primary,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                '${primary.linkedDocName} • ${c.tr('view')}',
                                style: const TextStyle(
                                  fontSize: 13,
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
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: PranaCareTheme.canvas,
                    borderRadius: BorderRadius.circular(PranaCareTheme.radius),
                    border: Border.all(color: PranaCareTheme.border),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(
                        Icons.local_hospital_outlined,
                        size: 20,
                        color: PranaCareTheme.textSecondary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          c.tr('scheme_routing_note'),
                          style: const TextStyle(
                            fontSize: 14,
                            color: PranaCareTheme.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                OutlinedButton.icon(
                  onPressed: () => showSchemeEditSheet(context, c),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(double.infinity, 52),
                  ),
                  icon: const Icon(Icons.sync),
                  label: Text(
                    c.tr('switch_edit_scheme'),
                    textAlign: TextAlign.center,
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 14),

          // 2. Secondary Card (PM-JAY / Private Insurance)
          InkWell(
            onTap: () => showHealthUploadSheet(
              context,
              c,
              initialDocType: 'INSURANCE_CARD',
            ),
            borderRadius: BorderRadius.circular(PranaCareTheme.radius),
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: PranaCareTheme.cardDecoration(
                gradient: PranaCareTheme.cardGradient,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        c.tr('pmjay_title'),
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: PranaCareTheme.textPrimary,
                        ),
                      ),
                      secondary.verified
                          ? StatusPill.verified(c.tr('eligible'))
                          : StatusPill.warning(c.tr('not_verified')),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: PranaCareTheme.canvas,
                      borderRadius: BorderRadius.circular(PranaCareTheme.radius),
                      border: Border.all(color: PranaCareTheme.border),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.photo_camera_outlined,
                          size: 20,
                          color: PranaCareTheme.primary,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            secondary.verified && secondary.linkedDocName != null
                                ? secondary.policySubtitle
                                : c.tr('upload_card_helper'),
                            style: const TextStyle(
                              fontSize: 14,
                              color: PranaCareTheme.textSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 14),

          // 3. DPDP Consent & Access History Card
          Container(
            padding: const EdgeInsets.all(16),
            decoration: PranaCareTheme.cardDecoration(
              gradient: PranaCareTheme.cardGradient,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  c.tr('dpdp_history_title'),
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    const Icon(
                      Icons.lock_outline,
                      size: 16,
                      color: PranaCareTheme.textSecondary,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        c.tr('dpdp_compliant'),
                        style: const TextStyle(
                          fontSize: 13,
                          color: PranaCareTheme.textSecondary,
                        ),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: () {
                        final latest = c.consentReceipts.isNotEmpty
                            ? '${c.consentReceipts.first.requester}. '
                                '${c.consentReceipts.first.purpose}. '
                                '${c.consentReceipts.first.sharedScope}.'
                            : c.tr('dpdp_history_title');
                        c.speakText(
                          latest,
                          onUnavailable: () =>
                              _showSnack(context, c.tr('tts_unavailable')),
                        );
                      },
                      icon: const Icon(Icons.volume_up, size: 18),
                      label: Text(c.tr('listen')),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                for (final r in c.consentReceipts) ...[
                  Container(
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: PranaCareTheme.canvas,
                      borderRadius: BorderRadius.circular(PranaCareTheme.radius),
                      border: Border.all(color: PranaCareTheme.border),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          r.requester.contains('Ambulance')
                              ? Icons.local_shipping_outlined
                              : Icons.person_outline,
                          size: 20,
                          color: PranaCareTheme.textSecondary,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                r.requester,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 15,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${c.tr('purpose')}: ${r.purpose}',
                                style: const TextStyle(
                                  fontSize: 14,
                                  color: PranaCareTheme.textSecondary,
                                ),
                              ),
                              Text(
                                '${c.tr('shared')}: ${r.sharedScope}',
                                style: const TextStyle(
                                  fontSize: 14,
                                  color: PranaCareTheme.textSecondary,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Wrap(
                                spacing: 10,
                                runSpacing: 4,
                                children: [
                                  Text(
                                    '${c.tr('ref')}: ${r.consentId}',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontFamily: 'monospace',
                                      color: PranaCareTheme.textSecondary,
                                    ),
                                  ),
                                  if (r.expiryLabel != null)
                                    Text(
                                      c.tr('expires_in_60'),
                                      style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color: PranaCareTheme.alertAmberText,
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
                ],
                const SizedBox(height: 6),
                Center(
                  child: TextButton(
                    onPressed: () => _confirmWithdraw(context),
                    child: Text(
                      c.tr('withdraw_access'),
                      style: const TextStyle(
                        color: PranaCareTheme.criticalRedText,
                        decoration: TextDecoration.underline,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                GradientActionButton(
                  label: c.tr('acknowledge'),
                  icon: Icons.check_circle_outline,
                  onPressed: () =>
                      _showSnack(context, c.tr('acknowledged_snack')),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
