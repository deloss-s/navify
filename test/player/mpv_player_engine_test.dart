import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:navify/player/mpv_player_engine.dart';
import 'package:navify/player/player_engine.dart';

import '../../tool/flac.dart';
import '../support/audio_server.dart';
import '../support/signal.dart';

void main() {
  late AudioServer server;
  late MpvPlayerEngine engine;
  late List<EngineEvent> events;

  EngineTrack track(String file, {Duration start = Duration.zero}) =>
      EngineTrack(server.url(file), start: start);
  Future<void> until(EngineEvent event) => engine.events
      .firstWhere((e) => e == event)
      .timeout(const Duration(seconds: 8));

  setUp(() async {
    final second = encodeFlac(sine(const Duration(seconds: 1)));
    server = await AudioServer.start({
      'a.flac': second,
      'b.flac': second,
      'c.flac': second,
      'long.flac': encodeFlac(sine(const Duration(seconds: 6))),
      'broken.flac': Uint8List.fromList(List.filled(5000, 7)),
    });
    engine = await MpvPlayerEngine.create();
    await engine.player.setRawProperty('ao', 'null');
    events = [];
    engine.events.listen(events.add);
  });
  tearDown(() async {
    await engine.dispose();
    await server.close();
  });

  test('goes on for as long as it is given a next track', () async {
    await engine.open(track('a.flac'), next: track('b.flac'));
    await until(EngineEvent.advanced);
    await engine.setNext(track('c.flac'));
    await until(EngineEvent.advanced);
    await until(EngineEvent.finished);
    expect(events, [
      EngineEvent.advanced,
      EngineEvent.advanced,
      EngineEvent.finished,
    ]);
  });

  // One second of a sine, made with afconvert. macOS cannot encode the rest.
  for (final file in ['aac.m4a', 'alac.m4a', 'opus.caf']) {
    test('plays $file to the end', () async {
      final music = await AudioServer.start({
        file: File('test/support/audio/$file').readAsBytesSync(),
      });
      addTearDown(music.close);
      var reached = Duration.zero;
      engine.position.listen((p) => reached = p > reached ? p : reached);
      await engine.open(EngineTrack(music.url(file)));
      await until(EngineEvent.finished);
      expect(events, [EngineEvent.finished]);
      expect(reached.inMilliseconds, closeTo(1000, 150));
    });
  }

  test('repeats the same track', () async {
    await engine.open(track('a.flac'), next: track('a.flac'));
    await until(EngineEvent.advanced);
    await engine.setNext(track('a.flac'));
    await until(EngineEvent.advanced);
    expect(events, [EngineEvent.advanced, EngineEvent.advanced]);
  });

  test('a replaced next track is not played', () async {
    await engine.open(track('a.flac'), next: track('long.flac'));
    await engine.setNext(null);
    await until(EngineEvent.finished);
    expect(events, [EngineEvent.finished]);
  });

  test('reports a broken file and can go on from there', () async {
    await engine.open(track('broken.flac'), next: track('b.flac'));
    await until(EngineEvent.failed);
    await engine.open(track('a.flac'));
    await until(EngineEvent.finished);
    expect(events, [EngineEvent.failed, EngineEvent.finished]);
  });

  test('reports a broken file that comes second', () async {
    await engine.open(track('a.flac'), next: track('broken.flac'));
    await until(EngineEvent.failed);
    expect(events, [EngineEvent.advanced, EngineEvent.failed]);
  });

  test('starts in the middle and seeks', () async {
    await engine.open(track('long.flac', start: const Duration(seconds: 2)));
    final first = await engine.position
        .firstWhere((p) => p > Duration.zero)
        .timeout(const Duration(seconds: 5));
    expect(first.inMilliseconds, greaterThanOrEqualTo(2000));
    await engine.seek(const Duration(seconds: 5));
    await engine.position
        .firstWhere((p) => p >= const Duration(seconds: 5))
        .timeout(const Duration(seconds: 1));
  });
}
