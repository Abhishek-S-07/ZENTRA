import 'package:material_ui/material_ui.dart';
import '../pranacare_theme.dart';
import '../state/pranacare_controller.dart';

/// Modal bottom sheet to edit baseline patient health details.
Future<void> showHealthFormSheet(
  BuildContext context,
  PranaCareController controller,
) async {
  final p = controller.profile;
  final nameCtrl = TextEditingController(text: p.fullName);
  final ageCtrl = TextEditingController(text: p.age.toString());
  final iceNameCtrl = TextEditingController(text: p.emergencyContactName);
  final icePhoneCtrl = TextEditingController(text: p.emergencyPhone);
  final medsCtrl = TextEditingController(text: p.medications.join(', '));

  String selectedSex = p.sex;
  String selectedBlood = p.bloodGroup;
  final selectedAllergies = Set<String>.from(p.allergies);
  final selectedConditions = Set<String>.from(p.chronicConditions);

  const bloodGroups = ['O+', 'O-', 'A+', 'A-', 'B+', 'B-', 'AB+', 'AB-', 'UNKNOWN'];
  const allergyOptions = ['Penicillin', 'Sulfa', 'Latex', 'Peanuts'];
  const conditionOptions = ['Asthma', 'Diabetes', 'Hypertension', 'Cardiac', 'Epilepsy'];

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
                    controller.tr('edit_health_details'),
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: PranaCareTheme.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: nameCtrl,
                    decoration: InputDecoration(labelText: controller.tr('full_name')),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: ageCtrl,
                          keyboardType: TextInputType.number,
                          decoration: InputDecoration(labelText: controller.tr('age')),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: selectedSex,
                          decoration: InputDecoration(labelText: controller.tr('sex')),
                          items: [
                            DropdownMenuItem(value: 'MALE', child: Text(controller.tr('male'))),
                            DropdownMenuItem(value: 'FEMALE', child: Text(controller.tr('female'))),
                            DropdownMenuItem(value: 'OTHER', child: Text(controller.tr('other'))),
                          ],
                          onChanged: (v) {
                            if (v != null) setModalState(() => selectedSex = v);
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Text(
                    controller.tr('blood_group'),
                    style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: bloodGroups.map((bg) {
                      final active = selectedBlood == bg;
                      return ChoiceChip(
                        label: Text(bg),
                        selected: active,
                        selectedColor: PranaCareTheme.primaryContainer,
                        onSelected: (_) => setModalState(() => selectedBlood = bg),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    controller.tr('allergies'),
                    style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: allergyOptions.map((item) {
                      final active = selectedAllergies.contains(item);
                      return FilterChip(
                        label: Text(item),
                        selected: active,
                        selectedColor: PranaCareTheme.alertAmberBg,
                        onSelected: (val) => setModalState(() {
                          if (val) {
                            selectedAllergies.add(item);
                          } else {
                            selectedAllergies.remove(item);
                          }
                        }),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    controller.tr('chronic_conditions'),
                    style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: conditionOptions.map((item) {
                      final active = selectedConditions.contains(item);
                      return FilterChip(
                        label: Text(item),
                        selected: active,
                        selectedColor: PranaCareTheme.criticalRedBg,
                        onSelected: (val) => setModalState(() {
                          if (val) {
                            selectedConditions.add(item);
                          } else {
                            selectedConditions.remove(item);
                          }
                        }),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: medsCtrl,
                    decoration: InputDecoration(labelText: controller.tr('current_meds')),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: iceNameCtrl,
                    decoration: InputDecoration(labelText: controller.tr('ice_name')),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: icePhoneCtrl,
                    keyboardType: TextInputType.phone,
                    decoration: InputDecoration(labelText: controller.tr('ice_phone')),
                  ),
                  const SizedBox(height: 18),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed: () async {
                        final parsedAge = int.tryParse(ageCtrl.text.trim()) ?? p.age;
                        final meds = medsCtrl.text
                            .split(',')
                            .map((e) => e.trim())
                            .where((e) => e.isNotEmpty)
                            .toList();
                        await controller.updateHealthProfile(
                          p.copyWith(
                            fullName: nameCtrl.text.trim().isEmpty
                                ? p.fullName
                                : nameCtrl.text.trim(),
                            age: parsedAge.clamp(0, 120),
                            sex: selectedSex,
                            bloodGroup: selectedBlood,
                            allergies: selectedAllergies.toList(),
                            chronicConditions: selectedConditions.toList(),
                            medications: meds,
                            emergencyContactName: iceNameCtrl.text.trim(),
                            emergencyPhone: icePhoneCtrl.text.trim(),
                          ),
                        );
                        if (ctx.mounted) Navigator.of(ctx).pop();
                      },
                      child: Text(controller.tr('save_health_profile')),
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

  nameCtrl.dispose();
  ageCtrl.dispose();
  iceNameCtrl.dispose();
  icePhoneCtrl.dispose();
  medsCtrl.dispose();
}
