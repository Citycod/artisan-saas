import 'package:material_ui/material_ui.dart';

import 'app_colors.dart';

abstract final class AppTheme {
  static const _fallback = ['NotoSans'];

  static TextStyle text(
    double size, {
    FontWeight weight = FontWeight.w500,
    Color color = AppColors.paper,
    double? height,
  }) => TextStyle(
    fontFamily: 'Manrope',
    fontFamilyFallback: _fallback,
    fontSize: size,
    fontWeight: weight,
    color: color,
    height: height,
  );

  static ThemeData get light {
    final scheme = ColorScheme.fromSeed(
      seedColor: AppColors.bright,
      brightness: Brightness.light,
      primary: AppColors.primary,
      surface: AppColors.paper,
    );
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      colorScheme: scheme,
      scaffoldBackgroundColor: AppColors.deep,
      fontFamily: 'Manrope',
      textTheme: TextTheme(
        headlineLarge: text(30, weight: FontWeight.w800),
        headlineMedium: text(28, weight: FontWeight.w800),
        titleLarge: text(18, weight: FontWeight.w800),
        bodyLarge: text(16),
        bodyMedium: text(15),
        bodySmall: text(13),
      ),
      splashColor: AppColors.highlight.withValues(alpha: 0.15),
      focusColor: AppColors.focus,
      visualDensity: VisualDensity.standard,
    );
  }
}
