import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:navify/app_info.dart';
import 'package:navify/player/mpv_player_engine.dart';
import 'package:navify/player/player_engine.dart';

import '../../tool/flac.dart';
import '../support/audio_server.dart';
import '../support/signal.dart';

void main() {
  test('two halves of one signal play over HTTP as if never cut', () async {
    final signal = sine(const Duration(seconds: 4));
    const cut = 2 * sampleRate + 1234;
    final server = await AudioServer.start({
      'a.flac': encodeFlac(Int16List.sublistView(signal, 0, cut)),
      'b.flac': encodeFlac(Int16List.sublistView(signal, cut)),
    });
    final dir = await Directory.systemTemp.createTemp('navify_gapless');
    final wav = File('${dir.path}/out.wav');
    final engine = await MpvPlayerEngine.create();
    addTearDown(() async {
      await server.close();
      await dir.delete(recursive: true);
    });

    // Writes what would reach the sound card to a file.
    await engine.player.setRawProperty('ao-pcm-file', wav.path);
    await engine.player.setRawProperty('ao', 'pcm');
    final finished = engine.events.firstWhere(
      (event) => event == EngineEvent.finished,
    );
    await engine.open(
      EngineTrack(server.url('a.flac')),
      next: EngineTrack(server.url('b.flac')),
    );
    await finished.timeout(const Duration(seconds: 20));
    await engine.dispose();

    expect(readWav(wav), signal);
    expect(server.userAgents, everyElement(appName));
  });
}
