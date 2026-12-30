import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:navify/api/subsonic_client.dart';
import 'package:navify/data/json_file.dart';
import 'package:navify/player/play_queue.dart';
import 'package:navify/player/player_controller.dart';
import 'package:navify/player/player_engine.dart';
import 'package:navify/player/scrobbler.dart';

import '../support/fakes.dart';

void main() {
  late Directory dir;
  late FakeEngine engine;
  late FakeSource source;
  late PlayerController player;
  late List<String> scrobbles;
  late List<String> errors;

  Future<void> settle() async {
    await pumpEventQueue(times: 50);
    // Files take longer there.
    if (Platform.isWindows) {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
  }

  PlayerController create({Quality quality = Quality.original}) {
    engine = FakeEngine();
    source = FakeSource();
    final controller = PlayerController(
      engine: engine,
      source: source,
      scrobbler: Scrobbler((id, {required submission, time}) async {
        scrobbles.add('$id $submission');
      }, JsonFile(File('${dir.path}/scrobbles.json'))),
      queueFile: JsonFile(File('${dir.path}/queue.json')),
      positionFile: JsonFile(File('${dir.path}/position.json')),
      quality: quality,
    );
    controller.errors.listen(errors.add);
    return controller;
  }

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('navify');
    scrobbles = [];
    errors = [];
    player = create();
  });
  tearDown(() async {
    player.dispose();
    // Writes of the queue may still be on their way.
    for (var tries = 0; dir.existsSync(); tries++) {
      await settle();
      try {
        dir.deleteSync(recursive: true);
      } on FileSystemException {
        if (tries == 20) rethrow;
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    }
  });

  test('opens the song together with the one after it', () async {
    await player.playSongs(songs(3), index: 1, source: 'Album');
    expect('${engine.track.url}', 'test:s1');
    expect('${engine.next!.url}', 'test:s2');
    expect(player.isPlaying, isTrue);
  });

  group('downloaded songs', () {
    test('play from their files, never converted', () async {
      player.dispose();
      player = create(quality: Quality.values.last);
      source.local.addAll(['s0', 's1']);
      await player.playSongs([
        for (var i = 0; i < 3; i++) song(i, bitRate: 900),
      ], source: 'Album');
      expect('${engine.track.url}', 'file:///music/s0');
      expect('${engine.next!.url}', 'file:///music/s1');
      engine.eventSink.add(EngineEvent.advanced);
      await settle();
      expect('${engine.next!.url}', startsWith('test:s2?kbps='));
    });

    test('are the only ones to play without the server', () async {
      source
        ..isOffline = true
        ..local.addAll(['s1', 's2']);
      await player.playSongs(songs(3), index: 0, source: 'Album');
      await settle();
      expect(engine.opened, isEmpty);
      expect(errors, hasLength(1));

      await player.playSongs(songs(3), source: 'Album');
      expect('${engine.track.url}', 'file:///music/s1');
      await player.playSongs(songs(4), index: 2, source: 'Album');
      expect('${engine.track.url}', 'file:///music/s2');
      expect(engine.next, isNull);

      source.local.clear();
      await player.playSongs(songs(3), source: 'Album');
      await settle();
      expect(errors, hasLength(2));
    });

    test('replace the next stream when the network goes', () async {
      await player.playSongs(songs(2), source: 'Album');
      source.local.add('s1');
      player.preferLocalNext();
      expect('${engine.next!.url}', 'file:///music/s1');
    });
  });

  test('follows the engine to the next song without opening it', () async {
    await player.playSongs(songs(3), source: 'Album');
    engine.eventSink.add(EngineEvent.advanced);
    await settle();
    expect(player.current!.id, 's1');
    expect(engine.opened, hasLength(1));
    expect('${engine.next!.url}', 'test:s2');
  });

  test('gives the engine a new next song when the queue changes', () async {
    await player.playSongs(songs(3), source: 'Album');
    player.playNext([song(9)]);
    expect('${engine.next!.url}', 'test:s9');
    player.removeFromQueue(player.manual.single.uid);
    expect('${engine.next!.url}', 'test:s1');
    player
      ..cycleRepeat()
      ..cycleRepeat();
    expect(player.repeat, RepeatMode.one);
    expect('${engine.next!.url}', 'test:s0');
  });

  test('stops at the end and can start again', () async {
    await player.playSongs(songs(1), source: 'Album');
    expect(engine.next, isNull);
    engine.eventSink.add(EngineEvent.finished);
    await settle();
    expect(player.isPlaying, isFalse);
    expect(player.current!.id, 's0');
    await player.play();
    expect(engine.opened, hasLength(2));
  });

  test('previous restarts the song after three seconds', () async {
    await player.playSongs(songs(3), index: 1, source: 'Album');
    engine.run(5);
    await player.previous();
    expect(player.current!.id, 's1');
    expect(engine.seeks, [Duration.zero]);
    await player.previous();
    expect(player.current!.id, 's0');
  });

  group('listens', () {
    /// Each is on disk before it goes to the server, and disks can be slow.
    Future<void> reported(int count) async {
      for (var tries = 0; tries < 200 && scrobbles.length < count; tries++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      await settle();
    }

    test('are reported once, and the current song at its start', () async {
      await player.playSongs(songs(2), source: 'Album');
      engine.run(199);
      await reported(2);
      expect(scrobbles, ['s0 false', 's0 true']);
    });

    test('do not count what was skipped by seeking', () async {
      await player.playSongs(songs(2), source: 'Album');
      engine.run(20);
      await player.seek(const Duration(seconds: 180));
      engine.run(19, from: 180);
      await settle();
      expect(scrobbles, ['s0 false']);
    });

    test('count again when a song repeats', () async {
      await player.playSongs(songs(1), source: 'Album');
      player
        ..cycleRepeat()
        ..cycleRepeat();
      engine.run(199);
      engine.eventSink.add(EngineEvent.advanced);
      engine.run(199);
      await reported(4);
      expect(scrobbles.where((s) => s.endsWith('true')), hasLength(2));
    });
  });

  group('failures', () {
    test('ask the server to convert the song, once', () async {
      await player.playSongs(songs(2), source: 'Album');
      engine.eventSink.add(EngineEvent.failed);
      await settle();
      expect('${engine.track.url}', 'test:s0?kbps=320&from=0');
      expect(errors, isEmpty);
      engine.eventSink.add(EngineEvent.failed);
      await settle();
      expect('${engine.track.url}', 'test:s1');
      expect(errors, ['Cannot play "Song 0".']);
    });

    test('stop playback after three songs in a row', () async {
      await player.playSongs(songs(10), source: 'Album');
      for (var i = 0; i < 6; i++) {
        engine.eventSink.add(EngineEvent.failed);
        await settle();
      }
      expect(player.isPlaying, isFalse);
      expect(player.current!.id, 's2');
      expect(errors, hasLength(3));
      expect(errors.last, contains('stopped'));
    });

    test('a song that plays resets the count', () async {
      await player.playSongs(songs(10), source: 'Album');
      for (var i = 0; i < 4; i++) {
        engine.eventSink.add(EngineEvent.failed);
        await settle();
      }
      engine.run(5);
      for (var i = 0; i < 4; i++) {
        engine.eventSink.add(EngineEvent.failed);
        await settle();
      }
      expect(player.isPlaying, isTrue);
    });
  });

  group('converted streams', () {
    test('are requested only for songs above the limit', () async {
      player.dispose();
      player = create(quality: Quality.medium);
      await player.playSongs([
        song(0, bitRate: 900),
        song(1, bitRate: 128),
      ], source: 'Album');
      expect('${engine.track.url}', 'test:s0?kbps=192&from=0');
      expect('${engine.next!.url}', 'test:s1');
    });

    test('seek by asking for a new stream', () async {
      player.dispose();
      player = create(quality: Quality.medium);
      await player.playSongs([song(0, bitRate: 900)], source: 'Album');
      engine.run(10);
      await player.seek(const Duration(seconds: 60));
      expect('${engine.track.url}', 'test:s0?kbps=192&from=60');
      expect(engine.seeks, isEmpty);
      engine.run(5);
      expect(player.position.value, const Duration(seconds: 65));
      await settle();
      expect(scrobbles, ['s0 false'], reason: 'still the same listen');
    });

    test('seek normally when the server cannot start in the middle', () async {
      player.dispose();
      player = create(quality: Quality.medium);
      source.canSeekTranscoded = false;
      await player.playSongs([song(0, bitRate: 900)], source: 'Album');
      await player.seek(const Duration(seconds: 60));
      expect(engine.seeks, [const Duration(seconds: 60)]);
    });
  });

  test('comes back after a restart, paused and at the same place', () async {
    await player.playSongs(songs(3), index: 1, source: 'Album');
    engine.run(42);
    await player.pause();
    await settle();
    player.dispose();
    await settle();

    player = create();
    expect(player.current!.id, 's1');
    expect(player.source, 'Album');
    expect(player.position.value, const Duration(seconds: 42));
    expect(player.isPlaying, isFalse);
    expect(engine.opened, isEmpty);
    await player.play();
    expect(engine.track.start, const Duration(seconds: 42));
  });

  test('reset leaves nothing behind', () async {
    await player.playSongs(songs(3), source: 'Album');
    await settle();
    await player.reset();
    await settle();
    expect(player.current, isNull);
    expect(File('${dir.path}/queue.json').existsSync(), isFalse);
    expect(File('${dir.path}/position.json').existsSync(), isFalse);
  });

  test('mute remembers the volume', () async {
    await player.setVolume(0.4);
    await player.toggleMute();
    expect(engine.volume, 0);
    await player.toggleMute();
    expect(engine.volume, 0.4);
  });

  test('media keys work and the system gets a local cover', () async {
    await player.playSongs(songs(3), source: 'Album');
    engine.commandSink.add(EngineCommand.next);
    await settle();
    expect(player.current!.id, 's1');
    expect(engine.covers.last, '/covers/s1');
  });
}
