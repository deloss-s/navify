import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:navify/ui/widgets/cover_art.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('every style draws its own picture, the same each time', () async {
    final seen = <int>{};
    // Set to look at the pictures.
    final folder = Platform.environment['COVERS'];
    for (final style in CoverStyle.values) {
      final design = CoverDesign(
        title: [
          'Лето',
          'Late Night Drive',
          'Unbelievablylongword',
        ][style.index % 3],
        style: style,
        palette: style.index,
        seed: 7 + style.index,
      );
      final png = await design.toPng();
      expect(await design.toPng(), png);
      seen.add(Object.hashAll(png));
      if (folder != null) {
        File('$folder/${style.name}.png').writeAsBytesSync(png);
      }
    }
    expect(seen, hasLength(CoverStyle.values.length));
  });
}
