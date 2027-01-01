import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:navify/api/models.dart';
import 'package:navify/api/server_config.dart';
import 'package:navify/platform/platform_services.dart';
import 'package:navify/state/app_services.dart';
import 'package:navify/state/session.dart';
import 'package:navify/ui/app.dart';

import 'fakes.dart';

class FakePlatform implements PlatformServices, SecretStore {
  FakePlatform(this.root, {this.isTouch = false, this.isTv = false});

  @override
  final bool isTouch;
  @override
  final bool isTv;
  @override
  final ValueNotifier<bool> mobileData = ValueNotifier(false);
  final networks = StreamController<void>.broadcast();
  final work = <(bool, String?)>[];
  @override
  Stream<void> get networkChanges => networks.stream;
  @override
  void updateWork({required bool playing, String? downloading}) =>
      work.add((playing, downloading));

  final Directory root;
  final values = <String, String>{};
  final commands = StreamController<MenuCommand>.broadcast(sync: true);
  bool locked = false;
  bool typing = false;

  @override
  Directory get dataDirectory => root;
  @override
  Directory get cacheDirectory => root;
  @override
  String? get extraAuthorities => null;
  @override
  String get version => '1.2.3';
  @override
  double get windowButtonsWidth => 84;
  @override
  bool get menuHandlesShortcuts => false;
  @override
  int get defaultCoverCacheMegabytes => 500;
  @override
  SecretStore get secrets => this;
  @override
  Stream<MenuCommand> get menuCommands => commands.stream;
  @override
  void updateMenu({required bool signedIn, required bool typing}) =>
      this.typing = typing;
  @override
  bool hasTray = false;
  bool closeToTray = false;
  @override
  void setCloseToTray(bool on) => closeToTray = on;
  @override
  void startWindowDrag() {}
  @override
  void titleBarDoubleClick() {}

  @override
  Future<String?> read(String key) async => values[key];
  @override
  Future<void> write(String key, String value) async {
    if (locked) throw const SecretStoreException('locked');
    values[key] = value;
  }

  @override
  Future<void> delete(String key) async => values.remove(key);
}

/// A server in memory that knows enough for the screens.
class FakeServer {
  bool down = false;

  /// The text of every song, without times.
  List<String> lyrics = const [];
  String password = 'secret';
  final calls = <(String, Map<String, List<String>>)>[];

  /// Requests to Navidrome's own API.
  final native = <http.Request>[];

  final songs = [
    for (var i = 0; i < 3; i++)
      {
        'id': 's$i',
        'title': 'Song $i',
        'artist': 'Artist',
        'artistId': 'ar',
        'album': 'Album',
        'albumId': 'al',
        'duration': 200,
        'track': i + 1,
      },
  ];
  late List<Map<String, Object?>> playlists = [
    {
      'id': 'mine',
      'name': 'Mine',
      'owner': 'me',
      'songCount': 3,
      'duration': 600,
      'entry': [...songs],
    },
    {
      'id': 'smart',
      'name': 'Clever',
      'owner': 'me',
      'readonly': true,
      'songCount': 3,
      'duration': 600,
      'entry': [...songs],
    },
  ];

  Json get _album => {
    'id': 'al',
    'name': 'Album',
    'artist': 'Artist',
    'artistId': 'ar',
    'songCount': 3,
    'duration': 600,
    'year': 1999,
  };

  Iterable<String> get methods => calls.map((call) => call.$1);

  Future<http.Response> handle(http.Request request) async {
    if (down) throw http.ClientException('no route');
    final path = request.url.path;
    if (path == '/auth/login') return http.Response('{"token":"jwt"}', 200);
    if (path.startsWith('/api/')) {
      native.add(request);
      return http.Response('{"status":"ok"}', 200);
    }
    final method = request.url.pathSegments.last.replaceAll('.view', '');
    final parameters = {
      ...request.url.queryParametersAll,
      if (request.body.isNotEmpty)
        ...Uri(query: request.body).queryParametersAll,
    };
    calls.add((method, parameters));
    final id = parameters['id']?.first;
    final token = parameters['t']?.first;
    final good = token == null || token == _token(parameters['s']!.first);
    if (good && method == 'stream') {
      return http.Response.bytes(
        [1, 2, 3],
        200,
        headers: {'content-type': 'audio/mpeg'},
      );
    }
    final Json body = !good
        ? {
            'error': {'code': 40, 'message': 'no'},
          }
        : switch (method) {
            'getOpenSubsonicExtensions' => {
              'openSubsonicExtensions': [
                {
                  'name': 'formPost',
                  'versions': [1],
                },
                {
                  'name': 'songLyrics',
                  'versions': [1],
                },
              ],
            },
            'getAlbumList2' => {
              'albumList2': {
                'album': [
                  if ((parameters['offset']?.first ?? '0') == '0') _album,
                ],
              },
            },
            'getAlbum' => {
              'album': {..._album, 'song': songs},
            },
            'getPlaylists' => {
              'playlists': {
                'playlist': [
                  for (final playlist in playlists)
                    {...playlist}..remove('entry'),
                ],
              },
            },
            'getPlaylist' => {
              'playlist': playlists.firstWhere((p) => p['id'] == id),
            },
            'search3' => {
              'searchResult3': {
                'song': songs,
                'album': [_album],
              },
            },
            'getLyricsBySongId' => {
              'lyricsList': {
                'structuredLyrics': [
                  if (lyrics.isNotEmpty)
                    {
                      'synced': false,
                      'line': [
                        for (final line in lyrics) {'value': line},
                      ],
                    },
                ],
              },
            },
            'getStarred2' => {'starred2': <String, Object?>{}},
            _ => {},
          };
    return http.Response.bytes(
      utf8.encode(
        jsonEncode({
          'subsonic-response': {
            'status': good ? 'ok' : 'failed',
            'version': '1.16.1',
            'type': 'navidrome',
            'openSubsonic': true,
            ...body,
          },
        }),
      ),
      200,
      headers: {'content-type': 'application/json'},
    );
  }

  String _token(String salt) => '${md5.convert(utf8.encode('$password$salt'))}';
}

/// Everything around the app, without a server, a system or sound.
class FakeApp {
  FakeApp({bool signedIn = true, bool touch = false, bool tv = false})
    : root = Directory.systemTemp.createTempSync('navify') {
    platform = FakePlatform(root, isTouch: touch, isTv: tv);
    engine = FakeEngine();
    services = AppServices.create(platform, engine);
    widget = ProviderScope(
      retry: (_, _) => null,
      overrides: [
        servicesProvider.overrideWithValue(services),
        httpClientProvider.overrideWithValue(() => MockClient(server.handle)),
        if (signedIn)
          savedConfigProvider.overrideWithValue(
            ServerConfig(
              url: Uri.parse('https://music.example.com'),
              username: 'me',
              password: 'secret',
            ),
          ),
      ],
      child: const NavifyApp(),
    );
  }

  /// Files that the app opened in the time of the test, which has stopped, stay
  /// open. Windows does not delete those.
  void deleteFiles() {
    try {
      root.deleteSync(recursive: true);
    } on FileSystemException {
      if (!Platform.isWindows) rethrow;
    }
  }

  final Directory root;
  final server = FakeServer();
  late final FakePlatform platform;
  late final FakeEngine engine;
  late final AppServices services;
  late final Widget widget;
}
