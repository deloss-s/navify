import 'dart:async';

import 'package:meta/meta.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../app_info.dart';
import '../data/settings.dart' show ReplayGainMode;
import 'player_engine.dart';

/// [PlayerEngine] on libmpv, through `mpv_audio_kit`.
///
/// mpv gets a playlist of at most two entries. When it moves to the second
/// one, the first is dropped and the owner provides a new second one.
class MpvPlayerEngine implements PlayerEngine {
  MpvPlayerEngine._(this.player) {
    _subscriptions = [
      player.stream.playlist.listen(_onPlaylist),
      player.stream.endFile.listen(_onEndFile),
      player.stream.completed.where((completed) => completed).listen((_) {
        if (!_failed && _loaded) _events.add(EngineEvent.finished);
      }),
      player.stream.mediaSessionCommands.listen((command) {
        if (command is MediaSessionCommandNext) {
          _commands.add(EngineCommand.next);
        } else if (command is MediaSessionCommandPrevious) {
          _commands.add(EngineCommand.previous);
        }
      }),
    ];
  }

  /// [extraAuthorities] is a PEM file with certificates to trust on top of
  /// the public ones, which mpv has built in.
  static Future<MpvPlayerEngine> create({String? extraAuthorities}) async {
    MpvAudioKit.ensureInitialized();
    final player = Player();
    // Already the default. Set anyway, so that a change of the default in the
    // package cannot switch certificate checks off.
    await player.setTlsVerify(true);
    if (extraAuthorities != null) {
      await player.setTlsExtraCaFile(extraAuthorities);
    }
    await player.setPrefetchPlaylist(true);
    // Navidrome tells players apart by User-Agent too.
    await player.setRawProperty('user-agent', appName);
    return MpvPlayerEngine._(player);
  }

  /// For tests that redirect the audio output or trust a test certificate.
  @visibleForTesting
  final Player player;

  final _events = StreamController<EngineEvent>.broadcast();
  final _commands = StreamController<EngineCommand>.broadcast();
  late final List<StreamSubscription<void>> _subscriptions;
  Future<void> _last = Future.value();
  bool _loaded = false;
  bool _failed = false;

  /// The entries given to mpv. News about any other entry is out of date.
  Media? _current;
  Media? _next;

  @override
  Stream<EngineEvent> get events => _events.stream;

  @override
  Stream<EngineCommand> get commands => _commands.stream;

  @override
  Stream<bool> get playing => player.stream.playWhenReady;

  @override
  Stream<Duration> get position => player.stream.position;

  @override
  Stream<bool> get waiting => player.stream.networkWait
      .map((wait) => wait.phase != NetworkWaitPhase.none)
      .distinct();

  @override
  Future<void> open(EngineTrack track, {EngineTrack? next}) => _queue(() async {
    final current = _current = _media(track);
    final following = _next = next == null ? null : _media(next);
    _failed = false;
    _loaded = true;
    await player.openAll([current, ?following], play: true);
  });

  @override
  Future<void> setNext(EngineTrack? next) => _queue(() async {
    if (!_loaded) return;
    // Asks mpv itself: the package's own state lags behind.
    final position = await _number('playlist-pos');
    for (
      var i = await _number('playlist-count') - 1;
      i > position && position >= 0;
      i--
    ) {
      await player.remove(i);
    }
    final following = _next = next == null ? null : _media(next);
    if (following != null) await player.add(following);
  });

  @override
  Future<void> play() => player.play();

  @override
  Future<void> pause() => player.pause();

  @override
  Future<void> stop() => _queue(() async {
    _loaded = false;
    _current = _next = null;
    await player.stop();
  });

  @override
  Future<void> retry() => player.retry();

  @override
  Future<void> seek(Duration position) => player.seek(position);

  @override
  Future<void> setVolume(double volume) => player.setVolume(volume * 100);

  @override
  Future<void> setReplayGain(ReplayGainMode mode) => player.setReplayGain(
    ReplayGainSettings(
      mode: switch (mode) {
        ReplayGainMode.off => ReplayGain.no,
        ReplayGainMode.track => ReplayGain.track,
        ReplayGainMode.album => ReplayGain.album,
      },
    ),
  );

  @override
  Future<void> showInSystem(EngineTrack track, {String? coverPath}) =>
      player.setMediaSession(
        MediaSession(
          title: track.title,
          artist: track.artist,
          album: track.album,
          artwork: coverPath == null
              ? MediaSessionArtwork.embedded
              : MediaSessionArtwork.uri(Uri.file(coverPath)),
          // The queue is not mpv's playlist.
          autoApplyPlaylistNavigation: false,
          appName: appName,
        ),
      );

  @override
  Future<void> dispose() async {
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    await player.dispose();
    await _events.close();
    await _commands.close();
  }

  Media _media(EngineTrack track) => Media(
    '${track.url}',
    start: track.start > Duration.zero ? track.start : null,
    extras: {
      'title': track.title,
      'artist': track.artist,
      'album': track.album,
    },
  );

  void _onPlaylist(Playlist playlist) {
    final entry = playlist.current;
    if (entry == null || !identical(entry, _next) || _failed) return;
    _current = entry;
    _next = null;
    _events.add(EngineEvent.advanced);
    unawaited(
      _queue(() async {
        if (await _number('playlist-pos') > 0) await player.remove(0);
      }),
    );
  }

  void _onEndFile(MpvFileEndedEvent event) {
    if (event.reason != MpvEndFileReason.error ||
        !identical(event.media, _current)) {
      return;
    }
    // mpv goes on to the next entry now. The owner decides instead.
    _failed = true;
    _events.add(EngineEvent.failed);
  }

  Future<int> _number(String property) async =>
      int.tryParse(await player.getRawProperty(property) ?? '') ?? -1;

  /// Runs changes of the playlist one after another.
  Future<void> _queue(Future<void> Function() change) =>
      _last = _last.catchError((Object _) {}).then((_) => change());
}
