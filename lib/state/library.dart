import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/api_error.dart';
import '../api/models.dart';
import '../api/subsonic_client.dart';
import '../data/downloads.dart';
import 'offline_library.dart';
import 'session.dart';

/// Loads from the server, or from the downloads when it is out of reach.
final fetchProvider = Provider(Fetch.new);

class Fetch {
  const Fetch(this._ref);

  final Ref _ref;

  Downloads get _downloads => _ref.read(servicesProvider).downloads;

  /// [offline] returns null when it has nothing to offer.
  Future<T> call<T>(
    Future<T> Function(SubsonicClient client) request, {
    T? Function(OfflineLibrary library)? offline,
  }) async {
    T? downloaded() {
      final library = OfflineLibrary(_downloads);
      return library.isEmpty ? null : offline?.call(library);
    }

    // The session tries to connect by itself, and then everything reloads.
    if (_ref.read(sessionProvider).offline) {
      if (downloaded() case final value?) return value;
    }
    try {
      return await _ref.read(sessionProvider.notifier).run(request);
    } on ApiError catch (error) {
      if (!error.isNetwork) rethrow;
      if (downloaded() case final value?) return value;
      rethrow;
    }
  }

  Future<Album> album(String id) => call((client) async {
    final album = await client.album(id);
    _downloads.updateAlbum(album);
    return album;
  }, offline: (library) => library.album(id));

  Future<Playlist> playlist(String id) => call((client) async {
    final playlist = await client.playlist(id);
    _downloads.updatePlaylist(playlist);
    return playlist;
  }, offline: (library) => library.playlist(id));

  Future<List<Playlist>> playlists() => call((client) async {
    final playlists = await client.playlists();
    unawaited(_syncPlaylists(client, playlists));
    return playlists;
  }, offline: (library) => library.playlists);

  /// Songs with a star on the server, the newest first.
  Future<List<Song>> liked() => call((client) async {
    final songs = (await client.starred()).songs;
    _downloads.updateLiked(songs);
    return songs;
  }, offline: (library) => library.liked);

  /// Brings downloaded playlists up to date with [listed].
  Future<void> _syncPlaylists(
    SubsonicClient client,
    List<Playlist> listed,
  ) async {
    final now = {for (final playlist in listed) playlist.id: playlist};
    for (final kept in _downloads.playlists.values.toList()) {
      final listed = now[kept.id];
      if (listed != null &&
          listed.changed == kept.changed &&
          listed.songCount == kept.songCount) {
        continue;
      }
      try {
        _downloads.updatePlaylist(await client.playlist(kept.id));
      } on ApiError catch (error) {
        // Only a clear answer that it is gone deletes the files.
        if (error.kind != ApiErrorKind.notFound) return;
        _downloads.removePlaylist(kept.id);
      }
    }
  }
}

/// Loads something now and again whenever the session asks for fresh data.
Future<T> _load<T>(Ref ref, Future<T> Function(Fetch fetch) load) {
  ref.watch(sessionProvider.select((session) => session.epoch));
  return load(ref.read(fetchProvider));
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
  (ref) => _load(
    ref,
    (fetch) => fetch(
      (client) => client.allAlbums(),
      offline: (library) => library.albums,
    ),
  ),
);

final artistsProvider = FutureProvider<List<Artist>>(
  (ref) => _load(
    ref,
    (fetch) => fetch(
      (client) => client.artists(),
      offline: (library) => library.artists,
    ),
  ),
);

final playlistsProvider = FutureProvider<List<Playlist>>(
  (ref) => _load(ref, (fetch) => fetch.playlists()),
);

final genresProvider = FutureProvider<List<Genre>>(
  (ref) => _load(
    ref,
    (fetch) => fetch((client) async {
      final genres = await client.genres();
      return genres..sort((a, b) => b.songCount.compareTo(a.songCount));
    }),
  ),
);

final starredProvider = FutureProvider<List<Song>>(
  (ref) => _load(ref, (fetch) => fetch.liked()),
);

/// A row of the home page. The key is a Subsonic list type.
final homeAlbumsProvider = FutureProvider.autoDispose
    .family<List<Album>, String>((ref, type) {
      _keepForAWhile(ref);
      return _load(
        ref,
        (fetch) => fetch(
          (client) => client.albums(type, size: 20),
          // One row is enough for them.
          offline: (library) => type == 'newest' ? library.albums : const [],
        ),
      );
    });

final albumProvider = FutureProvider.autoDispose.family<Album, String>((
  ref,
  id,
) {
  _keepForAWhile(ref);
  return _load(ref, (fetch) => fetch.album(id));
});

final artistProvider = FutureProvider.autoDispose.family<Artist, String>((
  ref,
  id,
) {
  _keepForAWhile(ref);
  return _load(
    ref,
    (fetch) => fetch(
      (client) => client.artist(id),
      offline: (library) => library.artist(id),
    ),
  );
});

/// Biography and similar artists. Depend on how the server is set up, so a
/// failure just means that there are none.
final artistInfoProvider = FutureProvider.autoDispose
    .family<ArtistInfo, String>((ref, id) async {
      _keepForAWhile(ref);
      try {
        return await _load(
          ref,
          (fetch) => fetch((client) => client.artistInfo(id)),
        );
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
    return await _load(
      ref,
      (fetch) => fetch((client) => client.topSongs(artist)),
    );
  } on ApiError {
    return const [];
  }
});

final playlistProvider = FutureProvider.autoDispose.family<Playlist, String>((
  ref,
  id,
) {
  _keepForAWhile(ref);
  return _load(ref, (fetch) => fetch.playlist(id));
});

final genreSongsProvider = FutureProvider.autoDispose
    .family<List<Song>, String>((ref, genre) {
      _keepForAWhile(ref);
      return _load(
        ref,
        (fetch) => fetch((client) => client.songsByGenre(genre)),
      );
    });

final lyricsProvider = FutureProvider.autoDispose.family<Lyrics?, String>((
  ref,
  songId,
) {
  _keepForAWhile(ref);
  return _load(ref, (fetch) => fetch((client) => client.lyrics(songId)));
});

/// Waits until the user stops typing. A newer query drops the older request.
final searchProvider = FutureProvider.autoDispose.family<SearchResults, String>(
  (ref, query) async {
    final abort = Completer<void>();
    ref.onDispose(abort.complete);
    await Future<void>.delayed(const Duration(milliseconds: 250));
    if (abort.isCompleted) return const SearchResults();
    return _load(
      ref,
      (fetch) => fetch(
        (client) => client.search(query, abort: abort.future),
        offline: (library) => library.search(query),
      ),
    );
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
    _ref.read(servicesProvider).downloads.removePlaylist(id);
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
