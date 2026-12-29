/// Decides when a song counts as listened to: after half of it or four
/// minutes of actual sound, whichever comes first. Seeking adds nothing.
class ListenTracker {
  ListenTracker(Duration length, this.startedAt)
    : _needed = length > Duration.zero && length < _limit * 2
          ? length ~/ 2
          : _limit;

  static const _limit = Duration(minutes: 4);

  /// Positions arrive several times a second. A larger step is a seek.
  static const _maxStep = Duration(seconds: 2);

  final DateTime startedAt;
  final Duration _needed;
  Duration _heard = Duration.zero;
  Duration? _last;
  bool _counted = false;

  Duration get heard => _heard;

  /// Takes the next position while the song plays. Returns true once.
  bool update(Duration position) {
    final step = position - (_last ?? position);
    _last = position;
    if (step > Duration.zero && step <= _maxStep) _heard += step;
    if (_counted || _heard < _needed) return false;
    return _counted = true;
  }

  /// The position is about to jump.
  void onSeek() => _last = null;
}
