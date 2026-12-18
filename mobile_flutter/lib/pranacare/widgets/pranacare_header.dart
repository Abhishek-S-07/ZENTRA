import 'package:material_ui/material_ui.dart';
import '../pranacare_l10n.dart';
import '../pranacare_theme.dart';
import '../state/pranacare_controller.dart';

/// Persistent 2-row top header shared by Login and all 3 main tabs.
///
/// Row 1: `PranaCare` title + Online/Offline status pill | Read Aloud + Settings gear.
/// Row 2: Full-width horizontal 5-language pill strip (`EN | தமிழ் | తెలుగు | മലയാളം | ಕನ್ನಡ`).
class PranaCareHeader extends StatelessWidget {
  final PranaCareController controller;
  final VoidCallback onReadAloud;
  final bool showSettings;

  const PranaCareHeader({
    super.key,
    required this.controller,
    required this.onReadAloud,
    this.showSettings = true,
  });

  @override
  Widget build(BuildContext context) {
    final isOnline = controller.isOnline && !controller.offlineMockMode;

    return Container(
      decoration: const BoxDecoration(
        gradient: PranaCareTheme.cardGradient,
        border: Border(bottom: BorderSide(color: PranaCareTheme.border)),
      ),
      child: SafeArea(
        bottom: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Row 1: Brand + Live Status Pill + Read Aloud + Gear
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Row(
                children: [
                  Expanded(
                    child: Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        Text(
                          controller.tr('app_title'),
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w700,
                            color: PranaCareTheme.primary,
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: isOnline
                                ? PranaCareTheme.verifiedGreenBg
                                : PranaCareTheme.alertAmberBg,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 8,
                                height: 8,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: isOnline
                                      ? PranaCareTheme.verifiedGreen
                                      : PranaCareTheme.alertAmber,
                                ),
                              ),
                              const SizedBox(width: 5),
                              Text(
                                isOnline
                                    ? controller.tr('online')
                                    : controller.tr('offline_demo'),
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: isOnline
                                      ? PranaCareTheme.verifiedGreenText
                                      : PranaCareTheme.alertAmberText,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 48),
                    child: OutlinedButton.icon(
                      onPressed: onReadAloud,
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        side: const BorderSide(color: PranaCareTheme.border),
                        backgroundColor: PranaCareTheme.canvas,
                        foregroundColor: PranaCareTheme.textPrimary,
                      ),
                      icon: const Icon(
                        Icons.volume_up,
                        size: 18,
                        color: PranaCareTheme.primary,
                      ),
                      label: Text(
                        controller.tr('read_aloud'),
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                  if (showSettings) ...[
                    const SizedBox(width: 4),
                    IconButton(
                      tooltip: controller.tr('settings'),
                      constraints: const BoxConstraints(
                        minWidth: 48,
                        minHeight: 48,
                      ),
                      onPressed: () => showPranaCareSettingsDialog(
                        context,
                        controller,
                      ),
                      icon: const Icon(
                        Icons.settings_outlined,
                        color: PranaCareTheme.textSecondary,
                      ),
                    ),
                  ],
                ],
              ),
            ),

            // Row 2: Separate full-width 5-language pill strip
            Container(
              width: double.infinity,
              decoration: const BoxDecoration(
                color: PranaCareTheme.canvas,
                border: Border(top: BorderSide(color: PranaCareTheme.border)),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    const Icon(
                      Icons.language,
                      size: 16,
                      color: PranaCareTheme.textSecondary,
                    ),
                    const SizedBox(width: 8),
                    for (final code in PranaCareL10n.supportedCodes) ...[
                      _LanguagePill(
                        label: PranaCareL10n.languageLabels[code] ?? code,
                        selected: controller.langCode == code,
                        onTap: () => controller.setLanguage(code),
                      ),
                      const SizedBox(width: 6),
                    ],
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

class _LanguagePill extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _LanguagePill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 36),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: selected
              ? PranaCareTheme.primaryContainer
              : Colors.transparent,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: selected
                ? PranaCareTheme.primary
                : PranaCareTheme.border,
          ),
        ),
        alignment: Alignment.center,
        child: Text(
          label,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: selected
                ? PranaCareTheme.primary
                : PranaCareTheme.textSecondary,
          ),
        ),
      ),
    );
  }
}

/// Clean Settings dialog for switching Offline Mock Demo vs Live Hotspot Server,
/// editing the backend URL, resetting demo data, and viewing DPDP summary.
Future<void> showPranaCareSettingsDialog(
  BuildContext context,
  PranaCareController controller,
) async {
  final urlController = TextEditingController(text: controller.api.baseUrl);
  bool offlineMock = controller.offlineMockMode;

  await showDialog<void>(
    context: context,
    builder: (ctx) {
      return StatefulBuilder(
        builder: (ctx, setLocalState) {
          return AlertDialog(
            title: Text(controller.tr('settings_title')),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(controller.tr('offline_mode_toggle')),
                    value: offlineMock,
                    onChanged: (v) => setLocalState(() => offlineMock = v),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    controller.tr('base_url_label'),
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: urlController,
                    decoration: const InputDecoration(
                      hintText: 'http://192.168.43.100:8000',
                    ),
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: () {
                        controller.resetDemoData();
                        Navigator.of(ctx).pop();
                      },
                      icon: const Icon(Icons.refresh),
                      label: Text(controller.tr('reset_demo_btn')),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: PranaCareTheme.canvas,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: PranaCareTheme.border),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          controller.tr('dpdp_summary_title'),
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          controller.tr('dpdp_summary_body'),
                          style: const TextStyle(
                            fontSize: 12,
                            color: PranaCareTheme.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: Text(controller.tr('close')),
              ),
              ElevatedButton(
                onPressed: () async {
                  await controller.updateSettings(
                    offlineMock: offlineMock,
                    newBaseUrl: urlController.text,
                  );
                  if (ctx.mounted) Navigator.of(ctx).pop();
                },
                child: Text(controller.tr('save')),
              ),
            ],
          );
        },
      );
    },
  );
  urlController.dispose();
}
