import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:navify/api/api_error.dart';
import 'package:navify/data/json_file.dart';
import 'package:navify/player/scrobbler.dart';

void main() {
  late Directory dir;
  late List<String> sent;
  ApiErrorKind? failure;

  Scrobbler create() => Scrobbler((id, {required submission, time}) async {
    if (failure != null) throw ApiError(failure!);
    sent.add('$id $submission ${time?.millisecondsSinceEpoch}');
  }, JsonFile(File('${dir.path}/s.json')));

  final time = DateTime.fromMillisecondsSinceEpoch(1000);

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('navify');
    sent = [];
    failure = null;
  });
  tearDown(() => dir.delete(recursive: true));

  test('sends what is playing and the listen', () async {
    final scrobbler = create();
    await scrobbler.nowPlaying('a');
    await scrobbler.listened('a', time);
    expect(sent, ['a false null', 'a true 1000']);
  });

  test('keeps listens without a network and sends them after a restart, '
      'once and with the original time', () async {
    failure = ApiErrorKind.unreachable;
    final offline = create();
    await offline.listened('a', time);
    await offline.listened('b', time);
    expect(offline.waiting, 2);

    failure = null;
    final online = create();
    await Future.wait([online.flush(), online.flush()]);
    expect(sent, ['a true 1000', 'b true 1000']);
    expect(create().waiting, 0);
  });

  test('a deleted song does not block the others', () async {
    failure = ApiErrorKind.notFound;
    final scrobbler = create();
    await scrobbler.listened('gone', time);
    expect(scrobbler.waiting, 0);
  });
}
