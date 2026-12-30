import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:navify/api/api_error.dart';
import 'package:navify/api/models.dart';
import 'package:navify/api/server_config.dart';
import 'package:navify/data/downloads.dart';
import 'package:navify/state/offline_library.dart';

class FakeDownloads implements DownloadSource {
  final loads = <String>[];
  final errors = <String, Object>{};

  /// Songs wait for this when it is set.
  Completer<void>? gate;

  @override
  Future<void> downloadSong(Song song, File target, Future<void> abort) async {
    loads.add(song.id);
    await target.writeAsString('half');
    if (gate case final gate?) {
      await Future.any([
        gate.future,
        abort.then((_) => throw const ApiError(ApiErrorKind.cancelled)),
      ]);
    }
    if (errors[song.id] case final error?) throw error;
    await target.writeAsString('sound of ${song.id}');
  }

  @override
  Future<Uint8List> downloadCover(String id, int size) async {
    loads.add('$id@$size');
    return Uint8List(size);
  }
}

Song song(int n, {String? album, String? cover, bool starred = false}) => Song(
  id: 's$n',
  title: 'Song $n',
  artist: 'Artist',
  artistId: 'ar',
  album: 'Album $album',
  albumId: album,
  coverArt: cover,
  track: 10 - n,
  starred: starred,
);

Playlist playlist(String id, List<Song> songs, {String cover = 'pl#1'}) =>
    Playlist(
      id: id,
      name: id,
      songs: songs,
      songCount: songs.length,
      coverArt: cover,
      changed: DateTime.utc(2026, 12, 30, 1, 2, 3, 4, 5),
    );

void main() {
  late Directory root;
  late Downloads downloads;
  late FakeDownloads source;

  ServerConfig account(String user) => ServerConfig(
    url: Uri.parse('https://music.example.com'),
    username: user,
    password: 'secret',
  );

  Downloads create() => Downloads(root)
    ..source = source
    ..open(account('me'));

  Future<void> settle() async {
    // Files take longer on Windows.
    for (var i = 0; i < (Platform.isWindows ? 100 : 20); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
  }

  List<String> files() => [
    for (final entity in root.listSync(recursive: true))
      if (entity is File) entity.uri.pathSegments.last,
  ];

  setUp(() async {
    root = await Directory.systemTemp.createTemp('navify');
    source = FakeDownloads();
    downloads = create();
  });
  tearDown(() async {
    downloads.dispose();
    await settle();
    await root.delete(recursive: true);
  });

  test('downloads songs once and has them after a restart', () async {
    downloads
      ..keepPlaylist(playlist('a', [song(1, cover: 'c'), song(2, cover: 'c')]))
      ..keepPlaylist(playlist('b', [song(2, cover: 'c'), song(3)]));
    await settle();
    expect(source.loads.where((id) => id.startsWith('s')).toList()..sort(), [
      's1',
      's2',
      's3',
    ]);
    expect(downloads.song('s2')!.readAsStringSync(), 'sound of s2');
    expect(downloads.cover('c', 120)!.lengthSync(), Downloads.smallCover);
    expect(downloads.cover('pl#1', 800)!.lengthSync(), Downloads.largeCover);

    source.loads.clear();
    final again = create();
    await settle();
    expect(again.readyCount, 3);
    // With the version of the cover as it was.
    expect(again.playlists['a']!.toJson(), downloads.playlists['a']!.toJson());
    again.resume();
    await settle();
    expect(source.loads, isEmpty);
    again.dispose();
  });

  test('deletes only what nothing else needs', () async {
    downloads
      ..keepPlaylist(playlist('a', [song(1), song(2)]))
      ..keepSongs([song(2)]);
    await settle();
    downloads.removePlaylist('a');
    expect(downloads.song('s1'), isNull);
    expect(downloads.song('s2')!.existsSync(), isTrue);
    expect(files().where((name) => name.startsWith('s-')), hasLength(1));
    downloads.removeAll();
    await settle();
    expect(files(), ['index.json']);
  });

  test('follows changes of a playlist', () async {
    downloads.keepPlaylist(playlist('a', [song(1), song(2)]));
    await settle();
    downloads
      ..updatePlaylist(playlist('a', [song(2), song(3)]))
      ..updatePlaylist(playlist('not kept', [song(4)]));
    await settle();
    expect(downloads.songs.map((s) => s.id), ['s2', 's3']);
    expect(source.loads.where((id) => id == 's2'), hasLength(1));
  });

  test('stops at once when told to, and leaves no half of a song', () async {
    source.gate = Completer();
    downloads.keepPlaylist(playlist('a', [song(1), song(2), song(3)]));
    await settle();
    expect(downloads.readyCount, 0);
    downloads.removePlaylist('a');
    await settle();
    expect(files(), ['index.json']);

    // And starts again.
    downloads.keepPlaylist(playlist('a', [song(1)]));
    await settle();
    source.gate!.complete();
    await settle();
    expect(downloads.song('s1')!.readAsStringSync(), 'sound of s1');
  });

  test('waits for a better network, and starts what it left again', () async {
    source.gate = Completer();
    downloads.keepPlaylist(playlist('a', [song(1), song(2), song(3)]));
    await settle();
    expect(downloads.isRunning, isTrue);
    downloads.paused = true;
    await settle();
    expect(downloads.isRunning, isFalse);
    expect(files(), ['index.json']);

    source.loads.clear();
    downloads.keepSongs([song(4)]);
    await settle();
    expect(source.loads, isEmpty);

    downloads.paused = false;
    source.gate!.complete();
    await settle();
    expect(downloads.readyCount, 4);
  });

  test('waits when the server is gone and skips what it refuses', () async {
    source.errors['s1'] = const ApiError(ApiErrorKind.server);
    downloads.keepPlaylist(playlist('a', [song(1), song(2)]));
    await settle();
    expect(downloads.isFailed('s1'), isTrue);
    expect(downloads.isReady('s2'), isTrue);

    source.errors['s1'] = const ApiError(ApiErrorKind.unreachable);
    source.loads.clear();
    downloads.resume();
    await settle();
    expect(source.loads.where((id) => id == 's1'), hasLength(1));
    expect(downloads.isFailed('s1'), isFalse);

    source.errors.clear();
    downloads.resume();
    await settle();
    expect(downloads.readyCount, 2);
  });

  test('says when the disk is full', () async {
    final problems = <String>[];
    downloads.problems.listen(problems.add);
    source.errors['s1'] = const FileSystemException('No space left');
    downloads.keepSongs([song(1)]);
    await settle();
    expect(problems, hasLength(1));
    expect(downloads.readyCount, 0);
  });

  test('keeps accounts apart', () async {
    downloads.keepSongs([song(1)]);
    await settle();
    downloads.open(account('other'));
    expect(downloads.totalCount, 0);
    downloads.open(account('me'));
    expect(downloads.readyCount, 1);
    downloads.open(account('other'));
    await downloads.deleteOthers();
    downloads.open(account('me'));
    expect(downloads.readyCount, 0);
    await downloads.clear();
    expect(files(), isEmpty);
  });

  test('keeps its own files when it deletes those of others', () async {
    downloads.keepSongs([song(1)]);
    await settle();
    Directory('${root.path}/other').createSync();
    await downloads.deleteOthers();
    expect(downloads.song('s1')!.existsSync(), isTrue);
    expect(root.listSync(), hasLength(1));
  });

  test('makes a library of what is here', () async {
    source.errors['s3'] = const ApiError(ApiErrorKind.server);
    downloads.keepPlaylist(
      playlist('a', [
        song(1, album: 'x', starred: true),
        song(2, album: 'x'),
        song(3, album: 'y'),
      ]),
    );
    await settle();
    final library = OfflineLibrary(downloads);
    expect(library.playlist('a')!.songs.map((s) => s.id), ['s1', 's2']);
    expect(library.playlists.single.songCount, 2);
    // In the order of the tracks.
    expect(library.albums.single.songs.map((s) => s.id), ['s2', 's1']);
    expect(library.artist('ar')!.albums.single.id, 'x');
    expect(library.liked.map((s) => s.id), ['s1']);
    expect(library.search('song 2').songs.single.id, 's2');
    expect(library.album('y'), isNull);
  });
}
