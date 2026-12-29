import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

/// Waits until the test server has scanned the generated music, then checks
/// what the app relies on. Exits with 1 when something is wrong.
Future<void> main() async {
  const base = 'http://localhost:14533/rest';

  Future<Map<String, dynamic>> call(
    String method, [
    Map<String, String> query = const {},
  ]) async {
    const salt = 'testsalt';
    final response = await http.get(
      Uri.parse('$base/$method').replace(
        queryParameters: {
          'u': 'admin',
          't': '${md5.convert(utf8.encode('navify-test$salt'))}',
          's': salt,
          'v': '1.16.1',
          'c': 'Navify',
          'f': 'json',
          ...query,
        },
      ),
    );
    final body = jsonDecode(utf8.decode(response.bodyBytes)) as Map;
    final result = body['subsonic-response'] as Map<String, dynamic>;
    if (result['status'] != 'ok') {
      throw StateError('$method: ${result['error']}');
    }
    return result;
  }

  final deadline = DateTime.now().add(const Duration(seconds: 60));
  while (true) {
    try {
      final server = await call('ping');
      final albums = await call('getAlbumList2', {'type': 'newest'});
      final found = (albums['albumList2']['album'] as List?)?.length ?? 0;
      final lists = await call('getPlaylists');
      final playlists = lists['playlists']['playlist'] as List? ?? [];
      if (found != 3) throw StateError('$found of 3 albums scanned');
      if (playlists.isEmpty) throw StateError('no smart playlist yet');
      // The server fills a smart playlist when it is opened, not before.
      final opened = await call('getPlaylist', {'id': playlists.first['id']});
      final smart = opened['playlist'];
      if (smart['songCount'] != 6 || smart['readonly'] != true) {
        throw StateError('unexpected smart playlist: ${jsonEncode(smart)}');
      }
      stdout
        ..writeln('Navidrome ${server['serverVersion']}: $found albums')
        ..writeln('Smart playlist: ${smart['name']}, 6 songs, read-only');
      return;
    } on Exception catch (error) {
      if (DateTime.now().isAfter(deadline)) _fail(error);
    } on StateError catch (error) {
      if (DateTime.now().isAfter(deadline)) _fail(error);
    }
    await Future<void>.delayed(const Duration(milliseconds: 500));
  }
}

Never _fail(Object error) {
  stderr.writeln('The test server is not ready: $error');
  exit(1);
}
