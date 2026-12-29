import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../state/app_services.dart';
import '../../state/session.dart';
import '../theme.dart';

/// A cover from the disk cache or the server.
@immutable
class CoverImage extends ImageProvider<CoverImage> {
  const CoverImage(this.library, this.id, this.size);

  final ServerLibrary library;
  final String id;

  /// One of the sizes of [ServerLibrary].
  final int size;

  @override
  Future<CoverImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(CoverImage key, ImageDecoderCallback decode) =>
      OneFrameImageStreamCompleter(_load(decode));

  Future<ImageInfo> _load(ImageDecoderCallback decode) async {
    try {
      final file = await library.cover(id, size);
      final buffer = await ui.ImmutableBuffer.fromFilePath(file.path);
      final codec = await decode(buffer);
      final frame = await codec.getNextFrame();
      codec.dispose();
      return ImageInfo(image: frame.image);
    } on Object {
      // Not remembered, so that it is tried again when shown next time.
      scheduleMicrotask(() => PaintingBinding.instance.imageCache.evict(this));
      rethrow;
    }
  }

  @override
  bool operator ==(Object other) =>
      other is CoverImage && other.id == id && other.size == size;

  @override
  int get hashCode => Object.hash(id, size);
}

/// A square cover, or an icon while it loads and when there is none.
class Cover extends ConsumerWidget {
  const Cover(
    this.id, {
    super.key,
    this.size,
    this.radius = 4,
    this.icon = Icons.album_rounded,
    this.round = false,
  });

  final String? id;

  /// Null fills the space there is.
  final double? size;
  final double radius;
  final IconData icon;

  /// Artists are round.
  final bool round;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = this.id;
    final size = this.size;
    final placeholder = ColoredBox(
      color: AppColors.raised,
      child: Center(
        child: FractionallySizedBox(
          widthFactor: 0.42,
          heightFactor: 0.42,
          child: FittedBox(
            child: Icon(icon, color: AppColors.textMuted.withValues(alpha: .6)),
          ),
        ),
      ),
    );
    final image = id == null
        ? placeholder
        : Image(
            image: CoverImage(
              ref.watch(servicesProvider).library,
              id,
              size == null
                  ? ServerLibrary.mediumCover
                  : size <= 60
                  ? ServerLibrary.smallCover
                  : size <= 200
                  ? ServerLibrary.mediumCover
                  : ServerLibrary.largeCover,
            ),
            fit: BoxFit.cover,
            gaplessPlayback: true,
            excludeFromSemantics: true,
            frameBuilder: (context, child, frame, synchronous) =>
                frame == null ? placeholder : child,
            errorBuilder: (_, _, _) => placeholder,
          );
    return SizedBox(
      width: size,
      height: size,
      child: AspectRatio(
        aspectRatio: 1,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(round ? 9999 : radius),
          child: image,
        ),
      ),
    );
  }
}

/// The background for a page header, taken from a cover.
final coverColorProvider = FutureProvider.autoDispose.family<Color?, String>((
  ref,
  id,
) async {
  final link = ref.keepAlive();
  try {
    final file = await ref
        .read(servicesProvider)
        .library
        .cover(id, ServerLibrary.smallCover);
    final buffer = await ui.ImmutableBuffer.fromFilePath(file.path);
    final codec = await ui.instantiateImageCodecFromBuffer(
      buffer,
      targetWidth: 32,
      targetHeight: 32,
    );
    final frame = await codec.getNextFrame();
    final pixels = await frame.image.toByteData();
    frame.image.dispose();
    codec.dispose();
    return pixels == null ? null : headerColor(pixels.buffer.asUint8List());
  } on Object {
    link.close();
    return null;
  }
});

/// Finds the main hue among RGBA [pixels], and makes it dark enough for white
/// text on top.
Color headerColor(Uint8List pixels) {
  const buckets = 24;
  final weights = List.filled(buckets, 0.0);
  final colors = List.generate(buckets, (_) => [0.0, 0.0, 0.0]);
  for (var i = 0; i + 3 < pixels.length; i += 4) {
    final color = Color.fromARGB(255, pixels[i], pixels[i + 1], pixels[i + 2]);
    final hsl = HSLColor.fromColor(color);
    // Grey, black and white say little about a cover.
    final weight = 0.02 + hsl.saturation * (1 - (hsl.lightness * 2 - 1).abs());
    final bucket = (hsl.hue / 360 * buckets).floor() % buckets;
    weights[bucket] += weight;
    colors[bucket][0] += color.r * weight;
    colors[bucket][1] += color.g * weight;
    colors[bucket][2] += color.b * weight;
  }
  final best = weights.indexOf(weights.reduce(max));
  final weight = weights[best];
  if (weight == 0) return AppColors.raised;
  final mean = HSLColor.fromColor(
    Color.from(
      alpha: 1,
      red: colors[best][0] / weight,
      green: colors[best][1] / weight,
      blue: colors[best][2] / weight,
    ),
  );
  var color = mean
      .withSaturation(min(mean.saturation, 0.6))
      .withLightness(mean.lightness.clamp(0.2, 0.36))
      .toColor();
  // Muted text has the lowest contrast of what stands on a header.
  while (contrast(color, AppColors.text) < 7) {
    final hsl = HSLColor.fromColor(color);
    color = hsl.withLightness(hsl.lightness * 0.92).toColor();
  }
  return color;
}

/// The WCAG contrast ratio, from 1 to 21.
double contrast(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return (max(x, y) + 0.05) / (min(x, y) + 0.05);
}
