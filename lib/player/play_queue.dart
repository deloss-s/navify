import 'dart:math';

import '../api/models.dart';

enum RepeatMode { off, all, one }

/// A song in the queue. The same song may be there more than once.
class QueueItem {
  const QueueItem(this.uid, this.song);

  final int uid;
  final Song song;
}

/// What plays now and next. Knows nothing about sound.
///
/// Songs come from two places: the [source] the user started, such as an
/// album, and the [manual] list of songs added by hand, which play first.
class PlayQueue {
  PlayQueue({Random? random}) : _random = random ?? Random();

  final Random _random;
  int _nextUid = 0;

  /// The songs of the source, in its own order and in playing order.
  List<QueueItem> _original = [];
  List<QueueItem> _order = [];

  /// The position in [_order]. Stays put while manual songs play.
  int _index = -1;
  QueueItem? _manualCurrent;
  final List<QueueItem> _manual = [];

  String source = '';
  RepeatMode repeat = RepeatMode.off;
  bool _shuffle = false;

  bool get shuffle => _shuffle;
  List<QueueItem> get manual => List.unmodifiable(_manual);
  List<QueueItem> get upcoming => List.unmodifiable(_order.skip(_index + 1));

  QueueItem? get current =>
      _manualCurrent ??
      (_index >= 0 && _index < _order.length ? _order[_index] : null);

  /// Replaces the source and starts at [index]. Songs added by hand stay.
  void load(List<Song> songs, {int index = 0, String source = ''}) {
    this.source = source;
    _original = [for (final song in songs) QueueItem(_nextUid++, song)];
    _manualCurrent = null;
    if (_original.isEmpty) {
      _order = [];
      _index = -1;
    } else if (_shuffle) {
      _shuffleAround(_original[index]);
    } else {
      _order = [..._original];
      _index = index;
    }
  }

  void clear() {
    _original = [];
    _order = [];
    _manual.clear();
    _manualCurrent = null;
    _index = -1;
    source = '';
  }

  /// Never changes what is playing.
  void setShuffle(bool value) {
    if (value == _shuffle) return;
    _shuffle = value;
    if (_index < 0) return;
    final here = _order[_index];
    if (value) {
      _shuffleAround(here);
    } else {
      _order = [..._original];
      _index = _order.indexOf(here);
    }
  }

  /// What follows the current song by itself. Null at the end.
  QueueItem? peekNext() {
    if (repeat == RepeatMode.one && current != null) return current;
    return _following();
  }

  /// Moves on and returns the new current song, or null at the end, where the
  /// queue stays as it is. [skip] leaves a repeated song.
  QueueItem? moveNext({bool skip = false}) {
    if (!skip && repeat == RepeatMode.one && current != null) return current;
    if (_manual.isNotEmpty) return _manualCurrent = _manual.removeAt(0);
    if (_order.isEmpty) return null;
    if (_index + 1 >= _order.length && repeat == RepeatMode.off) return null;
    _manualCurrent = null;
    _index = (_index + 1) % _order.length;
    return current;
  }

  /// Goes back and returns the new current song, or null at the beginning.
  QueueItem? movePrevious() {
    if (_manualCurrent != null && _index >= 0) {
      _manualCurrent = null;
      return current;
    }
    if (_order.isEmpty) return null;
    if (_index <= 0 && repeat != RepeatMode.all) return null;
    _index = _index <= 0 ? _order.length - 1 : _index - 1;
    return current;
  }

  /// Jumps to a song that is still to come. Those before it are skipped.
  QueueItem? jumpTo(int uid) {
    final manual = _manual.indexWhere((item) => item.uid == uid);
    if (manual >= 0) {
      _manualCurrent = _manual[manual];
      _manual.removeRange(0, manual + 1);
      return current;
    }
    final index = _order.indexWhere((item) => item.uid == uid);
    if (index < 0) return null;
    _manualCurrent = null;
    _index = index;
    return current;
  }

  void playNext(List<Song> songs) => _manual.insertAll(0, [
    for (final song in songs) QueueItem(_nextUid++, song),
  ]);

  void add(List<Song> songs) =>
      _manual.addAll([for (final song in songs) QueueItem(_nextUid++, song)]);

  /// Removes a song that is still to come.
  void remove(int uid) {
    _manual.removeWhere((item) => item.uid == uid);
    final index = _order.indexWhere((item) => item.uid == uid);
    if (index <= _index) return;
    _original.remove(_order.removeAt(index));
  }

  void moveManual(int from, int to) =>
      _manual.insert(to, _manual.removeAt(from));

  /// Moves within [upcoming].
  void moveUpcoming(int from, int to) {
    final start = _index + 1;
    _order.insert(start + to, _order.removeAt(start + from));
    if (!_shuffle) _original = [..._order];
  }

  Json toJson() => {
    'source': source,
    'songs': [for (final item in _original) item.song.toJson()],
    // Positions in "songs", so that shuffled queues do not store songs twice.
    'order': () {
      final positions = {
        for (final (i, item) in _original.indexed) item.uid: i,
      };
      return [for (final item in _order) positions[item.uid]];
    }(),
    'index': _index,
    'manual': [for (final item in _manual) item.song.toJson()],
    'manualCurrent': ?_manualCurrent?.song.toJson(),
    'shuffle': _shuffle,
    'repeat': repeat.name,
  };

  /// Restores what [toJson] saved. Damaged data leaves the queue empty.
  void restore(Json json) {
    try {
      final songs = listOf(json['songs'], Song.fromJson);
      final original = [for (final song in songs) QueueItem(_nextUid++, song)];
      final order = [
        for (final i in json['order'] as List? ?? const []) original[i as int],
      ];
      final index = json['index'] as int? ?? -1;
      if (order.length != original.length || index >= order.length) return;
      _original = original;
      _order = order;
      _index = index;
      _manual
        ..clear()
        ..addAll([
          for (final song in listOf(json['manual'], Song.fromJson))
            QueueItem(_nextUid++, song),
        ]);
      final manualCurrent = json['manualCurrent'];
      _manualCurrent = manualCurrent is Json
          ? QueueItem(_nextUid++, Song.fromJson(manualCurrent))
          : null;
      source = json['source'] as String? ?? '';
      _shuffle = json['shuffle'] == true;
      repeat = RepeatMode.values.asNameMap()[json['repeat']] ?? RepeatMode.off;
    } on Object {
      clear();
    }
  }

  QueueItem? _following() {
    if (_manual.isNotEmpty) return _manual.first;
    if (_order.isEmpty) return null;
    if (_index + 1 < _order.length) return _order[_index + 1];
    return repeat == RepeatMode.off ? null : _order.first;
  }

  void _shuffleAround(QueueItem first) {
    _order = [
      first,
      ...[
        for (final item in _original)
          if (!identical(item, first)) item,
      ]..shuffle(_random),
    ];
    _index = 0;
  }
}
