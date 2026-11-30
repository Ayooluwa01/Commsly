import 'package:material_ui/material_ui.dart';

/// Colors that change between light and dark mode. Brand colors that look
/// right on both (primary blue, gradients, error, warning) stay in
/// [AppColors].
///
/// Read them with `context.colors`, e.g. `context.colors.surface`.
@immutable
class AppPalette extends ThemeExtension<AppPalette> {
  /// Screen background.
  final Color background;

  /// Cards, sheets, the bottom nav.
  final Color surface;

  /// Tinted fills: icon circles, chips, input fields.
  final Color softBlue;

  final Color textPrimary;
  final Color textSecondary;

  /// Card outlines and dividers.
  final Color border;

  /// Base color for drop shadows (used with low alpha).
  final Color shadow;

  const AppPalette({
    required this.background,
    required this.surface,
    required this.softBlue,
    required this.textPrimary,
    required this.textSecondary,
    required this.border,
    required this.shadow,
  });

  static const light = AppPalette(
    background: Color(0xFFF7FAFF),
    surface: Color(0xFFFFFFFF),
    softBlue: Color(0xFFE8F2FF),
    textPrimary: Color(0xFF071C3D),
    textSecondary: Color(0xFF6C7D99),
    border: Color(0xFFE8F2FF),
    shadow: Color(0xFF071C3D),
  );

  static const dark = AppPalette(
    background: Color(0xFF0A1324),
    surface: Color(0xFF111D33),
    softBlue: Color(0xFF172A4C),
    textPrimary: Color(0xFFEAF1FF),
    textSecondary: Color(0xFF93A3BF),
    border: Color(0xFF1D3157),
    shadow: Color(0xFF000000),
  );

  @override
  AppPalette copyWith({
    Color? background,
    Color? surface,
    Color? softBlue,
    Color? textPrimary,
    Color? textSecondary,
    Color? border,
    Color? shadow,
  }) {
    return AppPalette(
      background: background ?? this.background,
      surface: surface ?? this.surface,
      softBlue: softBlue ?? this.softBlue,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      border: border ?? this.border,
      shadow: shadow ?? this.shadow,
    );
  }

  @override
  AppPalette lerp(ThemeExtension<AppPalette>? other, double t) {
    if (other is! AppPalette) return this;
    return AppPalette(
      background: Color.lerp(background, other.background, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      softBlue: Color.lerp(softBlue, other.softBlue, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      border: Color.lerp(border, other.border, t)!,
      shadow: Color.lerp(shadow, other.shadow, t)!,
    );
  }
}

extension AppPaletteContext on BuildContext {
  /// The light or dark palette for the current theme.
  AppPalette get colors =>
      Theme.of(this).extension<AppPalette>() ?? AppPalette.light;

  bool get isDark => Theme.of(this).brightness == Brightness.dark;
}
