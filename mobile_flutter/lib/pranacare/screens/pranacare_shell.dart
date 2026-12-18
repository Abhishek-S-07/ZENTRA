import 'package:material_ui/material_ui.dart';
import '../pranacare_theme.dart';
import '../state/pranacare_controller.dart';
import '../widgets/pranacare_header.dart';
import 'donor_optin.dart';
import 'profile_screen.dart';
import 'scheme_wallet.dart';

/// Main 3-tab shell hosting the persistent 2-row header and 3-tab bottom bar.
class PranaCareShell extends StatelessWidget {
  final PranaCareController controller;

  const PranaCareShell({super.key, required this.controller});

  void _speakCurrentTab(BuildContext context) {
    String text;
    if (controller.currentTabIndex == 0) {
      text = controller.buildProfileSpeechSummary();
    } else if (controller.currentTabIndex == 1) {
      text = '${controller.primaryScheme.title}. ${controller.primaryScheme.policySubtitle}. '
          '${controller.tr('scheme_routing_note')}';
    } else {
      text = '${controller.tr('urgent_request_title')}. ${controller.tr('urgent_request_sub')}';
    }
    controller.speakText(
      text,
      onUnavailable: () {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(controller.tr('tts_unavailable'))),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final screens = [
      ProfileScreen(controller: controller),
      SchemeWalletScreen(controller: controller),
      DonorOptInScreen(controller: controller),
    ];

    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(gradient: PranaCareTheme.canvasGradient),
        child: Column(
          children: [
            PranaCareHeader(
              controller: controller,
              onReadAloud: () => _speakCurrentTab(context),
            ),
            Expanded(
              child: IndexedStack(
                index: controller.currentTabIndex,
                children: screens,
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(
          color: PranaCareTheme.card,
          border: Border(top: BorderSide(color: PranaCareTheme.border)),
        ),
        child: SafeArea(
          top: false,
          child: Row(
            children: [
              _NavTabItem(
                icon: Icons.medical_information_outlined,
                activeIcon: Icons.medical_information,
                label: controller.tr('tab_emergency_id'),
                selected: controller.currentTabIndex == 0,
                onTap: () => controller.setTab(0),
              ),
              _NavTabItem(
                icon: Icons.account_balance_wallet_outlined,
                activeIcon: Icons.account_balance_wallet,
                label: controller.tr('tab_schemes'),
                selected: controller.currentTabIndex == 1,
                onTap: () => controller.setTab(1),
              ),
              _NavTabItem(
                icon: Icons.bloodtype_outlined,
                activeIcon: Icons.bloodtype,
                label: controller.tr('tab_blood_donor'),
                selected: controller.currentTabIndex == 2,
                onTap: () => controller.setTab(2),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NavTabItem extends StatelessWidget {
  final IconData icon;
  final IconData activeIcon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _NavTabItem({
    required this.icon,
    required this.activeIcon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 62),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
          decoration: BoxDecoration(
            border: Border(
              top: BorderSide(
                color: selected ? PranaCareTheme.primary : Colors.transparent,
                width: 2.5,
              ),
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                selected ? activeIcon : icon,
                size: 22,
                color: selected
                    ? PranaCareTheme.primary
                    : PranaCareTheme.textSecondary,
              ),
              const SizedBox(height: 4),
              Text(
                label,
                textAlign: TextAlign.center,
                softWrap: true,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected
                      ? PranaCareTheme.primary
                      : PranaCareTheme.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
