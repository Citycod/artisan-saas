import 'package:material_ui/material_ui.dart';

import '../theme/app_colors.dart';
import '../theme/app_theme.dart';

enum AppButtonStyle { bright, paper, outline, outlineLight, primary }

class AppButton extends StatelessWidget {
  const AppButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.style = AppButtonStyle.bright,
    this.height = 60,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final AppButtonStyle style;
  final double height;

  @override
  Widget build(BuildContext context) {
    final background = switch (style) {
      AppButtonStyle.bright => AppColors.primary,
      AppButtonStyle.paper => AppColors.paper,
      AppButtonStyle.outline => Colors.transparent,
      AppButtonStyle.outlineLight => Colors.transparent,
      AppButtonStyle.primary => AppColors.primary,
    };
    final foreground = style == AppButtonStyle.paper ||
            style == AppButtonStyle.outlineLight
        ? AppColors.deep
        : AppColors.paper;
    final textColor = style == AppButtonStyle.outlineLight
        ? AppColors.deep
        : foreground;
    return Semantics(
      button: true,
      enabled: onPressed != null,
      child: SizedBox(
        width: double.infinity,
        height: height < 48 ? 48 : height,
        child: Material(
          color: background,
          shape: StadiumBorder(
            side: switch (style) {
              AppButtonStyle.outline => const BorderSide(
                color: AppColors.outlineOnDeep,
                width: 1.4,
              ),
              AppButtonStyle.outlineLight => const BorderSide(
                color: AppColors.primary,
                width: 1.4,
              ),
              _ => BorderSide.none,
            },
          ),
          child: InkWell(
            customBorder: const StadiumBorder(),
            onTap: onPressed,
            child: Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (icon != null) ...[
                        Icon(icon, size: 24, color: textColor),
                        const SizedBox(width: 6),
                      ],
                      Text(
                        label,
                        textAlign: TextAlign.center,
                        style: AppTheme.text(
                          18,
                          weight: FontWeight.w800,
                          color: textColor,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
