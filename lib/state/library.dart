import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/api_error.dart';
import '../api/models.dart';
import '../api/subsonic_client.dart';
import 'session.dart';

/// Loads something now and again whenever the session asks for fresh data.
Future<T> _load<T>(Ref ref, Future<T> Function(SubsonicClient client) request) {
  ref.watch(sessionProvider.select((session) => session.epoch));
  return ref.read(sessionProvider.notifier).run(request);
}

/// Keeps a page for a while after the user has left it, so that going back is
/// instant.
void _keepForAWhile(Ref ref) {
  final link = ref.keepAlive();
  Timer? timer;
  ref
    ..onCancel(() => timer = Timer(const Duration(minutes: 5), link.close))
    ..onResume(() => timer?.cancel())
    ..onDispose(() => timer?.cancel());
}

final albumsProvider = FutureProvider<List<Album>>(
  (ref) => _load(ref, (client) => client.allAlbums()),
);

final artistsProvider = FutureProvider<List<Artist>>(
  (ref) => _load(ref, (client) => client.artists()),
);

final playlistsProvider = FutureProvider<List<Playlist>>(
  (ref) => _load(ref, (client) => client.playlists()),
);

final genresProvider = FutureProvider<List<Genre>>(
  (ref) => _load(ref, (client) async {
    final genres = await client.genres();
    return genres..sort((a, b) => b.songCount.compareTo(a.songCount));
  }),
);

/// Songs with a star on the server, the newest first.
final starredProvider = FutureProvider<List<Song>>(
  (ref) => _load(ref, (client) async => (await client.starred()).songs),
);

/// A row of the home page. The key is a Subsonic list type.
final homeAlbumsProvider = FutureProvider.autoDispose
    .family<List<Album>, String>((ref, type) {
      _keepForAWhile(ref);
      return _load(ref, (client) => client.albums(type, size: 20));
    });

final albumProvider = FutureProvider.autoDispose.family<Album, String>((
  ref,
  id,
) {
  _keepForAWhile(ref);
  return _load(ref, (client) => client.album(id));
});

final artistProvider = FutureProvider.autoDispose.family<Artist, String>((
  ref,
  id,
) {
  _keepForAWhile(ref);
  return _load(ref, (client) => client.artist(id));
});

/// Biography and similar artists. Depend on how the server is set up, so a
/// failure just means that there are none.
final artistInfoProvider = FutureProvider.autoDispose
    .family<ArtistInfo, String>((ref, id) async {
      _keepForAWhile(ref);
      try {
        return await _load(ref, (client) => client.artistInfo(id));
      } on ApiError {
        return const ArtistInfo();
      }
    });

final topSongsProvider = FutureProvider.autoDispose.family<List<Song>, String>((
  ref,
  artist,
) async {
  _keepForAWhile(ref);
  try {
    return await _load(ref, (client) => client.topSongs(artist));
  } on ApiError {
    return const [];
  }
});

final playlistProvider = FutureProvider.autoDispose.family<Playlist, String>((
  ref,
  id,
) {
  _keepForAWhile(ref);
  return _load(ref, (client) => client.playlist(id));
});

final genreSongsProvider = FutureProvider.autoDispose
    .family<List<Song>, String>((ref, genre) {
      _keepForAWhile(ref);
      return _load(ref, (client) => client.songsByGenre(genre));
    });

final lyricsProvider = FutureProvider.autoDispose.family<Lyrics?, String>((
  ref,
  songId,
) {
  _keepForAWhile(ref);
  return _load(ref, (client) => client.lyrics(songId));
});

/// Waits until the user stops typing. A newer query drops the older request.
final searchProvider = FutureProvider.autoDispose.family<SearchResults, String>(
  (ref, query) async {
    final abort = Completer<void>();
    ref.onDispose(abort.complete);
    await Future<void>.delayed(const Duration(milliseconds: 250));
    if (abort.isCompleted) return const SearchResults();
    return _load(ref, (client) => client.search(query, abort: abort.future));
  },
);

/// Likes the user changed since the lists were loaded, by song ID. Songs in
/// lists that are already on screen keep their old `starred` field.
final likesProvider = NotifierProvider<LikesNotifier, Map<String, bool>>(
  LikesNotifier.new,
);

enum Likeable {
  song('id'),
  album('albumId'),
  artist('artistId');

  const Likeable(this.parameter);

  final String parameter;
}

class LikesNotifier extends Notifier<Map<String, bool>> {
  @override
  Map<String, bool> build() {
    // Fresh lists have the truth.
    ref.watch(sessionProvider.select((session) => session.epoch));
    return const {};
  }

  /// Shows the change at once and takes it back when the server refuses.
  Future<void> set(
    String id, {
    required bool liked,
    Likeable kind = Likeable.song,
  }) async {
    final before = state[id] ?? !liked;
    state = {...state, id: liked};
    try {
      await ref
          .read(sessionProvider.notifier)
          .run(
            (client) => client.setStarred(
              id,
              starred: liked,
              parameter: kind.parameter,
            ),
          );
      if (kind == Likeable.song) ref.invalidate(starredProvider);
    } on ApiError {
      state = {...state, id: before};
      rethrow;
    }
  }
}

/// Changes playlists on the server and reloads what shows them.
final playlistEditorProvider = Provider(PlaylistEditor.new);

/// The playlist was changed somewhere else since it was loaded.
class PlaylistChangedException implements Exception {
  const PlaylistChangedException();
}

class PlaylistEditor {
  const PlaylistEditor(this._ref);

  final Ref _ref;

  Future<Playlist> create(String name, [List<Song> songs = const []]) async {
    final playlist = await _run(
      (client) => client.createPlaylist(
        name,
        songIds: [for (final song in songs) song.id],
      ),
    );
    _ref.invalidate(playlistsProvider);
    return playlist;
  }

  Future<void> rename(String id, String name) =>
      _change(id, (client) => client.renamePlaylist(id, name));

  Future<void> setCover(String id, Uint8List png) =>
      _change(id, (client) => client.setPlaylistCover(id, png));

  Future<void> removeCover(String id) =>
      _change(id, (client) => client.removePlaylistCover(id));

  Future<void> delete(String id) async {
    await _run((client) => client.deletePlaylist(id));
    _ref.invalidate(playlistsProvider);
  }

  Future<void> add(String id, List<Song> songs) => _change(
    id,
    (client) => client.addToPlaylist(id, [for (final song in songs) song.id]),
  );

  /// Removes the songs at [indexes] of [playlist] as it is on screen.
  Future<void> remove(Playlist playlist, Set<int> indexes) =>
      _change(playlist.id, (client) async {
        await _checkUnchanged(client, playlist);
        await client.removeFromPlaylist(playlist.id, indexes.toList()..sort());
      });

  /// Moves the songs at [indexes] in front of the one at [target].
  Future<void> move(Playlist playlist, Set<int> indexes, int target) => _change(
    playlist.id,
    (client) async {
      await _checkUnchanged(client, playlist);
      await client.replacePlaylistSongs(playlist.id, [
        for (final song in moveItems(playlist.songs, indexes, target)) song.id,
      ]);
    },
  );

  /// Both changes go by position, so they would hit the wrong songs if the
  /// playlist had been changed on another device.
  Future<void> _checkUnchanged(SubsonicClient client, Playlist shown) async {
    final now = await client.playlist(shown.id);
    final same =
        now.songs.length == shown.songs.length &&
        now.songs.indexed.every((e) => e.$2.id == shown.songs[e.$1].id);
    if (!same) throw const PlaylistChangedException();
  }

  Future<void> _change(
    String id,
    Future<void> Function(SubsonicClient client) request,
  ) async {
    try {
      await _run(request);
    } finally {
      _ref
        ..invalidate(playlistProvider(id))
        ..invalidate(playlistsProvider);
    }
  }

  Future<T> _run<T>(Future<T> Function(SubsonicClient client) request) =>
      _ref.read(sessionProvider.notifier).run(request);
}

/// Returns [items] with those at [indexes] moved, in their order, in front of
/// the one that was at [target].
List<T> moveItems<T>(List<T> items, Set<int> indexes, int target) => [
  for (final (i, item) in items.indexed)
    if (i < target && !indexes.contains(i)) item,
  for (final (i, item) in items.indexed)
    if (indexes.contains(i)) item,
  for (final (i, item) in items.indexed)
    if (i >= target && !indexes.contains(i)) item,
];
