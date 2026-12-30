import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../data/settings.dart';

/// Every color of the app except the accent, which the user chooses. A light theme would be a second set of these.
abstract final class AppColors {
  static const background = Color(0xFF0E0F12);
  static const surface = Color(0xFF16181D);
  static const raised = Color(0xFF23262E);
  static const hover = Color(0x14FFFFFF);
  static const selected = Color(0x26FFFFFF);
  static const divider = Color(0x14FFFFFF);

  static const text = Color(0xFFF3F2EF);
  static const textMuted = Color(0xFFA6A8B0);
  static const error = Color(0xFFFFB4A9);
}

/// Ready-made accents. The first one is the default.
const accentPresets = {
  'Coral': Color(Settings.defaultAccent),
  'Green': Color(0xFF1ED760),
  'Amber': Color(0xFFFFC857),
  'Lime': Color(0xFFC9E265),
  'Mint': Color(0xFF7FE0C3),
  'Sky': Color(0xFF7CC4FF),
  'Lavender': Color(0xFFB9A2FF),
  'Pink': Color(0xFFFF8AB5),
  'Sand': Color(0xFFE6DCCB),
};

/// An accent of any [hue], from 0 to 360, light enough to be read on panels.
Color accentOfHue(double hue) {
  var lightness = 0.68;
  while (true) {
    final color = HSLColor.fromAHSL(1, hue % 360, 0.95, lightness).toColor();
    if (contrast(color, AppColors.raised) >= 5) return color;
    lightness += 0.02;
  }
}

/// Black or white, whichever is easier to read on [color].
Color onColor(Color color) {
  const dark = Color(0xFF16110F);
  return contrast(color, dark) >= contrast(color, Colors.white)
      ? dark
      : Colors.white;
}

/// The darker partner of the accent, for the page of liked songs.
Color accentShade(Color accent) {
  final hsl = HSLColor.fromColor(accent);
  return HSLColor.fromAHSL(
    1,
    (hsl.hue - 40) % 360,
    min(hsl.saturation, 0.42),
    0.3,
  ).toColor();
}

/// The WCAG contrast ratio, from 1 to 21.
double contrast(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return (max(x, y) + 0.05) / (min(x, y) + 0.05);
}

extension AccentOf on BuildContext {
  Color get accent => Theme.of(this).colorScheme.primary;
  Color get onAccent => Theme.of(this).colorScheme.onPrimary;
}

ThemeData buildTheme(Color accent) {
  final onAccent = onColor(accent);
  final focusRing = _focusRing(accent);
  final scheme = ColorScheme.dark(
    primary: accent,
    onPrimary: onAccent,
    secondary: accent,
    onSecondary: onAccent,
    surface: AppColors.surface,
    onSurface: AppColors.text,
    onSurfaceVariant: AppColors.textMuted,
    surfaceContainerHighest: AppColors.raised,
    outline: AppColors.textMuted,
    outlineVariant: AppColors.divider,
    error: AppColors.error,
  );
  final base = ThemeData(
    colorScheme: scheme,
    fontFamily: 'Inter',
    scaffoldBackgroundColor: AppColors.background,
    splashFactory: NoSplash.splashFactory,
    visualDensity: VisualDensity.compact,
  );
  RoundedRectangleBorder rounded(double radius) =>
      RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius));
  return base.copyWith(
    textTheme: base.textTheme
        .apply(bodyColor: AppColors.text, displayColor: AppColors.text)
        .copyWith(
          displaySmall: const TextStyle(
            fontFamily: 'Inter',
            fontSize: 44,
            height: 1.1,
            fontWeight: FontWeight.w800,
            letterSpacing: -1.2,
            color: AppColors.text,
          ),
          headlineSmall: const TextStyle(
            fontFamily: 'Inter',
            fontSize: 21,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.4,
            color: AppColors.text,
          ),
          titleSmall: const TextStyle(
            fontFamily: 'Inter',
            fontSize: 14,
            letterSpacing: 0,
            fontWeight: FontWeight.w600,
            color: AppColors.text,
          ),
          bodyMedium: const TextStyle(
            fontFamily: 'Inter',
            fontSize: 14,
            letterSpacing: 0,
            color: AppColors.text,
          ),
          bodySmall: const TextStyle(
            fontFamily: 'Inter',
            fontSize: 12.5,
            letterSpacing: 0,
            color: AppColors.textMuted,
          ),
        ),
    iconTheme: const IconThemeData(color: AppColors.textMuted, size: 20),
    iconButtonTheme: IconButtonThemeData(
      style: ButtonStyle(
        iconSize: const WidgetStatePropertyAll(20),
        foregroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) {
            return AppColors.textMuted.withValues(alpha: 0.35);
          }
          if (states.contains(WidgetState.selected)) return accent;
          return states.contains(WidgetState.hovered)
              ? AppColors.text
              : AppColors.textMuted;
        }),
        overlayColor: const WidgetStatePropertyAll(Colors.transparent),
        side: focusRing,
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: ButtonStyle(
        textStyle: const WidgetStatePropertyAll(
          TextStyle(fontFamily: 'Inter', fontWeight: FontWeight.w700),
        ),
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: 22, vertical: 14),
        ),
        side: focusRing,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: ButtonStyle(
        foregroundColor: const WidgetStatePropertyAll(AppColors.text),
        side: focusRing,
      ),
    ),
    dividerTheme: const DividerThemeData(
      color: AppColors.divider,
      space: 1,
      thickness: 1,
    ),
    inputDecorationTheme: InputDecorationThemeData(
      filled: true,
      fillColor: AppColors.raised,
      hintStyle: const TextStyle(color: AppColors.textMuted),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: BorderSide(color: accent, width: 1.5),
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: AppColors.raised,
      shape: rounded(8),
      elevation: 12,
      menuPadding: const EdgeInsets.symmetric(vertical: 6),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: AppColors.surface,
      shape: rounded(14),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: AppColors.raised,
      contentTextStyle: const TextStyle(
        fontFamily: 'Inter',
        color: AppColors.text,
      ),
      behavior: SnackBarBehavior.floating,
      width: 420,
      shape: rounded(10),
    ),
    tooltipTheme: TooltipThemeData(
      waitDuration: const Duration(milliseconds: 500),
      decoration: BoxDecoration(
        color: AppColors.raised,
        borderRadius: BorderRadius.circular(6),
      ),
      textStyle: const TextStyle(
        fontFamily: 'Inter',
        fontSize: 12,
        color: AppColors.text,
      ),
    ),
    sliderTheme: SliderThemeData(
      trackHeight: 4,
      activeTrackColor: AppColors.text,
      inactiveTrackColor: const Color(0x33FFFFFF),
      thumbColor: AppColors.text,
      overlayColor: AppColors.hover,
      overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
      thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
      trackShape: const RoundedRectSliderTrackShape(),
    ),
    scrollbarTheme: ScrollbarThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.hovered)
            ? const Color(0x66FFFFFF)
            : const Color(0x33FFFFFF),
      ),
      thickness: const WidgetStatePropertyAll(8),
      radius: const Radius.circular(4),
    ),
  );
}

/// A visible focus for those who use the keyboard.
WidgetStateProperty<BorderSide?> _focusRing(Color accent) =>
    WidgetStateProperty.resolveWith(
      (states) => states.contains(WidgetState.focused)
          ? BorderSide(color: accent, width: 2)
          : null,
    );
