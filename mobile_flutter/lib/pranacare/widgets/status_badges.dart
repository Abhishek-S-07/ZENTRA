import 'package:material_ui/material_ui.dart';
import '../pranacare_theme.dart';

/// Accessible pill badge pairing color, icon, and text label.
/// Never relies on color alone to convey status.
class StatusPill extends StatelessWidget {
  final String label;
  final IconData icon;
  final Color backgroundColor;
  final Color textColor;
  final Color? borderColor;

  const StatusPill({
    super.key,
    required this.label,
    required this.icon,
    required this.backgroundColor,
    required this.textColor,
    this.borderColor,
  });

  factory StatusPill.verified(String label, {IconData icon = Icons.check_circle}) {
    return StatusPill(
      label: label,
      icon: icon,
      backgroundColor: PranaCareTheme.verifiedGreenBg,
      textColor: PranaCareTheme.verifiedGreenText,
    );
  }

  factory StatusPill.warning(String label, {IconData icon = Icons.warning_amber_rounded}) {
    return StatusPill(
      label: label,
      icon: icon,
      backgroundColor: PranaCareTheme.alertAmberBg,
      textColor: PranaCareTheme.alertAmberText,
    );
  }

  factory StatusPill.critical(String label, {IconData icon = Icons.error_outline}) {
    return StatusPill(
      label: label,
      icon: icon,
      backgroundColor: PranaCareTheme.criticalRedBg,
      textColor: PranaCareTheme.criticalRedText,
    );
  }

  factory StatusPill.info(String label, {IconData icon = Icons.info_outline}) {
    return StatusPill(
      label: label,
      icon: icon,
      backgroundColor: PranaCareTheme.primaryContainer,
      textColor: PranaCareTheme.onPrimaryContainer,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(999),
        border: borderColor != null ? Border.all(color: borderColor!) : null,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: textColor),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              label,
              softWrap: true,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: textColor,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// High-contrast gradient CTA button with minimum 52dp tap height
/// so primary actions stand out clearly for all literacy levels.
class GradientActionButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final Gradient gradient;
  final bool loading;

  const GradientActionButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.gradient = PranaCareTheme.primaryGradient,
    this.loading = false,
  });

  @override
  Widget build(BuildContext context) {
    final disabled = onPressed == null || loading;
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(PranaCareTheme.radius),
      child: InkWell(
        onTap: disabled ? null : onPressed,
        borderRadius: BorderRadius.circular(PranaCareTheme.radius),
        child: Ink(
          decoration: BoxDecoration(
            gradient: disabled ? null : gradient,
            color: disabled ? PranaCareTheme.borderStrong : null,
            borderRadius: BorderRadius.circular(PranaCareTheme.radius),
            boxShadow: disabled
                ? null
                : const [
                    BoxShadow(
                      color: Color(0x1F0F4C5C),
                      blurRadius: 8,
                      offset: Offset(0, 3),
                    ),
                  ],
          ),
          child: Container(
            constraints: const BoxConstraints(minHeight: 52),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            alignment: Alignment.center,
            child: loading
                ? const SizedBox(
                    height: 20,
                    width: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (icon != null) ...[
                        Icon(icon, color: Colors.white, size: 20),
                        const SizedBox(width: 8),
                      ],
                      Flexible(
                        child: Text(
                          label,
                          textAlign: TextAlign.center,
                          softWrap: true,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}
