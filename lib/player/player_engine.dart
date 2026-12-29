import '../data/settings.dart' show ReplayGainMode;

/// One stream the engine can play, with what the system shows about it.
class EngineTrack {
  const EngineTrack(
    this.url, {
    this.title = '',
    this.artist = '',
    this.album = '',
    this.start = Duration.zero,
  });

  final Uri url;
  final String title;
  final String artist;
  final String album;

  /// Where to begin.
  final Duration start;

  /// Leaves out the URL: it carries the user's token.
  @override
  String toString() => 'EngineTrack($title)';
}

/// What happened to the track that was playing.
enum EngineEvent {
  /// It ended, and the next one took over without a gap.
  advanced,

  /// It ended, and there was nothing after it.
  finished,

  /// It could not be opened or decoded.
  failed,
}

/// A command from the system: media keys, headphones, Control Center. The
/// engine carries out play, pause and seek itself.
enum EngineCommand { next, previous }

/// The audio backend. The rest of the app knows nothing about mpv.
///
/// The engine only holds the current track and the one after it. The queue,
/// shuffle and repeat live above it.
abstract interface class PlayerEngine {
  Stream<EngineEvent> get events;
  Stream<EngineCommand> get commands;

  /// Whether the user wants sound, also while it waits for the network.
  Stream<bool> get playing;
  Stream<Duration> get position;

  /// Whether the sound stopped to wait for the network.
  Stream<bool> get waiting;

  /// Plays [track], followed without a gap by [next].
  Future<void> open(EngineTrack track, {EngineTrack? next});

  /// Replaces what follows the current track.
  Future<void> setNext(EngineTrack? next);
  Future<void> play();
  Future<void> pause();
  Future<void> stop();

  /// Tries a track that waits for the network again at once.
  Future<void> retry();
  Future<void> seek(Duration position);

  /// [volume] goes from 0 to 1.
  Future<void> setVolume(double volume);
  Future<void> setReplayGain(ReplayGainMode mode);

  /// Shows [track] in the system's media controls. [coverPath] is a local
  /// file, because a link to the server would give the token away.
  Future<void> showInSystem(EngineTrack track, {String? coverPath});
  Future<void> dispose();
}
