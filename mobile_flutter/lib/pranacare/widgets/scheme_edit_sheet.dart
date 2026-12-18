import 'package:material_ui/material_ui.dart';
import '../pranacare_theme.dart';
import '../state/pranacare_controller.dart';

/// Modal bottom sheet to switch or edit the patient's active health insurance scheme.
Future<void> showSchemeEditSheet(
  BuildContext context,
  PranaCareController controller,
) async {
  String selectedCode = controller.primaryScheme.code;
  final policyCtrl = TextEditingController(text: controller.primaryScheme.policySubtitle);

  const schemes = <Map<String, String>>[
    {'code': 'CMCHIS', 'title': 'CMCHIS — Tamil Nadu Health Insurance'},
    {'code': 'PM_JAY', 'title': 'PM-JAY — Ayushman Bharat'},
    {'code': 'PRIVATE_CASHLESS', 'title': 'Private Cashless TPA'},
    {'code': 'SELF_PAY', 'title': 'Self-Pay (No Insurance)'},
  ];

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: PranaCareTheme.card,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
    ),
    builder: (ctx) {
      return StatefulBuilder(
        builder: (ctx, setModalState) {
          return Padding(
            padding: EdgeInsets.only(
              left: 16,
              right: 16,
              top: 12,
              bottom: MediaQuery.of(ctx).viewInsets.bottom + 20,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: PranaCareTheme.borderStrong,
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    controller.tr('switch_edit_scheme'),
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 12),
                  RadioGroup<String>(
                    groupValue: selectedCode,
                    onChanged: (v) {
                      if (v != null) setModalState(() => selectedCode = v);
                    },
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final s in schemes)
                          RadioListTile<String>(
                            contentPadding: EdgeInsets.zero,
                            title: Text(s['title']!),
                            value: s['code']!,
                            activeColor: PranaCareTheme.primary,
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: policyCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Policy / Card Number',
                    ),
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed: () async {
                        final match = schemes.firstWhere(
                          (s) => s['code'] == selectedCode,
                          orElse: () => schemes.first,
                        );
                        await controller.updatePrimaryScheme(
                          code: selectedCode,
                          title: match['title']!,
                          policySubtitle: policyCtrl.text.trim().isEmpty
                              ? 'Policy #TN-88412 • Valid till 2027'
                              : policyCtrl.text.trim(),
                        );
                        if (ctx.mounted) Navigator.of(ctx).pop();
                      },
                      child: Text(controller.tr('save')),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      );
    },
  );

  policyCtrl.dispose();
}
