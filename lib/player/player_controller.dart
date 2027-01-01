import 'dart:async';

import 'package:flutter/foundation.dart';

import '../api/models.dart';
import '../api/subsonic_client.dart';
import '../data/json_file.dart';
import '../data/settings.dart' show ReplayGainMode;
import 'listen_tracker.dart';
import 'play_queue.dart';
import 'player_engine.dart';
import 'scrobbler.dart';

/// Where the player gets its sound and covers from.
abstract interface class PlayerSource {
  Uri streamUrl(String id, {int? transcodeTo, Duration offset});

  /// The downloaded song, or null.
  Uri? localUrl(String id);

  /// Whether only downloaded songs can be played now.
  bool get isOffline;

  /// Whether [streamUrl] honours the offset for converted streams.
  bool get canSeekTranscoded;

  /// The cover as a local file, or null when there is none.
  Future<String?> coverPath(Song song);
}

/// Plays the queue: decides what the engine plays, counts listens and keeps
/// everything for the next start.
class PlayerController extends ChangeNotifier {
  PlayerController({
    required this._engine,
    required this._source,
    required this._scrobbler,
    required this._queueFile,
    required this._positionFile,
    PlayQueue? queue,
    this._quality = Quality.original,
    double volume = 1,
    ReplayGainMode replayGain = ReplayGainMode.off,
    DateTime Function()? clock,
  }) : _queue = queue ?? PlayQueue(),
       _volume = volume,
       _clock = clock ?? DateTime.now {
    _subscriptions = [
      _engine.events.listen(_onEvent),
      _engine.commands.listen(
        (command) => switch (command) {
          EngineCommand.next => next(),
          EngineCommand.previous => previous(),
        },
      ),
      _engine.playing.listen((playing) {
        if (!_opened || playing == _playing) return;
        _playing = playing;
        if (!playing) _savePosition();
        notifyListeners();
      }),
      _engine.waiting.listen((waiting) {
        _waiting = waiting;
        notifyListeners();
      }),
      _engine.position.listen(_onPosition),
    ];
    unawaited(_engine.setVolume(volume));
    unawaited(_engine.setReplayGain(replayGain));
    _restore();
  }

  static const _restartAfter = Duration(seconds: 3);
  static const _coverPatience = Duration(milliseconds: 300);
  static const _maxFailures = 3;
  static const _fallbackBitRate = 320;

  final PlayerEngine _engine;
  final PlayerSource _source;
  final Scrobbler _scrobbler;
  final JsonFile _queueFile;
  final JsonFile _positionFile;
  final PlayQueue _queue;
  final DateTime Function() _clock;
  late final List<StreamSubscription<void>> _subscriptions;

  Quality _quality;

  final _position = ValueNotifier(Duration.zero);
  final _errors = StreamController<String>.broadcast();
  final _started = StreamController<void>.broadcast();

  bool _playing = false;
  bool _waiting = false;

  /// Whether the engine has the current song. False after a restart until the
  /// user presses play, so that nothing is downloaded before that.
  bool _opened = false;
  double _volume;
  bool _muted = false;

  /// The kbps the current stream is converted to, and where it was cut.
  int? _transcodedTo;
  Duration _offset = Duration.zero;
  bool _retried = false;
  int _failures = 0;
  ListenTracker? _tracker;
  QueueItem? _trackedItem;
  bool _announced = false;
  int? _nextUid;
  int? _nextTranscodedTo;
  int _savedSecond = 0;
  bool _disposed = false;

  QueueItem? get currentItem => _queue.current;
  Song? get current => _queue.current?.song;
  String get source => _queue.source;
  List<QueueItem> get manual => _queue.manual;
  List<QueueItem> get upcoming => _queue.upcoming;
  bool get shuffle => _queue.shuffle;
  RepeatMode get repeat => _queue.repeat;
  bool get isPlaying => _playing;

  /// Whether the sound stopped until the network is back.
  bool get isWaiting => _waiting;
  double get volume => _volume;
  bool get isMuted => _muted;

  /// Changes several times a second, so it does not notify the controller's
  /// own listeners.
  ValueListenable<Duration> get position => _position;

  /// Messages for the user.
  Stream<String> get errors => _errors.stream;

  /// Fires when the user has chosen something to play.
  Stream<void> get started => _started.stream;

  // Playback

  /// Starts with the song at [index], or with the first that can be played.
  /// Without the server only downloaded songs get into the queue.
  Future<void> playSongs(
    List<Song> songs, {
    int? index,
    required String source,
  }) async {
    if (songs.isEmpty) return;
    var start = index ?? 0;
    if (_source.isOffline) {
      if (index != null && !_isLocal(songs[index])) {
        _errors.add('Offline: "${songs[index].title}" is not downloaded.');
        return;
      }
      start = songs.take(start).where(_isLocal).length;
      songs = songs.where(_isLocal).toList();
      if (songs.isEmpty) {
        _errors.add('Offline: none of these songs is downloaded.');
        return;
      }
    }
    _queue.load(songs, index: start, source: source);
    _failures = 0;
    _started.add(null);
    await _openCurrent();
  }

  /// Turns shuffle on and starts with a random song.
  Future<void> playShuffled(List<Song> songs, {required String source}) async {
    if (_source.isOffline && songs.any(_isLocal)) {
      songs = songs.where(_isLocal).toList();
    }
    if (songs.isEmpty) return;
    _queue.setShuffle(true);
    await playSongs(
      songs,
      index: _clock().microsecondsSinceEpoch % songs.length,
      source: source,
    );
  }

  Future<void> togglePlay() => _playing ? pause() : play();

  Future<void> play() async {
    if (current == null) return;
    if (!_opened) return _openCurrent(at: _position.value);
    _playing = true;
    notifyListeners();
    await _engine.play();
  }

  Future<void> pause() async {
    _playing = false;
    notifyListeners();
    await _engine.pause();
    _savePosition();
  }

  Future<void> next() async {
    if (current == null) return;
    if (_queue.moveNext(skip: true) == null) return _finish();
    _failures = 0;
    await _openCurrent();
  }

  /// Restarts the song, or goes to the one before it during the first seconds.
  Future<void> previous() async {
    if (current == null) return;
    if (_position.value >= _restartAfter || _queue.movePrevious() == null) {
      return seek(Duration.zero);
    }
    _failures = 0;
    await _openCurrent();
  }

  Future<void> seek(Duration position) async {
    final song = current;
    if (song == null) return;
    final target = position < Duration.zero ? Duration.zero : position;
    _tracker?.onSeek();
    _position.value = target;
    if (!_opened) {
      _savePosition();
    } else if (_transcodedTo != null && _source.canSeekTranscoded) {
      // A stream that is converted on the fly cannot be seeked, so it is
      // requested again from there. The server takes whole seconds.
      final wasPlaying = _playing;
      await _open(
        song,
        transcodeTo: _transcodedTo,
        offset: Duration(seconds: target.inSeconds),
      );
      if (!wasPlaying) await pause();
    } else {
      await _engine.seek(target - _offset);
    }
  }

  Future<void> retry() => _opened ? _engine.retry() : play();

  Future<void> setVolume(double volume) async {
    _volume = volume.clamp(0, 1);
    _muted = false;
    notifyListeners();
    await _engine.setVolume(_volume);
  }

  Future<void> toggleMute() async {
    _muted = !_muted;
    notifyListeners();
    await _engine.setVolume(_muted ? 0 : _volume);
  }

  Future<void> setReplayGain(ReplayGainMode mode) =>
      _engine.setReplayGain(mode);

  /// Applies from the next track on.
  Future<void> setQuality(Quality quality) async {
    _quality = quality;
    if (_opened) await _engine.setNext(_prepareNext());
  }

  /// Replaces the stream of the next song by its file, if it was downloaded
  /// in the meantime.
  void preferLocalNext() {
    final next = _queue.peekNext();
    if (_opened && next != null && _isLocal(next.song)) {
      unawaited(_engine.setNext(_prepareNext()));
    }
  }

  // Queue

  void toggleShuffle() => _changeQueue(() => _queue.setShuffle(!shuffle));

  void cycleRepeat() => _changeQueue(
    () => _queue.repeat =
        RepeatMode.values[(repeat.index + 1) % RepeatMode.values.length],
  );

  void playNext(List<Song> songs) => _addToQueue(songs, _queue.playNext);

  void addToQueue(List<Song> songs) => _addToQueue(songs, _queue.add);

  void removeFromQueue(int uid) => _changeQueue(() => _queue.remove(uid));

  void moveManual(int from, int to) =>
      _changeQueue(() => _queue.moveManual(from, to));

  void moveUpcoming(int from, int to) =>
      _changeQueue(() => _queue.moveUpcoming(from, to));

  Future<void> jumpTo(int uid) async {
    if (_queue.jumpTo(uid) == null) return;
    _failures = 0;
    await _openCurrent();
  }

  /// Stops and forgets everything, on disk too.
  Future<void> reset() async {
    _opened = false;
    _playing = false;
    _waiting = false;
    _tracker = null;
    _queue.clear();
    _position.value = Duration.zero;
    if (!_disposed) notifyListeners();
    await _engine.stop();
    await _queueFile.delete();
    await _positionFile.delete();
  }

  /// Writes the position down, for example before the app quits.
  Future<void> savePosition() => _savePosition();

  @override
  void dispose() {
    _disposed = true;
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    unawaited(_errors.close());
    unawaited(_started.close());
    _position.dispose();
    super.dispose();
  }

  // Inside

  bool _isLocal(Song song) => _source.localUrl(song.id) != null;

  /// The kbps to convert [song] to, or null to play it as it is.
  int? _limit(Song song) =>
      !_isLocal(song) && SubsonicClient.needsTranscoding(song, _quality)
      ? _quality.bitRate
      : null;

  void _addToQueue(List<Song> songs, void Function(List<Song>) add) {
    if (songs.isEmpty) return;
    if (current != null) return _changeQueue(() => add(songs));
    // Nothing plays, so the first of them becomes the current song.
    add(songs);
    _queue.moveNext();
    _changeQueue(() {});
  }

  void _changeQueue(void Function() change) {
    change();
    _saveQueue();
    notifyListeners();
    unawaited(_syncNext());
  }

  Future<void> _openCurrent({Duration at = Duration.zero}) async {
    final song = current!;
    _retried = false;
    _saveQueue();
    await _open(song, transcodeTo: _limit(song), offset: at);
  }

  /// Starts [song], [offset] into it, from its file or from the server.
  Future<void> _open(
    Song song, {
    required int? transcodeTo,
    Duration offset = Duration.zero,
  }) async {
    final cut = transcodeTo != null && _source.canSeekTranscoded;
    final start = cut ? Duration(seconds: offset.inSeconds) : offset;
    _tracker?.onSeek();
    // A seek and a second try belong to the same listen.
    if (!_opened || !identical(_trackedItem, currentItem)) _startListen();
    _opened = true;
    _playing = true;
    _transcodedTo = transcodeTo;
    _offset = cut ? start : Duration.zero;
    _position.value = start;
    notifyListeners();
    final track = _track(
      song,
      transcodeTo: transcodeTo,
      urlOffset: _offset,
      start: cut ? Duration.zero : start,
    );
    _savePosition();
    unawaited(_showInSystem(song, track));
    await _engine.open(track, next: _prepareNext());
  }

  void _startListen() {
    final item = currentItem;
    if (item == null) return;
    _trackedItem = item;
    _tracker = ListenTracker(item.song.duration, _clock());
    _announced = false;
  }

  EngineTrack _track(
    Song song, {
    required int? transcodeTo,
    Duration urlOffset = Duration.zero,
    Duration start = Duration.zero,
  }) => EngineTrack(
    (transcodeTo == null ? _source.localUrl(song.id) : null) ??
        _source.streamUrl(song.id, transcodeTo: transcodeTo, offset: urlOffset),
    title: song.title,
    artist: song.artist,
    album: song.album,
    start: start,
  );

  EngineTrack? _prepareNext() {
    final next = _queue.peekNext();
    _nextUid = next?.uid;
    if (next == null) return null;
    _nextTranscodedTo = _limit(next.song);
    return _track(next.song, transcodeTo: _nextTranscodedTo);
  }

  /// Gives the engine the right next song after the queue has changed.
  Future<void> _syncNext() async {
    if (!_opened || _queue.peekNext()?.uid == _nextUid) return;
    await _engine.setNext(_prepareNext());
  }

  void _onEvent(EngineEvent event) {
    if (!_opened) return;
    switch (event) {
      case EngineEvent.advanced:
        if (_queue.moveNext() == null) return;
        _retried = false;
        _transcodedTo = _nextTranscodedTo;
        _offset = Duration.zero;
        _position.value = Duration.zero;
        _startListen();
        final song = current!;
        unawaited(
          _showInSystem(song, _track(song, transcodeTo: _transcodedTo)),
        );
        _saveQueue();
        _savePosition();
        notifyListeners();
        unawaited(_engine.setNext(_prepareNext()));
      case EngineEvent.finished:
        unawaited(_finish());
      case EngineEvent.failed:
        unawaited(_recover());
    }
  }

  /// The song did not play. Lets the server convert it, once, then moves on.
  /// Three in a row mean that something else is wrong.
  Future<void> _recover() async {
    final song = current!;
    if (!_retried && _transcodedTo == null) {
      _retried = true;
      return _open(
        song,
        transcodeTo: _fallbackBitRate,
        offset: _position.value,
      );
    }
    _failures++;
    if (_failures >= _maxFailures) {
      _errors.add('Several songs in a row cannot be played. Playback stopped.');
      return _finish();
    }
    _errors.add('Cannot play "${song.title}".');
    if (_queue.moveNext(skip: true) == null) return _finish();
    await _openCurrent();
  }

  Future<void> _finish() async {
    _opened = false;
    _playing = false;
    _tracker = null;
    _trackedItem = null;
    _position.value = Duration.zero;
    notifyListeners();
    await _engine.stop();
    await _savePosition();
  }

  void _onPosition(Duration enginePosition) {
    final song = current;
    if (!_opened || song == null) return;
    // mpv reports zero while it opens a stream from the middle.
    if (enginePosition == Duration.zero && _position.value > Duration.zero) {
      return;
    }
    final position = enginePosition + _offset;
    _position.value = position;
    if (enginePosition > Duration.zero) _failures = 0;
    final tracker = _tracker;
    if (_playing && tracker != null) {
      if (!_announced && enginePosition > Duration.zero) {
        _announced = true;
        unawaited(_scrobbler.nowPlaying(song.id));
      }
      if (tracker.update(position)) {
        unawaited(_scrobbler.listened(song.id, tracker.startedAt));
      }
    }
    if ((position.inSeconds - _savedSecond).abs() >= 5) _savePosition();
  }

  /// Shows the song in the system's own player. The cover goes along when it
  /// is at hand: macOS draws and keeps a large copy each time it changes, even
  /// from the same cover to none and back.
  Future<void> _showInSystem(Song song, EngineTrack track) async {
    final loading = _source.coverPath(song);
    var cover = await loading.timeout(_coverPatience, onTimeout: () => null);
    if (_disposed || current?.id != song.id) return;
    await _engine.showInSystem(track, coverPath: cover);
    if (cover != null) return;
    cover = await loading;
    if (cover == null || _disposed || current?.id != song.id) return;
    await _engine.showInSystem(track, coverPath: cover);
  }

  void _saveQueue() => unawaited(_queueFile.write(_queue.toJson()));

  Future<void> _savePosition() {
    _savedSecond = _position.value.inSeconds;
    return _positionFile.write({
      'milliseconds': _position.value.inMilliseconds,
    });
  }

  void _restore() {
    final saved = _queueFile.read();
    if (saved.isEmpty) return;
    _queue.restore(saved);
    final milliseconds = _positionFile.read()['milliseconds'];
    if (current != null && milliseconds is int) {
      _position.value = Duration(milliseconds: milliseconds);
    }
  }
}
