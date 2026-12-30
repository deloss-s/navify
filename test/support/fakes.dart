import 'dart:async';

import 'package:navify/api/models.dart';
import 'package:navify/data/settings.dart';
import 'package:navify/player/player_controller.dart';
import 'package:navify/player/player_engine.dart';

Song song(int n, {int seconds = 200, int? bitRate}) => Song(
  id: 's$n',
  title: 'Song $n',
  artist: 'Artist',
  album: 'Album',
  duration: Duration(seconds: seconds),
  bitRate: bitRate,
);

List<Song> songs(int count) => [for (var i = 0; i < count; i++) song(i)];

/// Records what it is told and plays nothing.
class FakeEngine implements PlayerEngine {
  final eventSink = StreamController<EngineEvent>.broadcast(sync: true);
  final commandSink = StreamController<EngineCommand>.broadcast(sync: true);
  final playingSink = StreamController<bool>.broadcast(sync: true);
  final positionSink = StreamController<Duration>.broadcast(sync: true);
  final waitingSink = StreamController<bool>.broadcast(sync: true);

  final opened = <EngineTrack>[];
  EngineTrack? next;
  final seeks = <Duration>[];
  final covers = <String?>[];
  int stops = 0;
  double volume = -1;

  EngineTrack get track => opened.last;

  /// Lets [seconds] of sound pass, like the real engine would report it.
  void run(int seconds, {int from = 0}) {
    for (var i = 0; i <= seconds * 2; i++) {
      positionSink.add(Duration(milliseconds: from * 1000 + i * 500));
    }
  }

  @override
  Stream<EngineEvent> get events => eventSink.stream;
  @override
  Stream<EngineCommand> get commands => commandSink.stream;
  @override
  Stream<bool> get playing => playingSink.stream;
  @override
  Stream<Duration> get position => positionSink.stream;
  @override
  Stream<bool> get waiting => waitingSink.stream;

  @override
  Future<void> open(EngineTrack track, {EngineTrack? next}) async {
    opened.add(track);
    this.next = next;
  }

  @override
  Future<void> setNext(EngineTrack? next) async => this.next = next;
  @override
  Future<void> play() async {}
  @override
  Future<void> pause() async {}
  @override
  Future<void> stop() async => stops++;
  @override
  Future<void> retry() async {}
  @override
  Future<void> seek(Duration position) async => seeks.add(position);
  @override
  Future<void> setVolume(double volume) async => this.volume = volume;
  @override
  Future<void> setReplayGain(ReplayGainMode mode) async {}
  @override
  Future<void> showInSystem(EngineTrack track, {String? coverPath}) async =>
      covers.add(coverPath);
  @override
  Future<void> dispose() async {}
}

class FakeSource implements PlayerSource {
  @override
  bool canSeekTranscoded = true;

  final local = <String>{};

  @override
  bool isOffline = false;

  @override
  Uri? localUrl(String id) =>
      local.contains(id) ? Uri.file('/music/$id') : null;

  @override
  Uri streamUrl(
    String id, {
    int? transcodeTo,
    Duration offset = Duration.zero,
  }) => Uri.parse(
    'test:$id${transcodeTo == null ? '' : '?kbps=$transcodeTo&from=${offset.inSeconds}'}',
  );

  @override
  Future<String?> coverPath(Song song) async => '/covers/${song.id}';
}
