import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'flac.dart';

const _rate = 44100;

/// Fills test_server/music with short generated albums for the test server.
void main() {
  final root = Directory('test_server/music');
  if (root.existsSync()) root.deleteSync(recursive: true);

  void album(
    String artist,
    String title, {
    required int year,
    required String genre,
    required List<int> color,
    required List<List<String>> discs,
  }) {
    final dir = Directory('${root.path}/$artist/$title')
      ..createSync(recursive: true);
    File('${dir.path}/cover.png').writeAsBytesSync(_cover(color));
    for (final (disc, tracks) in discs.indexed) {
      for (final (index, name) in tracks.indexed) {
        File('${dir.path}/${disc + 1}-${index + 1} $name.flac')
            .writeAsBytesSync(
              encodeFlac(
                _tone(220 * pow(2, (disc * 5 + index * 2) / 12), seconds: 5),
                tags: {
                  'TITLE': name,
                  'ARTIST': artist,
                  'ALBUMARTIST': artist,
                  'ALBUM': title,
                  'DATE': '$year',
                  'GENRE': genre,
                  'TRACKNUMBER': '${index + 1}',
                  'DISCNUMBER': '${disc + 1}',
                },
              ),
            );
      }
    }
  }

  album(
    'Test Signals',
    'Sine Waves',
    year: 2001,
    color: [230, 120, 40],
    genre: 'Electronic',
    discs: [
      ['First Tone', 'Second Tone', 'Third Tone'],
    ],
  );
  album(
    'Test Signals',
    'Two Discs',
    year: 2010,
    color: [40, 120, 210],
    genre: 'Ambient',
    discs: [
      ['Disc One A', 'Disc One B'],
      ['Disc Two A', 'Disc Two B'],
    ],
  );
  album(
    'Проверка',
    'Кириллица',
    year: 2020,
    color: [60, 170, 110],
    genre: 'Electronic',
    discs: [
      ['Первый трек', 'Второй трек'],
    ],
  );

  File('${root.path}/Recent Years.nsp').writeAsStringSync('''
{
  "name": "Recent Years",
  "comment": "A smart playlist, read-only for clients",
  "all": [{"gt": {"year": 2005}}],
  "sort": "title"
}
''');
  stdout.writeln('Generated ${root.path}');
}

Int16List _tone(num frequency, {required int seconds}) {
  final length = _rate * seconds;
  return Int16List.fromList([
    for (var i = 0; i < length; i++)
      // Fades in and out, so that tracks do not click.
      (6000 *
              min(1, min(i, length - i) / 2000) *
              sin(2 * pi * frequency * i / _rate))
          .round(),
  ]);
}

/// A PNG of [color] with diagonal stripes.
Uint8List _cover(List<int> color) {
  const size = 600;
  final pixels = BytesBuilder();
  for (var y = 0; y < size; y++) {
    pixels.addByte(0);
    for (var x = 0; x < size; x++) {
      final shade = 0.45 + 0.55 * ((x + y) ~/ 75 % 4) / 3;
      pixels.add([for (final part in color) (part * shade).round()]);
    }
  }
  final png = BytesBuilder()..add([137, 80, 78, 71, 13, 10, 26, 10]);
  void chunk(String type, List<int> data) {
    final body = [...type.codeUnits, ...data];
    final numbers = ByteData(8)
      ..setUint32(0, data.length)
      ..setUint32(4, _crc32(body));
    png
      ..add(numbers.buffer.asUint8List(0, 4))
      ..add(body)
      ..add(numbers.buffer.asUint8List(4, 4));
  }

  final header = ByteData(13)
    ..setUint32(0, size)
    ..setUint32(4, size)
    ..setUint8(8, 8)
    ..setUint8(9, 2);
  chunk('IHDR', header.buffer.asUint8List());
  chunk('IDAT', zlib.encode(pixels.takeBytes()));
  chunk('IEND', const []);
  return png.takeBytes();
}

int _crc32(List<int> data) {
  var crc = 0xFFFFFFFF;
  for (final byte in data) {
    crc ^= byte;
    for (var bit = 0; bit < 8; bit++) {
      crc = crc & 1 == 1 ? (crc >> 1) ^ 0xEDB88320 : crc >> 1;
    }
  }
  return crc ^ 0xFFFFFFFF;
}
