import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:navify/api/api_error.dart';
import 'package:navify/api/models.dart';
import 'package:navify/api/server_config.dart';
import 'package:navify/api/subsonic_client.dart';

void main() {
  late List<http.Request> requests;

  http.Response ok(Json body) => http.Response.bytes(
    utf8.encode(
      jsonEncode({
        'subsonic-response': {'status': 'ok', ...body},
      }),
    ),
    200,
  );
  http.Response failed(int code, [String message = 'No']) => http.Response(
    jsonEncode({
      'subsonic-response': {
        'status': 'failed',
        'error': {'code': code, 'message': message},
      },
    }),
    200,
  );

  SubsonicClient client(
    FutureOr<http.Response> Function(http.Request) handle, {
    String url = 'https://music.example.com',
  }) {
    requests = [];
    return SubsonicClient(
      ServerConfig(url: Uri.parse(url), username: 'me', password: 'p&ss wörd'),
      httpClient: MockClient((request) async {
        requests.add(request);
        return handle(request);
      }),
    );
  }

  Matcher fails(ApiErrorKind kind) =>
      throwsA(isA<ApiError>().having((e) => e.kind, 'kind', kind));

  test('signs in with a fresh salt and never sends the password', () async {
    final api = client((_) => ok({}));
    await api.ping();
    await api.ping();
    final query = requests.first.url.queryParameters;
    expect(query['t'], '${md5.convert(utf8.encode('p&ss wörd${query['s']}'))}');
    expect(query, containsPair('u', 'me'));
    expect(query, containsPair('v', '1.16.1'));
    expect(query, containsPair('c', 'Navify'));
    expect(query, containsPair('f', 'json'));
    expect(query.containsKey('p'), isFalse);
    expect(requests.last.url.queryParameters['s'], isNot(query['s']));
    expect(requests.first.headers['user-agent'], 'Navify');
  });

  test('keeps the port and the path of the server', () async {
    final api = client((_) => ok({}), url: 'https://example.com:8443/music');
    await api.ping();
    expect(
      '${requests.single.url}',
      startsWith('https://example.com:8443/music/rest/ping?'),
    );
  });

  group('errors', () {
    test('in a response with HTTP code 200 are found, and a wrong password '
        'is not tried again', () async {
      final api = client((_) => failed(40));
      await expectLater(api.ping(), fails(ApiErrorKind.badCredentials));
      expect(requests, hasLength(1));
    });

    test('are told apart', () async {
      Future<void> check(
        FutureOr<http.Response> Function(http.Request) handle,
        ApiErrorKind kind,
      ) => expectLater(client(handle).ping(), fails(kind));
      await check((_) => failed(50), ApiErrorKind.forbidden);
      await check((_) => failed(70), ApiErrorKind.notFound);
      await check((_) => failed(0), ApiErrorKind.server);
      await check((_) => http.Response('oops', 502), ApiErrorKind.server);
      await check(
        (_) => http.Response('<html>hi</html>', 200),
        ApiErrorKind.notNavidrome,
      );
      await check((_) => http.Response('{}', 200), ApiErrorKind.notNavidrome);
      await check((_) => http.Response('', 404), ApiErrorKind.notNavidrome);
      await check(
        (_) => throw const HandshakeException('bad'),
        ApiErrorKind.certificate,
      );
      await check(
        (request) => throw http.ClientException('no route', request.url),
        ApiErrorKind.unreachable,
      );
    });

    test('say when the server has no HTTPS', () async {
      // Navidrome answers in plain text.
      final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(server.close);
      server.listen((socket) {
        socket.write('HTTP/1.0 400 Bad Request\r\n\r\n');
        socket.listen((_) {}, onError: (_) {}, onDone: socket.destroy);
      });
      final api = SubsonicClient(
        ServerConfig(
          url: Uri.parse('https://localhost:${server.port}'),
          username: 'user',
          password: 'secret',
        ),
      );
      await expectLater(api.ping(), fails(ApiErrorKind.noHttps));
    });

    test('never show the token', () async {
      final api = client(
        (request) => throw http.ClientException('no route', request.url),
      );
      final error = await api.ping().then<Object?>(
        (_) => null,
        onError: (Object e) => e,
      );
      expect('$error', isNot(contains('t=')));
    });
  });

  test('extensions stay off until the server has them', () async {
    final old = client((r) => r.url.path.endsWith('ping') ? ok({}) : failed(0));
    await old.connect();
    expect(old.canSeekTranscoded, isFalse);
    expect(await old.lyrics('1'), isNull);

    final modern = client(
      (_) => ok({
        'openSubsonicExtensions': [
          {
            'name': 'transcodeOffset',
            'versions': [1],
          },
          {
            'name': 'formPost',
            'versions': [1],
          },
        ],
      }),
    );
    await modern.connect();
    expect(modern.canSeekTranscoded, isTrue);
    await modern.replacePlaylistSongs('p', ['a', 'b&c']);
    expect(requests.last.method, 'POST');
    expect(requests.last.url.query, isEmpty);
    expect(requests.last.body, contains('songId=a&songId=b%26c'));
  });

  test('all albums are loaded page by page', () async {
    final api = client((request) {
      final offset = int.parse(request.url.queryParameters['offset']!);
      return ok({
        'albumList2': {
          'album': [
            for (var i = offset; i < 1234 && i < offset + 500; i++)
              {'id': '$i', 'name': 'Album $i'},
          ],
        },
      });
    });
    expect(await api.allAlbums(), hasLength(1234));
    expect(requests, hasLength(3));
  });

  test('a library without artists is empty, not broken', () async {
    expect(await client((_) => failed(70)).artists(), isEmpty);
  });

  test('missing and unknown fields do not matter', () async {
    final api = client(
      (_) => ok({
        'album': {
          'id': 12,
          'mystery': {'a': 1},
          'song': [
            {'id': 34},
          ],
        },
      }),
    );
    final album = await api.album('12');
    expect(album.id, '12');
    expect(album.songs.single.id, '34');
    expect(album.songs.single.title, 'Unknown title');
    expect(await client((_) => ok({})).playlists(), isEmpty);
    expect((await client((_) => ok({})).search('x')).isEmpty, isTrue);
  });

  test('a stream asks for the original or for a conversion', () {
    final api = client((_) => ok({}));
    final raw = api.streamUrl('1').queryParameters;
    expect(raw['format'], 'raw');
    expect(raw.containsKey('timeOffset'), isFalse);
    final converted = api
        .streamUrl('1', transcodeTo: 192, offset: const Duration(seconds: 9))
        .queryParameters;
    expect(converted['maxBitRate'], '192');
    expect(converted['timeOffset'], '9');
  });

  test('a cover that is an error is not an image', () async {
    final api = client((_) => failed(70));
    await expectLater(api.coverArt('x', size: 1), fails(ApiErrorKind.notFound));
  });

  test(
    'the picture a server sends while there is no cover is not one',
    () async {
      final api = client(
        (_) => http.Response.bytes(
          [1, 2, 3],
          200,
          headers: {'content-type': 'image/webp', 'cache-control': 'no-store'},
        ),
      );
      await expectLater(
        api.coverArt('x', size: 1),
        fails(ApiErrorKind.notFound),
      );
    },
  );

  group('downloads', () {
    late File target;
    setUp(() {
      final dir = Directory.systemTemp.createTempSync('navify');
      addTearDown(() => dir.deleteSync(recursive: true));
      target = File('${dir.path}/song');
    });

    test('write the untouched file', () async {
      final api = client(
        (_) => http.Response.bytes(
          [1, 2, 3],
          200,
          headers: {'content-type': 'audio/flac'},
        ),
      );
      await api.download('x', target);
      expect(target.readAsBytesSync(), [1, 2, 3]);
      expect(requests.single.url.queryParameters['format'], 'raw');
    });

    test('do not take an error for sound', () async {
      final api = client(
        (_) => http.Response(
          failed(70).body,
          200,
          headers: {'content-type': 'application/json'},
        ),
      );
      await expectLater(
        api.download('x', target),
        fails(ApiErrorKind.notFound),
      );
      expect(target.existsSync(), isFalse);
    });

    test('tell a full disk from a lost network', () async {
      final api = client(
        (_) => http.Response.bytes(
          [1],
          200,
          headers: {'content-type': 'audio/flac'},
        ),
      );
      await expectLater(
        api.download('x', File('${target.path}/no/such/folder')),
        throwsA(isA<FileSystemException>()),
      );
    });
  });

  group("Navidrome's own API", () {
    http.Response handle(http.Request request, {required String good}) {
      if (request.url.path == '/auth/login') {
        final logins = requests.where((r) => r.url.path == '/auth/login');
        return http.Response('{"token":"t${logins.length}"}', 200);
      }
      return request.headers['x-nd-authorization'] == 'Bearer $good'
          ? http.Response('{}', 200)
          : http.Response('{}', 401);
    }

    test('signs in once and sends the cover', () async {
      final api = client((request) => handle(request, good: 't1'));
      await api.setPlaylistCover('p', Uint8List.fromList([1, 2, 3]));
      await api.removePlaylistCover('p');
      expect(requests.map((r) => '${r.method} ${r.url}'), [
        'POST https://music.example.com/auth/login',
        'POST https://music.example.com/api/playlist/p/image',
        'DELETE https://music.example.com/api/playlist/p/image',
      ]);
      expect(jsonDecode(requests.first.body), {
        'username': 'me',
        'password': 'p&ss wörd',
      });
      expect(
        requests[1].headers['content-type'],
        startsWith('multipart/form-data'),
      );
    });

    test('signs in again when the session has run out, but once', () async {
      final api = client((request) => handle(request, good: 't2'));
      await api.removePlaylistCover('p');
      expect(requests, hasLength(4));

      final never = client((request) => handle(request, good: 'none'));
      // Not badCredentials, which would sign the user out of the app.
      await expectLater(
        never.removePlaylistCover('p'),
        fails(ApiErrorKind.forbidden),
      );
      expect(requests, hasLength(4));
    });

    test('says when the server is too old', () async {
      final api = client(
        (request) => request.url.path == '/auth/login'
            ? http.Response('{"token":"t"}', 200)
            : http.Response('404', 404),
      );
      await expectLater(
        api.removePlaylistCover('p'),
        fails(ApiErrorKind.unsupported),
      );
    });
  });

  test('sends long playlists in parts, or not at all', () async {
    final api = client(
      (_) => ok({
        'playlist': {'id': 'p'},
      }),
    );
    final ids = [for (var i = 0; i < 12000; i++) '$i'];
    await api.createPlaylist('Long', songIds: ids);
    expect(requests.map((r) => r.url.pathSegments.last), [
      'createPlaylist',
      'updatePlaylist',
      'updatePlaylist',
    ]);
    final added = requests.last.url.queryParametersAll['songIdToAdd']!;
    expect(added.first, '10000');
    expect(added, hasLength(2000));

    requests.clear();
    await expectLater(
      api.replacePlaylistSongs('p', ids),
      fails(ApiErrorKind.tooLong),
    );
    expect(requests, isEmpty);
  });

  test('playlists know who may edit them', () {
    Playlist playlist(String owner, {bool readOnly = false}) =>
        Playlist.fromJson({'id': '1', 'owner': owner, 'readonly': readOnly});
    expect(playlist('me').isEditableBy('Me'), isTrue);
    expect(playlist('me', readOnly: true).isEditableBy('me'), isFalse);
    expect(playlist('me', readOnly: true).isSmartFor('me'), isTrue);
    expect(playlist('other').isEditableBy('me'), isFalse);
    expect(playlist('other', readOnly: true).isSmartFor('me'), isFalse);
  });

  test('lyrics prefer the synced version and apply its offset', () {
    final lyrics = Lyrics.fromJson({
      'structuredLyrics': [
        {
          'synced': false,
          'line': [
            {'value': 'plain'},
          ],
        },
        {
          'synced': true,
          'offset': 100,
          'line': [
            {'start': 1000, 'value': 'one'},
            {'start': 2000, 'value': 'two'},
          ],
        },
      ],
    })!;
    expect(lyrics.synced, isTrue);
    expect(lyrics.lineAt(const Duration(milliseconds: 800)), -1);
    expect(lyrics.lineAt(const Duration(milliseconds: 900)), 0);
    expect(lyrics.lineAt(const Duration(seconds: 5)), 1);
    expect(Lyrics.fromJson({}), isNull);
  });

  test('server addresses are cleaned up', () {
    void check(String input, String? expected) =>
        expect(normalizeServerUrl(input)?.toString(), expected, reason: input);
    check('music.example.com', 'https://music.example.com');
    check('  https://music.example.com///  ', 'https://music.example.com');
    check('https://example.com//music/', 'https://example.com/music');
    check('example.com:4533', 'https://example.com:4533');
    check('http://192.168.1.5:4533/', 'http://192.168.1.5:4533');
    check('https://example.com/music?x=1#y', 'https://example.com/music');
    check('', null);
    check('ftp://example.com', null);
    check('https://', null);
  });
}
