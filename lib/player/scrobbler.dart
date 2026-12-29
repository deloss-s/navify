import '../api/api_error.dart';
import '../api/models.dart';
import '../data/json_file.dart';

typedef SendScrobble = Future<void> Function(
  String id, {
  required bool submission,
  DateTime? time,
});

/// Reports listens to the server. Those that cannot be sent wait on disk and
/// go out later with their original time.
class Scrobbler {
  Scrobbler(this._send, this._file) {
    _waiting = [
      for (final entry in listOf(_file.read()['waiting'], (json) => json))
        if (entry case {'id': final String id, 'time': final int time})
          (id, DateTime.fromMillisecondsSinceEpoch(time)),
    ];
  }

  final SendScrobble _send;
  final JsonFile _file;
  late final List<(String, DateTime)> _waiting;
  Future<void>? _flushing;

  int get waiting => _waiting.length;

  /// Tells the server what is playing now. Not worth a second try.
  Future<void> nowPlaying(String id) async {
    try {
      await _send(id, submission: false);
    } on ApiError {
      // The listen itself is what counts.
    }
  }

  Future<void> listened(String id, DateTime time) async {
    _waiting.add((id, time));
    await _save();
    await flush();
  }

  /// Sends everything that waits, oldest first.
  Future<void> flush() =>
      _flushing ??= _flush().whenComplete(() => _flushing = null);

  /// Forgets what waits, on disk too.
  Future<void> clear() async {
    _waiting.clear();
    await _file.delete();
  }

  Future<void> _flush() async {
    while (_waiting.isNotEmpty) {
      final entry = _waiting.first;
      try {
        await _send(entry.$1, submission: true, time: entry.$2);
      } on ApiError catch (error) {
        // A song that is gone would block the rest forever.
        if (error.kind != ApiErrorKind.notFound) return;
      }
      _waiting.remove(entry);
      await _save();
    }
  }

  Future<void> _save() => _file.write({
    'waiting': [
      for (final (id, time) in _waiting)
        {'id': id, 'time': time.millisecondsSinceEpoch},
    ],
  });
}
