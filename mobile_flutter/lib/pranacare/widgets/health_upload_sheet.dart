import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:image_picker/image_picker.dart';
import '../pranacare_config.dart';
import '../pranacare_theme.dart';
import '../state/pranacare_controller.dart';

/// Modal bottom sheet for attaching medical documents (Prescription, Insurance Card, etc.).
///
/// Uses `image_picker` with `XFile.readAsBytes()` so it works safely on both
/// Android and Chrome Web without `dart:io` File crashes, and includes a
/// `"Use Demo Sample File (Offline Backup)"` button for stage reliability.
Future<void> showHealthUploadSheet(
  BuildContext context,
  PranaCareController controller, {
  String initialDocType = 'PRESCRIPTION',
}) async {
  final noteCtrl = TextEditingController();
  final picker = ImagePicker();

  String selectedType = initialDocType;
  String? pickedName;
  String pickedMime = 'image/jpeg';
  Uint8List? pickedBytes;
  String? errorMsg;
  bool uploading = false;

  final docTypes = <Map<String, String>>[
    {'code': 'PRESCRIPTION', 'key': 'doc_prescription'},
    {'code': 'INSURANCE_CARD', 'key': 'doc_insurance'},
    {'code': 'LAB_REPORT', 'key': 'doc_lab'},
    {'code': 'DISCHARGE_SUMMARY', 'key': 'doc_discharge'},
    {'code': 'ALLERGY_CARD', 'key': 'doc_allergy'},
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
          Future<void> pickImage(ImageSource source) async {
            try {
              final XFile? file = await picker.pickImage(
                source: source,
                maxWidth: 1280,
                imageQuality: 75,
              );
              if (file == null) return;
              final bytes = await file.readAsBytes();
              if (bytes.length > PranaCareConfig.maxUploadBytes) {
                setModalState(() => errorMsg = controller.tr('file_too_large'));
                return;
              }
              setModalState(() {
                pickedBytes = bytes;
                pickedName = file.name;
                pickedMime = file.name.toLowerCase().endsWith('.png')
                    ? 'image/png'
                    : 'image/jpeg';
                errorMsg = null;
              });
            } catch (_) {
              setModalState(() {
                errorMsg = 'Camera/gallery unavailable here — use Demo Sample below.';
              });
            }
          }

          void useDemoSample({bool asPdf = false}) {
            final sampleName = asPdf || selectedType == 'INSURANCE_CARD'
                ? 'demo_health_record.pdf'
                : 'demo_rx_sample.jpg';
            final sampleBytes = Uint8List.fromList(
              utf8.encode('PranaCare Demo Sample ($selectedType) - ${DateTime.now()}'),
            );
            setModalState(() {
              pickedBytes = sampleBytes;
              pickedName = sampleName;
              pickedMime = asPdf || sampleName.endsWith('.pdf')
                  ? 'application/pdf'
                  : 'image/jpeg';
              errorMsg = null;
            });
          }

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
                    controller.tr('upload_doc_title'),
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: PranaCareTheme.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    controller.tr('doc_type'),
                    style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: docTypes.map((dt) {
                      final active = selectedType == dt['code'];
                      return ChoiceChip(
                        label: Text(controller.tr(dt['key']!)),
                        selected: active,
                        selectedColor: PranaCareTheme.primaryContainer,
                        onSelected: (_) => setModalState(() => selectedType = dt['code']!),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: _SourceTile(
                          icon: Icons.camera_alt_outlined,
                          label: controller.tr('source_camera'),
                          onTap: () => pickImage(
                            kIsWeb ? ImageSource.gallery : ImageSource.camera,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _SourceTile(
                          icon: Icons.photo_library_outlined,
                          label: controller.tr('source_gallery'),
                          onTap: () => pickImage(ImageSource.gallery),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _SourceTile(
                          icon: Icons.picture_as_pdf_outlined,
                          label: controller.tr('source_pdf'),
                          onTap: () => useDemoSample(asPdf: true),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: () => useDemoSample(),
                      icon: const Icon(Icons.offline_pin_outlined),
                      label: Text(
                        controller.tr('use_demo_sample'),
                        softWrap: true,
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (pickedName != null) ...[
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: PranaCareTheme.verifiedGreenBg,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: PranaCareTheme.verifiedGreen),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.check_circle,
                            color: PranaCareTheme.verifiedGreenText,
                            size: 18,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '$pickedName (${((pickedBytes?.length ?? 0) / 1024).ceil()} KB)',
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                                color: PranaCareTheme.verifiedGreenText,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],
                  if (errorMsg != null) ...[
                    Text(
                      errorMsg!,
                      style: const TextStyle(
                        color: PranaCareTheme.criticalRed,
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                  TextField(
                    controller: noteCtrl,
                    decoration: InputDecoration(
                      labelText: controller.tr('optional_note'),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    controller.tr('file_hint'),
                    style: const TextStyle(
                      fontSize: 12,
                      color: PranaCareTheme.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed: uploading
                          ? null
                          : () async {
                              if (pickedBytes == null || pickedName == null) {
                                setModalState(
                                  () => errorMsg = controller.tr('select_file_first'),
                                );
                                return;
                              }
                              setModalState(() => uploading = true);
                              await controller.attachDocument(
                                docType: selectedType,
                                filename: pickedName!,
                                mimeType: pickedMime,
                                bytes: pickedBytes!,
                                note: noteCtrl.text.trim(),
                              );
                              if (ctx.mounted) Navigator.of(ctx).pop();
                            },
                      child: uploading
                          ? const SizedBox(
                              height: 20,
                              width: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : Text(controller.tr('upload_attach_btn')),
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
  noteCtrl.dispose();
}

class _SourceTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _SourceTile({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        constraints: const BoxConstraints(minHeight: 68),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
        decoration: BoxDecoration(
          color: PranaCareTheme.canvas,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: PranaCareTheme.border),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: PranaCareTheme.primary, size: 22),
            const SizedBox(height: 6),
            Text(
              label,
              textAlign: TextAlign.center,
              softWrap: true,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: PranaCareTheme.textPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
