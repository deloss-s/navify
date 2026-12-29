import 'package:flutter_test/flutter_test.dart';
import 'package:navify/player/listen_tracker.dart';

void main() {
  /// Plays from one second to another and returns when the listen counted.
  int? play(ListenTracker tracker, int from, int to) {
    int? counted;
    for (var ms = from * 1000; ms <= to * 1000; ms += 250) {
      if (tracker.update(Duration(milliseconds: ms))) {
        expect(counted, isNull, reason: 'counted twice');
        counted = ms ~/ 1000;
      }
    }
    return counted;
  }

  ListenTracker track(int seconds) =>
      ListenTracker(Duration(seconds: seconds), DateTime(2026));

  test('counts at half of a short song', () {
    expect(play(track(200), 0, 200), 100);
  });

  test('counts after four minutes of a long one', () {
    expect(play(track(3600), 0, 3600), 240);
  });

  test('without a known length takes four minutes', () {
    expect(play(track(0), 0, 600), 240);
  });

  test('seeking forward adds nothing', () {
    final tracker = track(200);
    expect(play(tracker, 0, 10), isNull);
    tracker.onSeek();
    expect(play(tracker, 150, 200), isNull);
    expect(tracker.heard, const Duration(seconds: 60));
  });

  test('a jump nobody announced adds nothing either', () {
    final tracker = track(200);
    play(tracker, 0, 10);
    play(tracker, 180, 190);
    expect(tracker.heard, const Duration(seconds: 20));
  });

  test('hearing the same part twice counts', () {
    final tracker = track(200);
    expect(play(tracker, 0, 60), isNull);
    tracker.onSeek();
    expect(play(tracker, 0, 60), 40);
  });
}
