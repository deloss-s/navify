/// What the app needs from Subsonic responses.
///
/// Servers leave out optional fields, so everything except IDs has a
/// fallback. IDs are strings even when they look like numbers.
library;

typedef Json = Map<String, dynamic>;

String _string(Object? value, [String fallback = '']) =>
    value == null ? fallback : '$value';

int? _int(Object? value) => switch (value) {
  num() => value.toInt(),
  String() => int.tryParse(value),
  _ => null,
};

DateTime? _date(Object? value) =>
    value is String ? DateTime.tryParse(value) : null;

/// Reads a list that may be missing, or a bare object when it has one entry.
List<T> listOf<T>(Object? value, T Function(Json) parse) => switch (value) {
  List() => [for (final item in value.whereType<Json>()) parse(item)],
  Json() => [parse(value)],
  _ => [],
};

class Song {
  const Song({
    required this.id,
    required this.title,
    this.artist = '',
    this.artistId,
    this.album = '',
    this.albumId,
    this.coverArt,
    this.duration = Duration.zero,
    this.track,
    this.disc,
    this.bitRate,
    this.starred = false,
  });

  factory Song.fromJson(Json json) => Song(
    id: _string(json['id']),
    title: _string(json['title'], 'Unknown title'),
    artist: _string(json['displayArtist'] ?? json['artist']),
    artistId: json['artistId'] == null ? null : _string(json['artistId']),
    album: _string(json['album']),
    albumId: json['albumId'] == null ? null : _string(json['albumId']),
    coverArt: json['coverArt'] == null ? null : _string(json['coverArt']),
    duration: Duration(seconds: _int(json['duration']) ?? 0),
    track: _int(json['track']),
    disc: _int(json['discNumber']),
    bitRate: _int(json['bitRate']),
    starred: json['starred'] != null,
  );

  final String id;
  final String title;
  final String artist;
  final String? artistId;
  final String album;
  final String? albumId;
  final String? coverArt;
  final Duration duration;
  final int? track;
  final int? disc;

  /// In kbps.
  final int? bitRate;
  final bool starred;

  /// The same shape as the server's, so that [Song.fromJson] reads it back.
  Json toJson() => {
    'id': id,
    'title': title,
    'artist': artist,
    'artistId': ?artistId,
    'album': album,
    'albumId': ?albumId,
    'coverArt': ?coverArt,
    'duration': duration.inSeconds,
    'track': ?track,
    'discNumber': ?disc,
    'bitRate': ?bitRate,
    if (starred) 'starred': '',
  };
}

class Album {
  const Album({
    required this.id,
    required this.name,
    this.artist = '',
    this.artistId,
    this.coverArt,
    this.year,
    this.created,
    this.songCount = 0,
    this.duration = Duration.zero,
    this.starred = false,
    this.songs = const [],
  });

  factory Album.fromJson(Json json) => Album(
    id: _string(json['id']),
    name: _string(json['name'] ?? json['album'], 'Unknown album'),
    artist: _string(json['displayArtist'] ?? json['artist']),
    artistId: json['artistId'] == null ? null : _string(json['artistId']),
    coverArt: json['coverArt'] == null ? null : _string(json['coverArt']),
    year: switch (_int(json['year'])) {
      0 => null,
      final year => year,
    },
    created: _date(json['created']),
    songCount: _int(json['songCount']) ?? 0,
    duration: Duration(seconds: _int(json['duration']) ?? 0),
    starred: json['starred'] != null,
    songs: listOf(json['song'], Song.fromJson),
  );

  final String id;
  final String name;
  final String artist;
  final String? artistId;
  final String? coverArt;
  final int? year;
  final DateTime? created;
  final int songCount;
  final Duration duration;
  final bool starred;
  final List<Song> songs;

  /// The same album with only [songs] in it.
  Album withSongs(List<Song> songs) => Album(
    id: id,
    name: name,
    artist: artist,
    artistId: artistId,
    coverArt: coverArt,
    year: year,
    created: created,
    songCount: songs.length,
    duration: _length(songs),
    starred: starred,
    songs: songs,
  );

  /// The same shape as the server's.
  Json toJson() => {
    'id': id,
    'name': name,
    'artist': artist,
    'artistId': ?artistId,
    'coverArt': ?coverArt,
    'year': ?year,
    'created': ?created?.toIso8601String(),
    'songCount': songCount,
    'duration': duration.inSeconds,
    if (starred) 'starred': '',
    'song': [for (final song in songs) song.toJson()],
  };
}

Duration _length(List<Song> songs) =>
    songs.fold(Duration.zero, (sum, song) => sum + song.duration);

class Artist {
  const Artist({
    required this.id,
    required this.name,
    this.coverArt,
    this.albumCount = 0,
    this.starred = false,
    this.albums = const [],
  });

  factory Artist.fromJson(Json json) => Artist(
    id: _string(json['id']),
    name: _string(json['name'], 'Unknown artist'),
    coverArt: json['coverArt'] == null ? null : _string(json['coverArt']),
    albumCount: _int(json['albumCount']) ?? 0,
    starred: json['starred'] != null,
    albums: listOf(json['album'], Album.fromJson),
  );

  final String id;
  final String name;
  final String? coverArt;
  final int albumCount;
  final bool starred;
  final List<Album> albums;
}

class ArtistInfo {
  const ArtistInfo({this.biography = '', this.similar = const []});

  factory ArtistInfo.fromJson(Json json) => ArtistInfo(
    // Biographies come from Last.fm with a trailing HTML link.
    biography: _string(json['biography'])
        .replaceAll(RegExp(r'<a [^>]*>.*?</a>\.?', dotAll: true), '')
        .replaceAll(RegExp('<[^>]+>'), '')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&amp;', '&')
        .trim(),
    similar: [
      // The server also names artists that are not in the library.
      for (final artist in listOf(json['similarArtist'], Artist.fromJson))
        if (artist.id.isNotEmpty && artist.id != '-1') artist,
    ],
  );

  final String biography;
  final List<Artist> similar;
}

/// Stands between the ID of a cover and its version, which only the app uses.
const coverVersionMark = '#';

class Playlist {
  const Playlist({
    required this.id,
    required this.name,
    this.comment = '',
    this.owner = '',
    this.readOnly = false,
    this.coverArt,
    this.created,
    this.changed,
    this.songCount = 0,
    this.duration = Duration.zero,
    this.songs = const [],
  });

  factory Playlist.fromJson(Json json) => Playlist(
    id: _string(json['id']),
    name: _string(json['name'], 'Untitled playlist'),
    comment: _string(json['comment']),
    owner: _string(json['owner']),
    readOnly: json['readonly'] == true,
    // The server keeps the ID when the picture changes. With the time of the
    // change it is never mistaken for the old one.
    coverArt: switch (json['coverArt']) {
      null => null,
      // From [toJson], which keeps the version.
      final String id when id.contains(coverVersionMark) => id,
      final id => '$id$coverVersionMark${json['changed'] ?? ''}',
    },
    created: _date(json['created']),
    changed: _date(json['changed']),
    songCount: _int(json['songCount']) ?? 0,
    duration: Duration(seconds: _int(json['duration']) ?? 0),
    songs: listOf(json['entry'], Song.fromJson),
  );

  final String id;
  final String name;
  final String comment;
  final String owner;
  final bool readOnly;
  final String? coverArt;
  final DateTime? created;
  final DateTime? changed;
  final int songCount;
  final Duration duration;
  final List<Song> songs;

  /// The same playlist with only [songs] in it.
  Playlist withSongs(List<Song> songs) => Playlist(
    id: id,
    name: name,
    comment: comment,
    owner: owner,
    readOnly: readOnly,
    coverArt: coverArt,
    created: created,
    changed: changed,
    songCount: songs.length,
    duration: _length(songs),
    songs: songs,
  );

  /// The same shape as the server's.
  Json toJson() => {
    'id': id,
    'name': name,
    'comment': comment,
    'owner': owner,
    'readonly': readOnly,
    'coverArt': ?coverArt,
    'created': ?created?.toIso8601String(),
    'changed': ?changed?.toIso8601String(),
    'songCount': songCount,
    'duration': duration.inSeconds,
    'entry': [for (final song in songs) song.toJson()],
  };

  bool isOwnedBy(String user) =>
      owner.isEmpty || owner.toLowerCase() == user.toLowerCase();

  /// The server refuses changes to smart playlists and to those of others.
  bool isEditableBy(String user) => !readOnly && isOwnedBy(user);

  /// A read-only playlist of one's own is a smart one (`.nsp`). The API has no
  /// field that says so.
  bool isSmartFor(String user) => readOnly && isOwnedBy(user);
}

class Genre {
  const Genre({required this.name, this.songCount = 0});

  factory Genre.fromJson(Json json) => Genre(
    name: _string(json['value'] ?? json['name']),
    songCount: _int(json['songCount']) ?? 0,
  );

  final String name;
  final int songCount;
}

class SearchResults {
  const SearchResults({
    this.songs = const [],
    this.albums = const [],
    this.artists = const [],
  });

  factory SearchResults.fromJson(Json json) => SearchResults(
    songs: listOf(json['song'], Song.fromJson),
    albums: listOf(json['album'], Album.fromJson),
    artists: listOf(json['artist'], Artist.fromJson),
  );

  final List<Song> songs;
  final List<Album> albums;
  final List<Artist> artists;

  bool get isEmpty => songs.isEmpty && albums.isEmpty && artists.isEmpty;
}

class Starred {
  const Starred({this.songs = const []});

  factory Starred.fromJson(Json json) =>
      Starred(songs: listOf(json['song'], Song.fromJson));

  final List<Song> songs;
}

class LyricLine {
  const LyricLine(this.text, [this.start]);

  final String text;

  /// Null in lyrics without timing.
  final Duration? start;
}

class Lyrics {
  const Lyrics(this.lines, {this.synced = false});

  /// Picks the synced version when the server has several.
  static Lyrics? fromJson(Json json) {
    final versions = listOf(json['structuredLyrics'], (version) {
      final synced = version['synced'] == true;
      final offset = _int(version['offset']) ?? 0;
      return Lyrics(
        listOf(version['line'], (line) {
          final start = _int(line['start']);
          return LyricLine(
            _string(line['value']),
            // A positive offset makes the lyrics appear sooner.
            synced && start != null
                ? Duration(milliseconds: start - offset)
                : null,
          );
        }),
        synced: synced,
      );
    }).where((lyrics) => lyrics.lines.isNotEmpty).toList();
    if (versions.isEmpty) return null;
    return versions.firstWhere((v) => v.synced, orElse: () => versions.first);
  }

  final List<LyricLine> lines;
  final bool synced;

  /// The index of the line being sung at [position], or -1 before the first.
  int lineAt(Duration position) =>
      lines.lastIndexWhere((l) => l.start != null && l.start! <= position);
}
