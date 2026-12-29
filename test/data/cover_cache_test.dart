import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:navify/data/cover_cache.dart';

void main() {
  late Directory dir;
  late List<String> loads;

  Future<Uint8List> load(String id, int size) async {
    loads.add(id);
    return Uint8List(100);
  }

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('navify');
    loads = [];
  });
  tearDown(() => dir.delete(recursive: true));

  test(
    'downloads a cover once, even when asked twice at the same time',
    () async {
      final cache = CoverCache(dir, maxBytes: 1000);
      await Future.wait([cache.get('a', 1, load), cache.get('a', 1, load)]);
      await CoverCache(dir, maxBytes: 1000).get('a', 1, load);
      expect(loads, ['a']);
    },
  );

  test('drops what was not used for the longest time', () async {
    final cache = CoverCache(dir, maxBytes: 250);
    await cache.get('a', 1, load);
    await cache.get('b', 1, load);
    await cache.get('a', 1, load);
    await cache.get('c', 1, load);
    expect(await cache.size(), 200);
    await cache.get('a', 1, load);
    expect(loads, ['a', 'b', 'c']);
    await cache.get('b', 1, load);
    expect(loads.last, 'b');
  });

  test('clear removes the files', () async {
    final cache = CoverCache(dir, maxBytes: 1000);
    await cache.get('a', 1, load);
    await cache.clear();
    expect(dir.listSync(), isEmpty);
    expect(await cache.size(), 0);
  });

  test('a failed download is not remembered', () async {
    final cache = CoverCache(dir, maxBytes: 1000);
    await expectLater(
      cache.get('a', 1, (_, _) async => throw const FormatException()),
      throwsFormatException,
    );
    await cache.get('a', 1, load);
    expect(loads, ['a']);
  });
}
