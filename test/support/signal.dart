import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

const sampleRate = 44100;

/// A continuous sine wave, 16-bit mono.
Int16List sine(Duration length, {double frequency = 441.7}) =>
    Int16List.fromList([
      for (var i = 0; i < length.inMilliseconds * sampleRate ~/ 1000; i++)
        (12000 * sin(2 * pi * frequency * i / sampleRate)).round(),
    ]);

/// Reads the samples of a 16-bit mono WAV file.
Int16List readWav(File file) {
  final bytes = file.readAsBytesSync();
  final data = ByteData.sublistView(bytes);
  if (data.getUint16(22, Endian.little) != 1 ||
      data.getUint16(34, Endian.little) != 16) {
    throw const FormatException('Expected 16-bit mono');
  }
  var offset = 12;
  while (String.fromCharCodes(bytes, offset, offset + 4) != 'data') {
    offset += 8 + data.getUint32(offset + 4, Endian.little);
  }
  offset += 8;
  return Int16List.fromList([
    for (var i = offset; i + 1 < bytes.length; i += 2)
      data.getInt16(i, Endian.little),
  ]);
}
