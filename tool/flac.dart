import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// Encodes 16-bit PCM as FLAC with verbatim (uncompressed) subframes.
///
/// Test tracks are generated with this instead of ffmpeg, so that the test
/// server needs no audio encoder.
///
/// [samples] is interleaved when [channels] is greater than one.
Uint8List encodeFlac(
  Int16List samples, {
  int sampleRate = 44100,
  int channels = 1,
  Map<String, String> tags = const {},
}) {
  const blockSize = 4096;
  final frames = samples.length ~/ channels;
  final out = BytesBuilder(copy: false)..add(ascii.encode('fLaC'));

  // FLAC stores the MD5 of the little-endian PCM data.
  final pcm = ByteData(samples.length * 2);
  for (var i = 0; i < samples.length; i++) {
    pcm.setInt16(i * 2, samples[i], Endian.little);
  }

  final info = _BitWriter()
    ..write(blockSize, 16)
    ..write(blockSize, 16)
    ..write(0, 24)
    ..write(0, 24)
    ..write(sampleRate, 20)
    ..write(channels - 1, 3)
    ..write(15, 5)
    ..write(0, 4)
    ..write(frames, 32)
    ..addBytes(md5.convert(pcm.buffer.asUint8List()).bytes);
  _addMetadata(out, 0, info.bytes, last: false);

  final comments = BytesBuilder();
  void addString(String value) {
    final bytes = utf8.encode(value);
    comments
      ..add(_uint32le(bytes.length))
      ..add(bytes);
  }

  addString('navify-test');
  comments.add(_uint32le(tags.length));
  tags.forEach((key, value) => addString('$key=$value'));
  _addMetadata(out, 4, comments.takeBytes(), last: true);

  for (var start = 0, n = 0; start < frames; start += blockSize, n++) {
    final size = frames - start < blockSize ? frames - start : blockSize;
    final frame = _BitWriter()
      ..write(0x3ffe, 14)
      ..write(0, 2)
      ..write(7, 4) // Block size follows as 16 bits.
      ..write(0, 4) // Sample rate comes from STREAMINFO.
      ..write(channels - 1, 4)
      ..write(4, 3) // 16 bits per sample.
      ..write(0, 1)
      ..addBytes(_utf8Number(n))
      ..write(size - 1, 16);
    frame.write(_crc(frame.bytes, 0x07, 8), 8);
    for (var channel = 0; channel < channels; channel++) {
      frame.write(2, 8); // Verbatim subframe, no wasted bits.
      for (var i = 0; i < size; i++) {
        frame.write(samples[(start + i) * channels + channel] & 0xffff, 16);
      }
    }
    frame.write(_crc(frame.bytes, 0x8005, 16), 16);
    out.add(frame.bytes);
  }
  return out.takeBytes();
}

void _addMetadata(
  BytesBuilder out,
  int type,
  List<int> data, {
  required bool last,
}) {
  final header = _BitWriter()
    ..write(last ? 1 : 0, 1)
    ..write(type, 7)
    ..write(data.length, 24);
  out
    ..add(header.bytes)
    ..add(data);
}

List<int> _uint32le(int value) => [
  value & 0xff,
  (value >> 8) & 0xff,
  (value >> 16) & 0xff,
  (value >> 24) & 0xff,
];

/// FLAC numbers its frames with the UTF-8 scheme.
List<int> _utf8Number(int value) => utf8.encode(String.fromCharCode(value));

int _crc(List<int> bytes, int polynomial, int width) {
  final top = 1 << (width - 1);
  final mask = (1 << width) - 1;
  var crc = 0;
  for (final byte in bytes) {
    crc ^= byte << (width - 8);
    for (var i = 0; i < 8; i++) {
      crc = (crc & top) != 0 ? ((crc << 1) ^ polynomial) & mask : crc << 1;
    }
  }
  return crc & mask;
}

class _BitWriter {
  final _bytes = <int>[];
  int _current = 0;
  int _filled = 0;

  List<int> get bytes {
    assert(_filled == 0, 'not on a byte boundary');
    return _bytes;
  }

  void write(int value, int bits) {
    for (var i = bits - 1; i >= 0; i--) {
      _current = (_current << 1) | ((value >> i) & 1);
      if (++_filled == 8) {
        _bytes.add(_current);
        _current = 0;
        _filled = 0;
      }
    }
  }

  void addBytes(List<int> bytes) {
    for (final byte in bytes) {
      write(byte, 8);
    }
  }
}
