import '../api/models.dart';
import '../data/downloads.dart';

/// The library made of downloaded songs only, for when the server is out of
/// reach.
class OfflineLibrary {
  const OfflineLibrary(this._downloads);

  final Downloads _downloads;

  bool get isEmpty => _downloads.readyCount == 0;

  List<Song> get songs => _downloads.songs.toList();

  List<Song> _ready(List<Song> songs) => [
    for (final song in songs)
      if (_downloads.isReady(song.id)) song,
  ];

  List<Playlist> get playlists => [
    for (final playlist in _downloads.playlists.values)
      playlist.withSongs(_ready(playlist.songs)),
  ];

  Playlist? playlist(String id) => switch (_downloads.playlists[id]) {
    null => null,
    final playlist => playlist.withSongs(_ready(playlist.songs)),
  };

  /// Liked songs if they are kept, or those with a like among the others.
  List<Song> get liked => switch (_downloads.liked) {
    null => songs.where((song) => song.starred).toList(),
    final liked => _ready(liked),
  };

  /// Albums with at least one downloaded song, by name.
  List<Album> get albums {
    final byAlbum = <String, List<Song>>{};
    for (final song in _downloads.songs) {
      if (song.albumId case final id?) (byAlbum[id] ??= []).add(song);
    }
    return [
      for (final MapEntry(key: id, value: songs) in byAlbum.entries)
        switch (_downloads.albums[id]) {
          final album? => album.withSongs(_ready(album.songs)),
          null => Album(
            id: id,
            name: songs.first.album,
            artist: songs.first.artist,
            artistId: songs.first.artistId,
            coverArt: songs.first.coverArt,
          ).withSongs(songs..sort(_byTrack)),
        },
    ]..sort((a, b) => _compare(a.name, b.name));
  }

  Album? album(String id) => albums.where((a) => a.id == id).firstOrNull;

  List<Artist> get artists {
    final byArtist = <String, List<Album>>{};
    for (final album in albums) {
      if (album.artistId case final id?) (byArtist[id] ??= []).add(album);
    }
    return [
      for (final MapEntry(key: id, value: albums) in byArtist.entries)
        Artist(
          id: id,
          name: albums.first.artist,
          coverArt: albums.first.coverArt,
          albumCount: albums.length,
          albums: albums,
        ),
    ]..sort((a, b) => _compare(a.name, b.name));
  }

  Artist? artist(String id) => artists.where((a) => a.id == id).firstOrNull;

  SearchResults search(String query) {
    final wanted = query.trim().toLowerCase();
    bool fits(String text) => text.toLowerCase().contains(wanted);
    return SearchResults(
      songs: [
        for (final song in _downloads.songs)
          if (fits(song.title) || fits(song.artist) || fits(song.album)) song,
      ].take(50).toList(),
      albums: albums.where((a) => fits(a.name) || fits(a.artist)).toList(),
      artists: artists.where((a) => fits(a.name)).toList(),
    );
  }

  static int _compare(String a, String b) =>
      a.toLowerCase().compareTo(b.toLowerCase());

  static int _byTrack(Song a, Song b) {
    final disc = (a.disc ?? 1).compareTo(b.disc ?? 1);
    return disc != 0 ? disc : (a.track ?? 0).compareTo(b.track ?? 0);
  }
}
