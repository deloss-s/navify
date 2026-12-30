import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

enum CoverStyle {
  circles('Circles'),
  waves('Waves'),
  rays('Rays'),
  blocks('Blocks'),
  rings('Rings'),
  haze('Haze');

  const CoverStyle(this.label);

  final String label;
}

/// A background and three colors to draw on it.
const coverPalettes = [
  [Color(0xFF2B1B3D), Color(0xFFFF8F6B), Color(0xFFFFC857), Color(0xFFC4437A)],
  [Color(0xFF0B2545), Color(0xFF7CC4FF), Color(0xFF8DE4D0), Color(0xFF3A6EA5)],
  [Color(0xFF12372A), Color(0xFFADBC5F), Color(0xFFFBF3C9), Color(0xFF43785A)],
  [Color(0xFFF2E8D5), Color(0xFFE4572E), Color(0xFF29335C), Color(0xFFF3A712)],
  [Color(0xFF3D0C2E), Color(0xFFFF5D8F), Color(0xFFB9A2FF), Color(0xFF7B2D8B)],
  [Color(0xFF17181C), Color(0xFFE8E6E1), Color(0xFF8A8D97), Color(0xFF45474F)],
  [Color(0xFF7A1E1E), Color(0xFFFF9B71), Color(0xFFFFE8B8), Color(0xFFD64933)],
  [Color(0xFFCFE8EF), Color(0xFF5B5F97), Color(0xFFFF6B6C), Color(0xFFFFC145)],
];

/// A generated cover: a simple abstract picture with text on it. The same
/// design always looks the same.
@immutable
class CoverDesign {
  const CoverDesign({
    required this.title,
    required this.style,
    required this.palette,
    required this.seed,
  });

  static const _side = 800;

  final String title;
  final CoverStyle style;

  /// An index in [coverPalettes].
  final int palette;

  /// Places the shapes.
  final int seed;

  Future<Uint8List> toPng() async {
    final recorder = ui.PictureRecorder();
    CoverPainter(this).paint(Canvas(recorder), const Size.square(_side * 1.0));
    final picture = recorder.endRecording();
    final image = await picture.toImage(_side, _side);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    picture.dispose();
    return data!.buffer.asUint8List();
  }

  @override
  bool operator ==(Object other) =>
      other is CoverDesign &&
      other.title == title &&
      other.style == style &&
      other.palette == palette &&
      other.seed == seed;

  @override
  int get hashCode => Object.hash(title, style, palette, seed);
}

class CoverPainter extends CustomPainter {
  const CoverPainter(this.design);

  final CoverDesign design;

  /// Everything is drawn on a square with this side and then scaled.
  static const _side = 600.0;
  static const _all = Rect.fromLTWH(0, 0, _side, _side);

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..save()
      ..scale(size.width / _side)
      ..clipRect(_all);
    final [background, ...colors] = coverPalettes[design.palette];
    canvas.drawRect(_all, Paint()..color = background);
    final random = Random(design.seed);
    switch (design.style) {
      case CoverStyle.circles:
        _circles(canvas, random, colors);
      case CoverStyle.waves:
        _waves(canvas, random, colors);
      case CoverStyle.rays:
        _rays(canvas, random, colors);
      case CoverStyle.blocks:
        _blocks(canvas, random, colors);
      case CoverStyle.rings:
        _rings(canvas, random, colors);
      case CoverStyle.haze:
        _haze(canvas, random, colors);
    }
    _text(canvas);
    canvas.restore();
  }

  static Offset _anywhere(Random random) =>
      Offset(random.nextDouble() * _side, random.nextDouble() * _side);

  void _circles(Canvas canvas, Random random, List<Color> colors) {
    for (var i = 0; i < 6; i++) {
      canvas.drawCircle(
        _anywhere(random),
        70 + random.nextDouble() * 170,
        Paint()..color = colors[i % 3].withValues(alpha: 0.82),
      );
    }
  }

  void _waves(Canvas canvas, Random random, List<Color> colors) {
    for (var i = 0; i < 5; i++) {
      final level = 60 + i * 115.0;
      final height = 24 + random.nextDouble() * 46;
      final length = 150 + random.nextDouble() * 200;
      final shift = random.nextDouble() * 2 * pi;
      final path = Path()..moveTo(0, _side);
      for (var x = 0.0; x <= _side; x += 5) {
        path.lineTo(x, level + height * sin(x / length * pi + shift));
      }
      path
        ..lineTo(_side, _side)
        ..close();
      canvas.drawPath(path, Paint()..color = colors[i % 3]);
    }
  }

  void _rays(Canvas canvas, Random random, List<Color> colors) {
    final center = Offset(
      100 + random.nextDouble() * 400,
      100 + random.nextDouble() * 250,
    );
    final count = 9 + random.nextInt(8);
    final turn = random.nextDouble() * pi;
    final color = colors[random.nextInt(3)];
    for (var i = 0; i < count; i++) {
      final start = turn + i * 2 * pi / count;
      canvas.drawPath(
        Path()
          ..moveTo(center.dx, center.dy)
          ..arcTo(
            Rect.fromCircle(center: center, radius: 900),
            start,
            pi / count,
            false,
          )
          ..close(),
        Paint()..color = color,
      );
    }
    canvas.drawCircle(
      center,
      60 + random.nextDouble() * 60,
      Paint()..color = colors[(colors.indexOf(color) + 1) % 3],
    );
  }

  void _blocks(Canvas canvas, Random random, List<Color> colors) {
    const cell = _side / 4;
    for (var i = 0; i < 16; i++) {
      final box = Rect.fromLTWH(i % 4 * cell, i ~/ 4 * cell, cell, cell);
      final paint = Paint()..color = colors[random.nextInt(3)];
      final corner = [
        box.topLeft,
        box.topRight,
        box.bottomRight,
        box.bottomLeft,
      ][random.nextInt(4)];
      canvas
        ..save()
        ..clipRect(box);
      switch (random.nextInt(4)) {
        case 0:
          canvas.drawCircle(corner, cell, paint);
        case 1:
          canvas.drawCircle(box.center, cell / 2, paint);
        case 2:
          canvas.drawRect(box, paint);
        default:
          break; // Leaves the background.
      }
      canvas.restore();
    }
  }

  void _rings(Canvas canvas, Random random, List<Color> colors) {
    final center = _anywhere(random);
    final width = 26 + random.nextDouble() * 34;
    for (var i = 26; i >= 0; i--) {
      if (i.isOdd) continue;
      canvas.drawCircle(
        center,
        width * (i + 0.5),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = width
          ..color = colors[i ~/ 2 % 3],
      );
    }
  }

  void _haze(Canvas canvas, Random random, List<Color> colors) {
    for (var i = 0; i < 5; i++) {
      final center = _anywhere(random);
      final radius = 220 + random.nextDouble() * 180;
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..shader = ui.Gradient.radial(center, radius, [
            colors[i % 3],
            colors[i % 3].withValues(alpha: 0),
          ]),
      );
    }
  }

  /// White text at the bottom, on a shade that keeps it readable on any colors.
  void _text(Canvas canvas) {
    final title = design.title.trim();
    if (title.isEmpty) return;
    const margin = 42.0;
    const width = _side - 2 * margin;
    TextPainter layout(double size) => TextPainter(
      text: TextSpan(
        text: title,
        style: TextStyle(
          fontFamily: 'Inter',
          fontSize: size,
          height: 1.08,
          fontWeight: FontWeight.w800,
          letterSpacing: -size / 30,
          color: Colors.white,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 3,
      ellipsis: '…',
    )..layout(maxWidth: width);

    var size = 104.0;
    var text = layout(size);
    // Until it fits with no word broken in two.
    while (size > 44 && text.didExceedMaxLines ||
        size > 20 && text.minIntrinsicWidth > width) {
      text.dispose();
      size -= 6;
      text = layout(size);
    }
    final top = _side - margin - text.height;
    canvas.drawRect(
      _all,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(0, max(0, top - 110)),
          Offset(0, top),
          const [Color(0x00000000), Color(0x99000000)],
        ),
    );
    text
      ..paint(canvas, Offset(margin, top))
      ..dispose();
  }

  @override
  bool shouldRepaint(CoverPainter old) => old.design != design;
}
