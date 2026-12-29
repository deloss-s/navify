import 'package:material_ui/material_ui.dart';

/// Every color of the app. A light theme would be a second set of these.
abstract final class AppColors {
  /// Coral. The other candidate was sky blue, 0xFF7CC4FF.
  static const accent = Color(0xFFFF8F6B);
  static const onAccent = Color(0xFF1C0F0A);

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

ThemeData buildTheme() {
  const scheme = ColorScheme.dark(
    primary: AppColors.accent,
    onPrimary: AppColors.onAccent,
    secondary: AppColors.accent,
    onSecondary: AppColors.onAccent,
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
          if (states.contains(WidgetState.selected)) return AppColors.accent;
          return states.contains(WidgetState.hovered)
              ? AppColors.text
              : AppColors.textMuted;
        }),
        overlayColor: const WidgetStatePropertyAll(Colors.transparent),
        side: _focusRing,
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
        side: _focusRing,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: ButtonStyle(
        foregroundColor: const WidgetStatePropertyAll(AppColors.text),
        side: _focusRing,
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
        borderSide: const BorderSide(color: AppColors.accent, width: 1.5),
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
final _focusRing = WidgetStateProperty.resolveWith<BorderSide?>(
  (states) => states.contains(WidgetState.focused)
      ? const BorderSide(color: AppColors.accent, width: 2)
      : null,
);
