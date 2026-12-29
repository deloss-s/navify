import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:navify/player/mpv_player_engine.dart';
import 'package:navify/player/player_engine.dart';

import '../../tool/flac.dart';
import '../support/audio_server.dart';
import '../support/signal.dart';

/// mpv has its own TLS settings, separate from those of Dart and the system.
void main() {
  final track = encodeFlac(sine(const Duration(seconds: 3)));

  // Shared by all engines: FFmpeg reports to only one of those running.
  final log = StringBuffer();

  /// Returns whether sound came out.
  Future<bool> play(String certificate, {String? trusted}) async {
    final server = await AudioServer.start({
      'a.flac': track,
    }, certificate: certificate);
    final engine = await MpvPlayerEngine.create();
    final logs = engine.player.stream.log.listen(log.writeln);
    await engine.player.setRawProperty('ao', 'null');
    if (trusted != null) {
      await engine.player.setTlsExtraCaFile(
        File('test/support/tls/$trusted.pem').absolute.path,
      );
    }
    final started = engine.position
        .firstWhere((position) => position > Duration.zero)
        .then((_) => true)
        .timeout(const Duration(seconds: 2), onTimeout: () => false);
    await engine.open(EngineTrack(server.url('a.flac')));
    final played = await started;
    await logs.cancel();
    await engine.dispose();
    await server.close();
    // A refused handshake must not reach the HTTP layer, where the token is.
    if (!played) expect(server.userAgents, isEmpty);
    return played;
  }

  late bool unknown, wrongHost, expired, valid;

  // Each case waits for sound that must not come, so they wait together.
  setUpAll(() async {
    [unknown, wrongHost, expired, valid] = await Future.wait([
      play('localhost'),
      play('wrong_host', trusted: 'wrong_host'),
      play('expired', trusted: 'expired'),
      play('localhost', trusted: 'localhost'),
    ]);
  });

  test('a certificate from an unknown authority does not play', () {
    expect(unknown, isFalse);
  });

  test('a certificate for another host does not play', () {
    expect(wrongHost, isFalse);
  });

  test('an expired certificate does not play', () {
    expect(expired, isFalse);
  });

  // Without this one the tests above would also pass on a broken engine.
  test('a valid certificate plays', () {
    expect(valid, isTrue);
  });

  test('the log names the reason and hides the token', () {
    expect('$log', contains('certificate verify failed'));
    expect('$log', isNot(contains('secret-token')));
  });
}
