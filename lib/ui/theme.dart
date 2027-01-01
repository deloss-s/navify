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

  /// Whether the app is used with fingers.
  bool get isTouch => Theme.of(this).extension<_Device>()?.touch ?? false;

  /// Whether the app is used with a remote control.
  bool get isTv => Theme.of(this).extension<_Device>()?.tv ?? false;

  /// Whether there is room for one page only, as on the outer screen of a
  /// foldable phone or in a split screen.
  bool get isCompact {
    final size = MediaQuery.sizeOf(this);
    return size.width < 600 || size.height < 480;
  }

  /// The space at the sides of a page.
  double get gutter => isTv
      ? 36
      : isCompact
      ? 16
      : 24;

  /// What to call the thing the app runs on.
  String get device => isTv
      ? 'TV'
      : isTouch
      ? 'phone'
      : 'computer';
}

class _Device extends ThemeExtension<_Device> {
  const _Device({required this.touch, required this.tv});

  final bool touch;
  final bool tv;

  @override
  _Device copyWith() => this;

  @override
  _Device lerp(_Device? other, double t) => this;
}

ThemeData buildTheme(Color accent, {bool touch = false, bool tv = false}) {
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
    visualDensity: touch ? VisualDensity.standard : VisualDensity.compact,
    materialTapTargetSize: touch ? MaterialTapTargetSize.padded : null,
    extensions: [_Device(touch: touch, tv: tv)],
    focusColor: tv ? const Color(0x33FFFFFF) : null,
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
        iconSize: WidgetStatePropertyAll(
          tv
              ? 26
              : touch
              ? 24
              : 20,
        ),
        foregroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) {
            return AppColors.textMuted.withValues(alpha: 0.35);
          }
          if (states.contains(WidgetState.selected)) return accent;
          return states.contains(WidgetState.hovered)
              ? AppColors.text
              : AppColors.textMuted;
        }),
        backgroundColor: tv
            ? WidgetStateProperty.resolveWith(
                (states) => states.contains(WidgetState.focused)
                    ? AppColors.selected
                    : null,
              )
            : null,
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
        // The accent would not be seen on itself.
        side: _focusRing(AppColors.text),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: ButtonStyle(
        side: WidgetStateProperty.resolveWith(
          (states) =>
              focusRing.resolve(states) ??
              const BorderSide(color: AppColors.textMuted),
        ),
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
      // Fits any phone too.
      width: touch ? 340 : 420,
      shape: rounded(10),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: AppColors.surface,
      surfaceTintColor: Colors.transparent,
      dragHandleColor: AppColors.textMuted.withValues(alpha: 0.5),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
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
      overlayColor: tv ? accent.withValues(alpha: 0.5) : AppColors.hover,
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
