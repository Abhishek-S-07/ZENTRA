import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';
import '../models/pranacare_models.dart';
import '../pranacare_theme.dart';
import '../state/pranacare_controller.dart';
import '../widgets/health_form_sheet.dart';
import '../widgets/health_upload_sheet.dart';
import '../widgets/status_badges.dart';
import 'patient_card_screen.dart';
import 'qr_scanner_screen.dart';

/// Screen 1: Emergency ID Hero Card, Unconscious Toggle, Consent Row,
/// Emergency Readiness Bar, and Attached Health Documents.
class ProfileScreen extends StatelessWidget {
  final PranaCareController controller;

  const ProfileScreen({super.key, required this.controller});

  void _showSnack(BuildContext context, String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _confirmDelete(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(controller.tr('delete_confirm_title')),
        content: Text(controller.tr('delete_confirm_body')),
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
            child: Text(controller.tr('delete')),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      controller.deleteLocalProfile();
    }
  }

  void _previewDocument(BuildContext context, HealthDocument doc) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(doc.displayName),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Type: ${doc.docType}'),
            const SizedBox(height: 6),
            Text('Size: ${doc.formattedSize}'),
            const SizedBox(height: 6),
            Text('Status: ${doc.synced ? controller.tr('synced') : controller.tr('queued_offline')}'),
            if (doc.note.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text('Note: ${doc.note}'),
            ],
            const SizedBox(height: 10),
            Text(
              controller.tr('doc_disclaimer'),
              style: const TextStyle(
                fontSize: 12,
                color: PranaCareTheme.textSecondary,
              ),
            ),
          ],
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

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final p = c.profile;
    final score = c.readinessScore;

    if (c.isProfileDeleted) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.person_off_outlined,
                size: 48,
                color: PranaCareTheme.textSecondary,
              ),
              const SizedBox(height: 12),
              Text(
                c.tr('delete_confirm_body'),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: c.restoreDemoProfile,
                child: Text(c.tr('restore_demo')),
              ),
            ],
          ),
        ),
      );
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 1. Alert Amber Unconscious / Emergency Mode Toggle Card
          Container(
            padding: const EdgeInsets.all(14),
            decoration: PranaCareTheme.cardDecoration(
              gradient: PranaCareTheme.amberSoftGradient,
              borderColor: PranaCareTheme.alertAmber,
              borderWidth: 1.5,
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.warning_amber_rounded,
                  color: PranaCareTheme.alertAmberText,
                  size: 26,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        c.tr('unconscious_title'),
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: PranaCareTheme.alertAmberText,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        p.unconsciousMode
                            ? c.tr('unconscious_active_note')
                            : c.tr('unconscious_sub'),
                        style: const TextStyle(
                          fontSize: 13,
                          color: PranaCareTheme.alertAmberText,
                        ),
                      ),
                    ],
                  ),
                ),
                Switch(
                  value: p.unconsciousMode,
                  activeThumbColor: PranaCareTheme.alertAmber,
                  onChanged: (v) => c.toggleUnconsciousMode(v),
                ),
              ],
            ),
          ),

          const SizedBox(height: 14),

          // 2. Hero Emergency ID Card
          Container(
            padding: const EdgeInsets.all(16),
            decoration: PranaCareTheme.cardDecoration(
              gradient: PranaCareTheme.cardGradient,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  c.tr('emergency_id_card'),
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: PranaCareTheme.textPrimary,
                  ),
                ),
                const SizedBox(height: 12),

                // QR + Identity Row
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Column(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: PranaCareTheme.border),
                          ),
                          child: QrImageView(
                            data: c.buildPatientQrPayload(),
                            version: QrVersions.auto,
                            errorCorrectionLevel: QrErrorCorrectLevel.M,
                            backgroundColor: Colors.white,
                            size: 96,
                            padding: const EdgeInsets.all(8),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          c.tr('scan_for_er'),
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: PranaCareTheme.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            TextButton.icon(
                              onPressed: () {
                                Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    builder: (_) => PatientCardScreen(
                                      controller: c,
                                      rawPayload: c.buildPatientQrPayload(),
                                    ),
                                  ),
                                );
                              },
                              style: TextButton.styleFrom(
                                minimumSize: const Size(0, 36),
                                padding: const EdgeInsets.symmetric(horizontal: 6),
                              ),
                              icon: const Icon(Icons.badge_outlined, size: 15),
                              label: const Text(
                                'View Card',
                                style: TextStyle(fontSize: 12),
                              ),
                            ),
                            TextButton.icon(
                              onPressed: () {
                                Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    builder: (_) => QrScannerScreen(controller: c),
                                  ),
                                );
                              },
                              style: TextButton.styleFrom(
                                minimumSize: const Size(0, 36),
                                padding: const EdgeInsets.symmetric(horizontal: 6),
                              ),
                              icon: const Icon(Icons.qr_code_scanner, size: 15),
                              label: const Text(
                                'Scan',
                                style: TextStyle(fontSize: 12),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${p.fullName} (${p.age}, ${p.sex.substring(0, 1)})',
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                              color: PranaCareTheme.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            c.tr('abha_id_label'),
                            style: const TextStyle(
                              fontSize: 12,
                              color: PranaCareTheme.textSecondary,
                            ),
                          ),
                          Text(
                            p.unconsciousMode ? 'UNKNOWN' : p.abhaId,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              fontFamily: 'monospace',
                              color: PranaCareTheme.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 8),
                          OutlinedButton.icon(
                            onPressed: () => c.speakText(
                              c.buildProfileSpeechSummary(),
                              onUnavailable: () =>
                                  _showSnack(context, c.tr('tts_unavailable')),
                            ),
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(0, 40),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                              side: const BorderSide(color: PranaCareTheme.border),
                            ),
                            icon: const Icon(Icons.volume_up, size: 18),
                            label: Text(c.tr('read_summary')),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 14),

                // Oversized Bold Critical Red Blood Group Banner
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                  decoration: BoxDecoration(
                    gradient: p.unconsciousMode
                        ? const LinearGradient(
                            colors: [PranaCareTheme.alertAmber, Color(0xFFB45309)],
                          )
                        : PranaCareTheme.criticalGradient,
                    borderRadius: BorderRadius.circular(PranaCareTheme.radius),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x26DC2626),
                        blurRadius: 8,
                        offset: Offset(0, 3),
                      ),
                    ],
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.water_drop, color: Colors.white, size: 30),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              p.unconsciousMode
                                  ? 'UNKNOWN'
                                  : (p.bloodGroup == 'O-'
                                      ? 'O-Negative (O-)'
                                      : p.bloodGroup),
                              style: const TextStyle(
                                fontSize: 26,
                                fontWeight: FontWeight.w800,
                                color: Colors.white,
                              ),
                            ),
                            Text(
                              p.unconsciousMode
                                  ? c.tr('unknown_blood_badge')
                                  : c.tr('critical_rare_blood'),
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 12),

                // Allergies, Chronic Conditions, Medications Pills
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final allergy in p.allergies)
                      StatusPill.warning(
                        '${c.tr('allergy_prefix')}: $allergy',
                      ),
                    for (final cond in p.chronicConditions)
                      StatusPill.critical(
                        cond,
                        icon: Icons.medical_services_outlined,
                      ),
                    for (final med in p.medications)
                      StatusPill.info(
                        '${c.tr('meds_prefix')}: $med',
                        icon: Icons.medication_outlined,
                      ),
                  ],
                ),

                const SizedBox(height: 12),

                // Emergency Contact Box (1-tap visual cue)
                InkWell(
                  onTap: () => _showSnack(
                    context,
                    '${c.tr('ice_contact')}: ${p.emergencyContactName} • ${p.emergencyPhone}',
                  ),
                  borderRadius: BorderRadius.circular(PranaCareTheme.radius),
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: PranaCareTheme.canvas,
                      borderRadius: BorderRadius.circular(PranaCareTheme.radius),
                      border: Border.all(color: PranaCareTheme.border),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 38,
                          height: 38,
                          decoration: BoxDecoration(
                            color: PranaCareTheme.primaryContainer,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(
                            Icons.phone_in_talk,
                            color: PranaCareTheme.primary,
                            size: 20,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${c.tr('ice_contact')}:',
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: PranaCareTheme.textPrimary,
                                ),
                              ),
                              Text(
                                '${p.emergencyContactName} • ${p.emergencyPhone}',
                                style: const TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                  color: PranaCareTheme.textSecondary,
                                ),
                              ),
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

          const SizedBox(height: 14),

          // 3. Compact Consent Row: Share in Emergency + Delete Profile
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: PranaCareTheme.card,
              borderRadius: BorderRadius.circular(PranaCareTheme.radius),
              border: Border.all(color: PranaCareTheme.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.verified_user,
                      color: PranaCareTheme.primary,
                      size: 20,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        p.shareInEmergency
                            ? c.tr('share_emergency_on')
                            : c.tr('share_emergency_off'),
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Switch(
                      value: p.shareInEmergency,
                      activeThumbColor: PranaCareTheme.primary,
                      onChanged: c.toggleShareInEmergency,
                    ),
                  ],
                ),
                TextButton(
                  onPressed: () => _confirmDelete(context),
                  style: TextButton.styleFrom(
                    minimumSize: const Size(0, 48),
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                  ),
                  child: Text(
                    c.tr('delete_profile'),
                    style: const TextStyle(
                      color: PranaCareTheme.criticalRedText,
                      decoration: TextDecoration.underline,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 14),

          // 4. Emergency Readiness & Attached Health Documents Card
          Container(
            padding: const EdgeInsets.all(16),
            decoration: PranaCareTheme.cardDecoration(
              gradient: PranaCareTheme.cardGradient,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  c.tr('health_doc_progress'),
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    const Icon(
                      Icons.bar_chart,
                      size: 18,
                      color: PranaCareTheme.primary,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        '${c.tr('readiness_label')}: $score ${c.tr('of_4_complete')}',
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 14,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: LinearProgressIndicator(
                    value: score / 4.0,
                    minHeight: 10,
                    backgroundColor: PranaCareTheme.primaryContainer,
                    valueColor: const AlwaysStoppedAnimation<Color>(
                      PranaCareTheme.primary,
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  c.tr('attached_docs'),
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 10),
                if (c.documents.isEmpty)
                  Text(
                    c.tr('no_docs_yet'),
                    style: const TextStyle(color: PranaCareTheme.textSecondary),
                  )
                else
                  for (final doc in c.documents) ...[
                    InkWell(
                      onTap: () => _previewDocument(context, doc),
                      borderRadius: BorderRadius.circular(PranaCareTheme.radius),
                      child: Container(
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: PranaCareTheme.canvas,
                          borderRadius: BorderRadius.circular(PranaCareTheme.radius),
                          border: Border.all(color: PranaCareTheme.border),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 40,
                              height: 40,
                              decoration: BoxDecoration(
                                color: PranaCareTheme.card,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: PranaCareTheme.border),
                              ),
                              child: Icon(
                                doc.mimeType.contains('pdf')
                                    ? Icons.picture_as_pdf_outlined
                                    : Icons.description_outlined,
                                color: PranaCareTheme.primary,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    doc.displayName,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                      fontSize: 15,
                                    ),
                                  ),
                                  Text(
                                    '${doc.docType} • ${doc.formattedSize}',
                                    style: const TextStyle(
                                      fontSize: 13,
                                      color: PranaCareTheme.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            doc.synced
                                ? StatusPill.verified(c.tr('synced'))
                                : StatusPill.warning(
                                    c.tr('queued_offline'),
                                    icon: Icons.cloud_off,
                                  ),
                          ],
                        ),
                      ),
                    ),
                  ],
                Text(
                  c.tr('doc_disclaimer'),
                  style: const TextStyle(
                    fontSize: 12,
                    color: PranaCareTheme.textSecondary,
                  ),
                ),
                const SizedBox(height: 14),

                // Bottom Action Row
                OutlinedButton.icon(
                  onPressed: () => showHealthFormSheet(context, c),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(double.infinity, 52),
                  ),
                  icon: const Icon(Icons.edit_outlined),
                  label: Text(
                    c.tr('edit_health_details'),
                    textAlign: TextAlign.center,
                  ),
                ),
                const SizedBox(height: 10),
                GradientActionButton(
                  label: c.tr('upload_report_card'),
                  icon: Icons.add_a_photo_outlined,
                  onPressed: () => showHealthUploadSheet(context, c),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
