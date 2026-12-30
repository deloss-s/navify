// Runs against the throwaway server only:
//   scripts/test_server.sh up
//   fvm flutter test --run-skipped test/integration
@Skip('needs scripts/test_server.sh up')
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:navify/api/api_error.dart';
import 'package:navify/api/models.dart';
import 'package:navify/api/server_config.dart';
import 'package:navify/api/subsonic_client.dart';
import 'package:navify/data/cover_cache.dart';
import 'package:navify/data/downloads.dart';
import 'package:navify/data/json_file.dart';
import 'package:navify/player/mpv_player_engine.dart';
import 'package:navify/player/player_controller.dart';
import 'package:navify/player/scrobbler.dart';
import 'package:navify/state/app_services.dart';
import 'package:navify/ui/widgets/cover_art.dart';

ServerConfig _config(String password) => ServerConfig(
  url: Uri.parse('http://localhost:14533'),
  username: 'admin',
  password: password,
);

void main() {
  // For the media session. Its test version blocks HTTP, which is undone here.
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;

  late SubsonicClient client;

  setUp(() async {
    client = SubsonicClient(_config('navify-test'));
    await client.connect();
  });
  tearDown(() => client.close());

  Future<Album> album(String name) async => client.album(
    (await client.allAlbums()).firstWhere((album) => album.name == name).id,
  );

  test('refuses a wrong password', () async {
    final wrong = SubsonicClient(_config('wrong'));
    addTearDown(wrong.close);
    await expectLater(
      wrong.connect(),
      throwsA(
        isA<ApiError>().having(
          (error) => error.kind,
          'kind',
          ApiErrorKind.badCredentials,
        ),
      ),
    );
  });

  test('finds music, in Cyrillic too', () async {
    final found = await client.search('Кирил');
    expect(found.albums.single.name, 'Кириллица');
    final song = await client.search('Second Tone');
    expect(song.songs.first.title, 'Second Tone');
    expect(await client.genres(), hasLength(2));
    expect(await client.songsByGenre('Ambient'), hasLength(4));
  });

  test('gives albums with discs, artists and covers', () async {
    final discs = await album('Two Discs');
    expect(discs.songs.map((song) => song.disc), [1, 1, 2, 2]);
    final artist = await client.artist(discs.artistId!);
    expect(artist.albums, hasLength(2));
    final cover = await client.coverArt(discs.coverArt!, size: 120);
    expect(cover.length, greaterThan(100));
  });

  test('creates, edits and deletes a playlist', () async {
    final songs = (await album('Sine Waves')).songs;
    final ids = [for (final song in songs) song.id];
    final id = (await client.createPlaylist('Тест', songIds: ids)).id;
    Future<List<String>> now() async => [
      for (final song in (await client.playlist(id)).songs) song.id,
    ];
    expect(await now(), ids);

    await client.addToPlaylist(id, [ids[0]]);
    expect(await now(), [...ids, ids[0]]);
    await client.removeFromPlaylist(id, [0, 2]);
    expect(await now(), [ids[1], ids[0]]);
    await client.replacePlaylistSongs(id, [ids[0], ids[1]]);
    expect(await now(), [ids[0], ids[1]]);
    await client.renamePlaylist(id, 'Renamed');
    final renamed = await client.playlist(id);
    expect(renamed.name, 'Renamed');
    expect(renamed.isEditableBy('admin'), isTrue);

    await client.deletePlaylist(id);
    expect((await client.playlists()).map((p) => p.id), isNot(contains(id)));
  });

  test('marks a smart playlist as not editable', () async {
    final smart = (await client.playlists()).firstWhere(
      (playlist) => playlist.name == 'Recent Years',
    );
    expect(smart.isSmartFor('admin'), isTrue);
    expect(smart.isEditableBy('admin'), isFalse);
  });

  test('changes the cover of playlists, smart ones too', () async {
    final id = (await client.createPlaylist('Cover')).id;
    addTearDown(() => client.deletePlaylist(id));
    final smart = (await client.playlists()).firstWhere((p) => p.readOnly).id;
    const design = CoverDesign(
      title: 'Тест',
      style: CoverStyle.rays,
      palette: 1,
      seed: 3,
    );
    final png = await design.toPng();
    for (final id in [id, smart]) {
      final before = await client.playlist(id);
      Future<Uint8List> cover() => client.coverArt('pl-$id', size: 100);
      await client.setPlaylistCover(id, png);
      final after = await client.playlist(id);
      expect(after.coverArt, isNot(before.coverArt));
      final own = await cover();
      await client.removePlaylistCover(id);
      // Nothing at first, then one made from the songs, if there are any. The
      // server takes its time for that.
      final tries = id == smart ? 60 : 10;
      Uint8List? automatic;
      for (var i = 0; i < tries && automatic == null; i++) {
        try {
          automatic = await cover();
        } on ApiError catch (error) {
          expect(error.kind, ApiErrorKind.notFound);
          await Future<void>.delayed(const Duration(milliseconds: 500));
        }
      }
      expect(automatic, id == smart ? isNotNull : isNull);
      expect(automatic, isNot(own));
    }
  });

  test('likes a song and takes it back', () async {
    final song = (await album('Sine Waves')).songs.first;
    await client.setStarred(song.id, starred: true);
    expect((await client.starred()).songs.map((s) => s.id), [song.id]);
    await client.setStarred(song.id, starred: false);
    expect((await client.starred()).songs, isEmpty);
  });

  test('downloads an album and plays it without the server', () async {
    final dir = await Directory.systemTemp.createTemp('navify');
    addTearDown(() => dir.delete(recursive: true));
    final downloads = Downloads(Directory('${dir.path}/downloads'));
    final library = ServerLibrary(
      CoverCache(Directory('${dir.path}/covers'), maxBytes: 1 << 20),
      downloads,
    )..client = client;
    final album = await client.album((await client.allAlbums()).first.id);
    downloads
      ..source = library
      ..open(client.config)
      ..keepAlbum(album);
    for (var i = 0; i < 100 && downloads.readyCount < album.songs.length; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    expect(downloads.readyCount, album.songs.length);
    expect(downloads.cover(album.songs.first.coverArt!, 800), isNotNull);

    // From here on nothing can come from the server.
    library
      ..client = null
      ..isOffline = true;
    final engine = await MpvPlayerEngine.create();
    await engine.player.setRawProperty('ao', 'null');
    final player = PlayerController(
      engine: engine,
      source: library,
      scrobbler: Scrobbler(
        (id, {required submission, time}) async =>
            throw const ApiError(ApiErrorKind.unreachable),
        JsonFile(File('${dir.path}/scrobbles.json')),
      ),
      queueFile: JsonFile(File('${dir.path}/queue.json')),
      positionFile: JsonFile(File('${dir.path}/position.json')),
    );
    addTearDown(() async {
      player.dispose();
      await engine.dispose();
    });
    final errors = <String>[];
    player.errors.listen(errors.add);
    await player.playSongs(album.songs, source: album.name);
    // Into the second song, so the change between files is covered too.
    for (
      var i = 0;
      i < 200 &&
          (player.current?.id != album.songs[1].id ||
              player.position.value < const Duration(seconds: 1));
      i++
    ) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    expect(player.current?.id, album.songs[1].id);
    expect(
      player.position.value,
      greaterThanOrEqualTo(const Duration(seconds: 1)),
    );
    expect(errors, isEmpty);
  });

  test('plays an album from the server and counts each song once', () async {
    final dir = await Directory.systemTemp.createTemp('navify');
    addTearDown(() => dir.delete(recursive: true));
    final library = ServerLibrary(
      CoverCache(Directory('${dir.path}/covers'), maxBytes: 1 << 20),
      Downloads(dir),
    )..client = client;
    final engine = await MpvPlayerEngine.create();
    await engine.player.setRawProperty('ao', 'null');
    final player = PlayerController(
      engine: engine,
      source: library,
      scrobbler: Scrobbler(
        library.scrobble,
        JsonFile(File('${dir.path}/scrobbles.json')),
      ),
      queueFile: JsonFile(File('${dir.path}/queue.json')),
      positionFile: JsonFile(File('${dir.path}/position.json')),
    );
    addTearDown(player.dispose);
    final errors = <String>[];
    player.errors.listen(errors.add);

    Future<List<int>> plays() async {
      final id = (await album('Кириллица')).id;
      final response = await http.get(
        client.streamUrl(id).replace(pathSegments: ['rest', 'getAlbum']),
      );
      final body = jsonDecode(utf8.decode(response.bodyBytes)) as Json;
      return [
        for (final song in listOf(
          (body['subsonic-response'] as Json)['album']['song'],
          (song) => song,
        ))
          (song['playCount'] as int?) ?? 0,
      ];
    }

    final before = await plays();
    final music = await album('Кириллица');
    await player.playSongs(music.songs, source: music.name);
    // Two songs of five seconds each.
    await Future<void>.delayed(const Duration(milliseconds: 11500));

    expect(errors, isEmpty);
    expect(player.isPlaying, isFalse);
    expect(await plays(), [for (final count in before) count + 1]);
  });
}
