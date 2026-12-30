import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:navify/ui/pages/collection_pages.dart';
import 'package:navify/ui/theme.dart';
import 'package:navify/ui/widgets/cover.dart';

void main() {
  test('text is readable on headers made from any cover', () {
    final random = Random(1);
    for (var i = 0; i < 500; i++) {
      final main = [for (var c = 0; c < 3; c++) random.nextInt(256)];
      final pixels = Uint8List.fromList([
        for (var p = 0; p < 64; p++) ...[
          for (final part in main)
            (part + random.nextInt(60) - 30).clamp(0, 255),
          255,
        ],
      ]);
      expect(contrast(headerColor(pixels), AppColors.text), greaterThan(4.5));
    }
  });

  test('text is readable on genres and panels', () {
    for (final name in ['Rock', 'Jazz', 'Электроника', 'Pop', '', 'K']) {
      expect(contrast(genreColor(name), AppColors.text), greaterThan(4.5));
    }
    for (final back in [
      AppColors.background,
      AppColors.surface,
      AppColors.raised,
    ]) {
      for (final front in [
        AppColors.text,
        AppColors.textMuted,
        AppColors.error,
      ]) {
        expect(contrast(back, front), greaterThan(4.5));
      }
    }
  });

  test('any accent can be read, and read on', () {
    for (final accent in [
      ...accentPresets.values,
      for (var hue = 0; hue < 360; hue += 3) accentOfHue(hue.toDouble()),
    ]) {
      for (final back in [
        AppColors.background,
        AppColors.surface,
        AppColors.raised,
      ]) {
        expect(contrast(accent, back), greaterThan(4.5));
      }
      expect(contrast(accent, onColor(accent)), greaterThan(4.5));
      expect(contrast(accentShade(accent), AppColors.text), greaterThan(4.5));
    }
  });
}
