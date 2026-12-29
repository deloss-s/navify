import 'dart:convert';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:navify/api/models.dart';
import 'package:navify/player/play_queue.dart';

import '../support/fakes.dart';

void main() {
  late PlayQueue queue;
  setUp(() => queue = PlayQueue(random: Random(1)));

  String? now() => queue.current?.song.id;
  List<String> coming() => [
    for (final item in [...queue.manual, ...queue.upcoming]) item.song.id,
  ];
  List<String> playAll() {
    final played = [?now()];
    while (queue.moveNext() != null) {
      played.add(now()!);
    }
    return played;
  }

  test('starts in the middle and goes on to the end', () {
    queue.load(songs(4), index: 1);
    expect(playAll(), ['s1', 's2', 's3']);
    expect(now(), 's3', reason: 'the queue stays at its last song');
  });

  test('songs added by hand play first, then the source goes on', () {
    queue
      ..load(songs(3))
      ..add([song(10)])
      ..playNext([song(11), song(12)]);
    expect(playAll(), ['s0', 's11', 's12', 's10', 's1', 's2']);
  });

  test('a new source keeps the songs added by hand', () {
    queue
      ..load(songs(2))
      ..add([song(10)])
      ..load([song(5)]);
    expect(playAll(), ['s5', 's10']);
  });

  group('shuffle', () {
    test('keeps the current song and plays every other once', () {
      queue.load(songs(20), index: 7);
      queue.setShuffle(true);
      expect(now(), 's7');
      expect(coming(), isNot([for (var i = 8; i < 20; i++) 's$i']));
      expect(playAll().toSet(), hasLength(20));
    });

    test('turned off restores the original order around the current song', () {
      queue
        ..load(songs(10), index: 2)
        ..setShuffle(true)
        ..moveNext()
        ..moveNext();
      final current = queue.current!;
      queue.setShuffle(false);
      expect(queue.current, same(current));
      final n = int.parse(now()!.substring(1));
      expect(coming(), [for (var i = n + 1; i < 10; i++) 's$i']);
    });

    test('turned off does not interrupt a song added by hand', () {
      queue
        ..load(songs(5))
        ..setShuffle(true)
        ..add([song(10)])
        ..moveNext()
        ..setShuffle(false);
      expect(now(), 's10');
      expect(coming(), ['s1', 's2', 's3', 's4']);
    });
  });

  group('repeat', () {
    test('one repeats by itself, but Next leaves the song', () {
      queue
        ..load(songs(2))
        ..repeat = RepeatMode.one;
      expect(queue.peekNext(), same(queue.current));
      expect(queue.moveNext()?.song.id, 's0');
      expect(queue.moveNext(skip: true)?.song.id, 's1');
    });

    test('all starts over', () {
      queue
        ..load(songs(2), index: 1)
        ..repeat = RepeatMode.all;
      expect(queue.peekNext()?.song.id, 's0');
      expect(queue.moveNext()?.song.id, 's0');
      expect(queue.movePrevious()?.song.id, 's1');
    });
  });

  test('previous goes from a song added by hand back to the source', () {
    queue
      ..load(songs(3), index: 1)
      ..add([song(10)])
      ..moveNext();
    expect(queue.movePrevious()?.song.id, 's1');
    expect(queue.movePrevious()?.song.id, 's0');
    expect(queue.movePrevious(), isNull);
    expect(now(), 's0');
  });

  test('jumping skips the songs before', () {
    queue
      ..load(songs(5))
      ..add([song(10), song(11)]);
    queue.jumpTo(queue.manual[1].uid);
    expect(now(), 's11');
    expect(coming(), ['s1', 's2', 's3', 's4']);
    queue.jumpTo(queue.upcoming[2].uid);
    expect(now(), 's3');
  });

  test('songs can be moved and removed', () {
    queue
      ..load(songs(5))
      ..add([song(10), song(11)])
      ..moveManual(0, 1)
      ..moveUpcoming(0, 2);
    expect(coming(), ['s11', 's10', 's2', 's3', 's1', 's4']);
    queue
      ..remove(queue.manual.first.uid)
      ..remove(queue.upcoming.first.uid)
      ..remove(queue.current!.uid);
    expect(now(), 's0', reason: 'the current song cannot be removed');
    expect(coming(), ['s10', 's3', 's1', 's4']);
  });

  test('the same song twice counts as two entries', () {
    queue.load([song(1), song(1), song(2)]);
    queue.remove(queue.upcoming.first.uid);
    expect(playAll(), ['s1', 's2']);
  });

  test('survives a restart', () {
    queue
      ..load(songs(6), index: 2, source: 'Mix')
      ..setShuffle(true)
      ..moveNext()
      ..add([song(10), song(11)])
      ..moveNext()
      ..repeat = RepeatMode.all;
    final copy = PlayQueue()
      ..restore(jsonDecode(jsonEncode(queue.toJson())) as Json);
    List<String> ids(PlayQueue q) => [
      q.current!.song.id,
      for (final item in [...q.manual, ...q.upcoming]) item.song.id,
    ];
    expect(ids(copy), ids(queue));
    expect(copy.source, 'Mix');
    expect(copy.repeat, RepeatMode.all);
    copy.setShuffle(false);
    queue.setShuffle(false);
    expect(ids(copy), ids(queue));
  });

  test('damaged data gives an empty queue', () {
    for (final json in [
      <String, dynamic>{'songs': 5, 'order': 'x'},
      <String, dynamic>{
        'songs': [song(1).toJson()],
        'order': [7],
        'index': 0,
      },
    ]) {
      final broken = PlayQueue()..restore(json);
      expect(broken.current, isNull);
    }
  });
}
