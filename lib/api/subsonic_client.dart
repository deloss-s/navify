import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:collection/collection.dart';
import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

import '../app_info.dart';
import 'api_error.dart';
import 'models.dart';
import 'server_config.dart';

/// Audio quality to ask the server for.
enum Quality {
  original('Original', null),
  high('320 kbps', 320),
  medium('192 kbps', 192),
  low('128 kbps', 128);

  const Quality(this.label, this.bitRate);

  final String label;
  final int? bitRate;
}

/// A client of the Subsonic API with the OpenSubsonic extensions Navidrome has.
class SubsonicClient {
  SubsonicClient(this.config, {http.Client? httpClient, Random? random})
    : _http = httpClient ?? http.Client(),
      _random = random ?? Random.secure();

  static const _timeout = Duration(seconds: 20);
  static const pageSize = 500;

  final ServerConfig config;
  final http.Client _http;
  final Random _random;
  Set<String> _extensions = const {};

  /// The token of Navidrome's own API.
  String? _session;

  /// Signs in and learns which extensions the server has.
  Future<void> connect() async {
    await _call('ping');
    try {
      final response = await _call('getOpenSubsonicExtensions');
      _extensions = {
        for (final extension in listOf(
          response['openSubsonicExtensions'],
          (json) => json,
        ))
          '${extension['name']}',
      };
    } on ApiError catch (error) {
      if (error.isNetwork) rethrow;
      // An older server. Every extension stays off.
    }
  }

  Future<void> ping() => _call('ping');

  bool get canSeekTranscoded => _extensions.contains('transcodeOffset');
  bool get hasLyrics => _extensions.contains('songLyrics');

  // Library

  /// One page of albums; see [pageSize]. [type] is a Subsonic list type.
  Future<List<Album>> albums(
    String type, {
    int size = pageSize,
    int offset = 0,
  }) async {
    final response = await _call('getAlbumList2', {
      'type': type,
      'size': '$size',
      'offset': '$offset',
    });
    return listOf(_object(response, 'albumList2')['album'], Album.fromJson);
  }

  /// Every album, page by page.
  Future<List<Album>> allAlbums() =>
      _allPages((offset) => albums('alphabeticalByName', offset: offset));

  Future<Album> album(String id) async =>
      Album.fromJson(_object(await _call('getAlbum', {'id': id}), 'album'));

  Future<List<Artist>> artists() async {
    try {
      final index = _object(await _call('getArtists'), 'artists')['index'];
      return [
        for (final letter in listOf(index, (json) => json))
          ...listOf(letter['artist'], Artist.fromJson),
      ];
    } on ApiError catch (error) {
      // Navidrome says "not found" when the library has no artists.
      if (error.kind == ApiErrorKind.notFound) return const [];
      rethrow;
    }
  }

  Future<Artist> artist(String id) async =>
      Artist.fromJson(_object(await _call('getArtist', {'id': id}), 'artist'));

  Future<ArtistInfo> artistInfo(String id) async => ArtistInfo.fromJson(
    _object(await _call('getArtistInfo2', {'id': id}), 'artistInfo2'),
  );

  Future<List<Song>> topSongs(String artist) async {
    final response = await _call('getTopSongs', {
      'artist': artist,
      'count': '10',
    });
    return listOf(_object(response, 'topSongs')['song'], Song.fromJson);
  }

  Future<List<Genre>> genres() async => listOf(
    _object(await _call('getGenres'), 'genres')['genre'],
    Genre.fromJson,
  ).where((genre) => genre.name.isNotEmpty && genre.songCount > 0).toList();

  Future<List<Song>> songsByGenre(String genre) => _allPages((offset) async {
    final response = await _call('getSongsByGenre', {
      'genre': genre,
      'count': '$pageSize',
      'offset': '$offset',
    });
    return listOf(_object(response, 'songsByGenre')['song'], Song.fromJson);
  });

  /// Completing [abort] drops the request.
  Future<SearchResults> search(String query, {Future<void>? abort}) async {
    final response = await _call('search3', {
      'query': query,
      'songCount': '50',
      'albumCount': '20',
      'artistCount': '20',
    }, abort);
    return SearchResults.fromJson(_object(response, 'searchResult3'));
  }

  Future<Lyrics?> lyrics(String songId) async {
    if (!hasLyrics) return null;
    final response = await _call('getLyricsBySongId', {'id': songId});
    return Lyrics.fromJson(_object(response, 'lyricsList'));
  }

  // Likes

  Future<Starred> starred() async =>
      Starred.fromJson(_object(await _call('getStarred2'), 'starred2'));

  /// [parameter] is `id` for a song, `albumId` or `artistId`.
  Future<void> setStarred(
    String id, {
    required bool starred,
    String parameter = 'id',
  }) => _call(starred ? 'star' : 'unstar', {parameter: id});

  // Playlists

  Future<List<Playlist>> playlists() async => listOf(
    _object(await _call('getPlaylists'), 'playlists')['playlist'],
    Playlist.fromJson,
  );

  Future<Playlist> playlist(String id) async => Playlist.fromJson(
    _object(await _call('getPlaylist', {'id': id}), 'playlist'),
  );

  /// Navidrome refuses requests with more than 10,000 parameters.
  static const _maxSongsPerRequest = 5000;

  Future<Playlist> createPlaylist(
    String name, {
    List<String> songIds = const [],
  }) async {
    final response = await _call('createPlaylist', {
      'name': name,
      'songId': songIds.take(_maxSongsPerRequest).toList(),
    });
    final playlist = Playlist.fromJson(_object(response, 'playlist'));
    await addToPlaylist(
      playlist.id,
      songIds.skip(_maxSongsPerRequest).toList(),
    );
    return playlist;
  }

  /// Replaces every song of the playlist. Refuses very long ones: they would
  /// take several requests, and a failure in between would lose songs.
  Future<void> replacePlaylistSongs(String id, List<String> songIds) async {
    if (songIds.length > _maxSongsPerRequest) {
      throw const ApiError(ApiErrorKind.tooLong);
    }
    await _call('createPlaylist', {'playlistId': id, 'songId': songIds});
  }

  Future<void> renamePlaylist(String id, String name) =>
      _call('updatePlaylist', {'playlistId': id, 'name': name});

  Future<void> addToPlaylist(String id, List<String> songIds) async {
    for (final part in songIds.slices(_maxSongsPerRequest)) {
      await _call('updatePlaylist', {'playlistId': id, 'songIdToAdd': part});
    }
  }

  Future<void> removeFromPlaylist(String id, List<int> indexes) async {
    // From the end, so that earlier positions stay valid between requests.
    final last = [...indexes]..sort((a, b) => b.compareTo(a));
    for (final part in last.slices(_maxSongsPerRequest)) {
      await _call('updatePlaylist', {
        'playlistId': id,
        'songIndexToRemove': [for (final index in part) '$index'],
      });
    }
  }

  Future<void> deletePlaylist(String id) => _call('deletePlaylist', {'id': id});

  /// Makes [png] the cover of the playlist on the server.
  Future<void> setPlaylistCover(String id, Uint8List png) => _native(
    () => http.MultipartRequest('POST', _playlistImage(id))
      ..files.add(
        http.MultipartFile.fromBytes('image', png, filename: 'cover.png'),
      ),
  );

  /// Goes back to the cover that the server makes from the songs.
  Future<void> removePlaylistCover(String id) =>
      _native(() => http.Request('DELETE', _playlistImage(id)));

  Uri _playlistImage(String id) => _path(['api', 'playlist', id, 'image']);

  // Playback

  /// Reports a listen, or with [submission] false what is playing now.
  Future<void> scrobble(
    String id, {
    required bool submission,
    DateTime? time,
  }) => _call('scrobble', {
    'id': id,
    'submission': '$submission',
    if (time != null) 'time': '${time.millisecondsSinceEpoch}',
  });

  /// Whether [quality] makes the server convert [song].
  static bool needsTranscoding(Song song, Quality quality) {
    final limit = quality.bitRate;
    return limit != null && (song.bitRate == null || song.bitRate! > limit);
  }

  /// The address of the audio, with the file untouched unless [transcodeTo]
  /// is given, in kbps. [offset] works only with transcoding.
  Uri streamUrl(
    String id, {
    int? transcodeTo,
    Duration offset = Duration.zero,
  }) => _url('stream', {
    'id': id,
    if (transcodeTo == null)
      'format': 'raw'
    else ...{
      'format': 'mp3',
      'maxBitRate': '$transcodeTo',
      if (offset > Duration.zero) 'timeOffset': '${offset.inSeconds}',
    },
  });

  /// Writes the whole song into [target]. Completing [abort] stops it. Throws
  /// [FileSystemException] when the file cannot be written.
  Future<void> download(
    String id,
    File target, {
    int? transcodeTo,
    Future<void>? abort,
  }) => _guarded(() async {
    final request = http.AbortableRequest(
      'GET',
      streamUrl(id, transcodeTo: transcodeTo),
      abortTrigger: abort,
    )..headers['user-agent'] = appName;
    final response = await _http.send(request).timeout(_timeout);
    final type = response.headers['content-type'] ?? '';
    if (response.statusCode != 200 ||
        type.contains('json') ||
        type.startsWith('text/')) {
      _parse(_checked(await http.Response.fromStream(response)));
      throw const ApiError(ApiErrorKind.server, 'No sound in the answer');
    }
    final file = await target.open(mode: FileMode.write);
    try {
      // The time is counted between pieces, not for the whole song.
      await for (final piece in response.stream.timeout(_timeout)) {
        await file.writeFrom(piece);
      }
      if (await file.length() == 0) {
        throw const ApiError(ApiErrorKind.server, 'The song is empty');
      }
    } finally {
      await file.close();
    }
  });

  /// Throws [ApiErrorKind.notFound] when there is no cover, or none yet: the
  /// server draws those of playlists a moment after a change. Until then it
  /// sends a picture of its own, marked as not to be kept.
  Future<Uint8List> coverArt(String id, {required int size}) async {
    final response = await _send(
      http.Request('GET', _url('getCoverArt', {'id': id, 'size': '$size'})),
    );
    final type = response.headers['content-type'] ?? '';
    if (!type.startsWith('image/')) {
      _parse(response); // Throws the error the server put there.
      throw const ApiError(ApiErrorKind.notFound);
    }
    if (response.headers['cache-control'] == 'no-store') {
      throw const ApiError(ApiErrorKind.notFound);
    }
    return response.bodyBytes;
  }

  void close() => _http.close();

  // Plumbing

  Future<List<T>> _allPages<T>(
    Future<List<T>> Function(int offset) load,
  ) async {
    final all = <T>[];
    while (true) {
      final page = await load(all.length);
      all.addAll(page);
      if (page.length < pageSize) return all;
    }
  }

  Map<String, String> _auth() {
    final salt = [
      for (var i = 0; i < 8; i++)
        _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ].join();
    return {
      'u': config.username,
      't': '${md5.convert(utf8.encode('${config.password}$salt'))}',
      's': salt,
      'v': '1.16.1',
      'c': appName,
      'f': 'json',
    };
  }

  Uri _endpoint(String method) => _path(['rest', method]);

  Uri _path(List<String> segments) => config.url.replace(
    pathSegments: [...config.url.pathSegments, ...segments],
  );

  /// Sends a request to Navidrome's own API, for what Subsonic does not cover.
  /// That API wants a session instead of a signed request.
  Future<void> _native(http.BaseRequest Function() request) async {
    Future<void> send() async {
      final token = _session ??= await _openSession();
      await _send(request()..headers['x-nd-authorization'] = 'Bearer $token');
    }

    try {
      try {
        await send();
      } on ApiError catch (error) {
        if (error.kind != ApiErrorKind.badCredentials) rethrow;
        // The session has run out.
        _session = null;
        await send();
      }
    } on ApiError catch (error) {
      throw switch (error.kind) {
        ApiErrorKind.notNavidrome => const ApiError(ApiErrorKind.unsupported),
        // The password itself is fine, or nothing else would work.
        ApiErrorKind.badCredentials => const ApiError(ApiErrorKind.forbidden),
        _ => error,
      };
    }
  }

  Future<String> _openSession() async {
    final response = await _send(
      http.Request('POST', _path(['auth', 'login']))
        ..headers['content-type'] = 'application/json'
        ..body = jsonEncode({
          'username': config.username,
          'password': config.password,
        }),
    );
    try {
      final body = jsonDecode(utf8.decode(response.bodyBytes));
      if (body case {'token': final String token}) return token;
    } on FormatException {
      // Some other page.
    }
    throw const ApiError(ApiErrorKind.unsupported);
  }

  Uri _url(String method, Map<String, Object> parameters) =>
      _endpoint(method).replace(queryParameters: {..._auth(), ...parameters});

  Future<Json> _call(
    String method, [
    Map<String, Object> parameters = const {},
    Future<void>? abort,
  ]) async {
    final http.BaseRequest request;
    // A long list of songs does not fit into a URL.
    if (_extensions.contains('formPost')) {
      request =
          http.AbortableRequest('POST', _endpoint(method), abortTrigger: abort)
            ..headers['content-type'] = 'application/x-www-form-urlencoded'
            ..body = Uri(queryParameters: {..._auth(), ...parameters}).query;
    } else {
      request = http.AbortableRequest(
        'GET',
        _url(method, parameters),
        abortTrigger: abort,
      );
    }
    return _parse(await _send(request));
  }

  Future<http.Response> _send(http.BaseRequest request) async {
    request.headers['user-agent'] = appName;
    return _checked(
      await _guarded(
        () => _http
            .send(request)
            .then(http.Response.fromStream)
            .timeout(_timeout),
      ),
    );
  }

  /// Turns failures of the network into [ApiError]. The originals are dropped:
  /// their text has the URL with the token.
  Future<T> _guarded<T>(Future<T> Function() work) async {
    try {
      return await work();
    } on FileSystemException {
      rethrow; // Not the network.
    } on TlsException catch (error) {
      // This is what BoringSSL calls an answer that is not encrypted.
      final plain = '$error'.contains('WRONG_VERSION_NUMBER');
      throw ApiError(plain ? ApiErrorKind.noHttps : ApiErrorKind.certificate);
    } on http.RequestAbortedException {
      throw const ApiError(ApiErrorKind.cancelled);
    } on http.ClientException {
      throw const ApiError(ApiErrorKind.unreachable);
    } on IOException {
      throw const ApiError(ApiErrorKind.unreachable);
    } on TimeoutException {
      throw const ApiError(ApiErrorKind.unreachable);
    }
  }

  http.Response _checked(http.Response response) =>
      switch (response.statusCode) {
        401 => throw const ApiError(ApiErrorKind.badCredentials),
        403 => throw const ApiError(ApiErrorKind.forbidden),
        429 || >= 500 => throw ApiError(
          ApiErrorKind.server,
          'HTTP ${response.statusCode}',
        ),
        404 || 405 => throw const ApiError(ApiErrorKind.notNavidrome),
        _ => response,
      };

  /// Unwraps `subsonic-response`. Errors arrive in it with HTTP code 200.
  Json _parse(http.Response response) {
    final Object? body;
    try {
      body = jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      throw const ApiError(ApiErrorKind.notNavidrome);
    }
    final result = body is Json ? body['subsonic-response'] : null;
    if (result is! Json) throw const ApiError(ApiErrorKind.notNavidrome);
    if (result['status'] == 'ok') return result;
    final error = _object(result, 'error');
    final code = error['code'];
    throw ApiError(switch (code) {
      40 || 41 || 44 => ApiErrorKind.badCredentials,
      50 => ApiErrorKind.forbidden,
      70 => ApiErrorKind.notFound,
      _ => ApiErrorKind.server,
    }, error['message'] as String?);
  }

  static Json _object(Json json, String key) =>
      json[key] is Json ? json[key] as Json : const {};
}
