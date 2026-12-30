import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show ChangeNotifier;

import '../api/api_error.dart';
import '../api/models.dart';
import '../api/server_config.dart';
import 'json_file.dart';

/// Where [Downloads] gets files from. Throws [ApiError] when it cannot.
abstract interface class DownloadSource {
  /// Writes the sound of [song] into [target]. Completing [abort] stops it.
  Future<void> downloadSong(Song song, File target, Future<void> abort);
  Future<Uint8List> downloadCover(String id, int size);
}

/// Music kept on this computer to be played without the server.
///
/// The user keeps playlists, albums, liked songs and single songs. Each file
/// is stored once, whatever it belongs to, and deleted when nothing needs it.
class Downloads extends ChangeNotifier {
  Downloads(this._root);

  /// Covers are kept in two sizes, for lists and for pages.
  static const smallCover = 256;
  static const largeCover = 800;
  static const _parallel = 2;

  /// Has a folder for each account: IDs mean nothing to another server.
  final Directory _root;

  /// Null when signed out.
  DownloadSource? source;

  Directory? _folder;
  JsonFile? _index;

  Map<String, Playlist> _playlists = {};
  Map<String, Album> _albums = {};
  List<Song>? _liked;
  Map<String, Song> _single = {};

  /// Everything the above needs, by ID.
  Map<String, Song> _wanted = {};
  final _ready = <String>{};
  final _failed = <String>{};

  /// Songs being downloaded, and what stops them.
  final _active = <String, Completer<void>>{};
  int _workers = 0;
  bool _paused = false;
  int _parts = 0;

  /// Covers that the server does not have.
  final _missingCovers = <String>{};
  bool _disposed = false;
  final _problems = StreamController<String>.broadcast();

  Map<String, Playlist> get playlists => _playlists;
  Map<String, Album> get albums => _albums;

  /// Null when liked songs are not kept.
  List<Song>? get liked => _liked;

  /// Songs on this computer, in the order they were asked for.
  Iterable<Song> get songs =>
      _wanted.values.where((song) => _ready.contains(song.id));
  int get readyCount => _ready.length;
  int get totalCount => _wanted.length;

  /// Messages for the user.
  Stream<String> get problems => _problems.stream;

  bool get isRunning => _active.isNotEmpty;

  /// Whether to wait for a better network. What is on its way starts again
  /// later.
  bool get paused => _paused;
  set paused(bool value) {
    if (value == _paused) return;
    _paused = value;
    if (value) {
      for (final abort in _active.values) {
        abort.complete();
      }
      _active.clear();
      _notify();
    } else {
      resume();
    }
  }

  bool isReady(String songId) => _ready.contains(songId);
  bool isFailed(String songId) => _failed.contains(songId);
  bool isWanted(String songId) => _wanted.containsKey(songId);

  /// Whether the song was asked for by itself.
  bool isSingle(String songId) => _single.containsKey(songId);

  /// The sound of a downloaded song.
  File? song(String id) => _ready.contains(id) ? _file('s', id) : null;

  /// The cover from here, or null when it was not downloaded.
  File? cover(String id, int size) {
    if (_folder == null) return null;
    final file = _file(
      size <= smallCover ? 'c$smallCover' : 'c$largeCover',
      id,
    );
    return file.existsSync() ? file : null;
  }

  // What to keep

  void keepPlaylist(Playlist playlist) =>
      _change(() => _playlists[playlist.id] = playlist);
  void keepAlbum(Album album) => _change(() => _albums[album.id] = album);
  void keepLiked(List<Song> songs) => _change(() => _liked = songs);
  void keepSongs(List<Song> songs) => _change(() {
    for (final song in songs) {
      _single[song.id] = song;
    }
  });

  void removePlaylist(String id) => _change(() => _playlists.remove(id));
  void removeAlbum(String id) => _change(() => _albums.remove(id));
  void removeLiked() => _change(() => _liked = null);
  void removeSongs(Iterable<String> ids) =>
      _change(() => ids.toList().forEach(_single.remove));

  void removeAll() => _change(() {
    _playlists = {};
    _albums = {};
    _liked = null;
    _single = {};
  });

  /// Follows a change on the server, if the playlist is kept.
  void updatePlaylist(Playlist now) {
    final kept = _playlists[now.id];
    if (kept != null && !_same(kept.toJson(), now.toJson())) keepPlaylist(now);
  }

  void updateAlbum(Album now) {
    final kept = _albums[now.id];
    if (kept != null && !_same(kept.toJson(), now.toJson())) keepAlbum(now);
  }

  void updateLiked(List<Song> now) {
    final kept = _liked;
    if (kept != null && !_same(_songs(kept), _songs(now))) keepLiked(now);
  }

  // Life

  /// Reads what is kept for [account]. Downloading starts with [resume].
  void open(ServerConfig account) {
    close();
    final folder = Directory('${_root.path}/${_nameOf(account)}');
    try {
      folder.createSync(recursive: true);
    } on FileSystemException {
      return; // The app works without downloads too.
    }
    _folder = folder;
    final index = _index = JsonFile(File('${folder.path}/index.json'));
    final saved = index.read();
    _playlists = {
      for (final playlist in listOf(saved['playlists'], Playlist.fromJson))
        playlist.id: playlist,
    };
    _albums = {
      for (final album in listOf(saved['albums'], Album.fromJson))
        album.id: album,
    };
    _liked = saved['liked'] == null
        ? null
        : listOf(saved['liked'], Song.fromJson);
    _single = {
      for (final song in listOf(saved['songs'], Song.fromJson)) song.id: song,
    };
    _collect();
    final names = _clean(parts: true);
    _ready.addAll(_wanted.keys.where((id) => names.contains(_name('s', id))));
    _notify();
  }

  /// Stops and forgets the account, but leaves the files.
  void close() {
    for (final abort in _active.values) {
      abort.complete();
    }
    _active.clear();
    _folder = null;
    _index = null;
    _playlists = {};
    _albums = {};
    _liked = null;
    _single = {};
    _wanted = {};
    _ready.clear();
    _failed.clear();
    _missingCovers.clear();
    _notify();
  }

  /// Stops and deletes the files of the account.
  Future<void> clear() async {
    final folder = _folder;
    final index = _index;
    close();
    await index?.delete();
    if (folder != null) await _delete(folder);
  }

  /// Deletes what other accounts have left here.
  Future<void> deleteOthers() async {
    if (!_root.existsSync()) return;
    final own = _folder == null ? null : _nameIn(_folder!);
    await for (final entity in _root.list()) {
      if (_nameIn(entity) != own) await _delete(entity);
    }
  }

  /// Goes on with what is missing, also with what failed before.
  void resume() {
    _failed.clear();
    _work();
    _notify();
  }

  /// The space in use.
  Future<int> size() async {
    final folder = _folder;
    if (folder == null) return 0;
    var bytes = 0;
    await for (final entity in folder.list()) {
      final stat = await entity.stat();
      if (stat.type == FileSystemEntityType.file) bytes += stat.size;
    }
    return bytes;
  }

  @override
  void dispose() {
    close();
    _disposed = true;
    unawaited(_problems.close());
    super.dispose();
  }

  // Inside

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void _change(void Function() change) {
    final index = _index;
    if (index == null) return;
    change();
    _collect();
    _ready.removeWhere((id) => !_wanted.containsKey(id));
    for (final id in _active.keys.toList()) {
      if (!_wanted.containsKey(id)) _active.remove(id)!.complete();
    }
    unawaited(
      index.write({
        'playlists': [for (final item in _playlists.values) item.toJson()],
        'albums': [for (final item in _albums.values) item.toJson()],
        if (_liked case final liked?) 'liked': _songs(liked),
        'songs': _songs(_single.values),
      }),
    );
    _clean();
    resume();
  }

  void _collect() => _wanted = {
    for (final songs in [
      for (final playlist in _playlists.values) playlist.songs,
      for (final album in _albums.values) album.songs,
      ?_liked,
      _single.values,
    ])
      for (final song in songs) song.id: song,
  };

  /// Covers of the collections and of the songs.
  Set<String> get _covers => {
    for (final playlist in _playlists.values) ?playlist.coverArt,
    for (final album in _albums.values) ?album.coverArt,
    for (final song in _wanted.values) ?song.coverArt,
  };

  /// Deletes files that nothing needs, and unfinished ones if [parts].
  /// Returns the names of the others.
  Set<String> _clean({bool parts = false}) {
    final needed = {
      'index.json',
      'index.json.tmp',
      for (final id in _wanted.keys) _name('s', id),
      for (final id in _covers) ...[
        _name('c$smallCover', id),
        _name('c$largeCover', id),
      ],
    };
    final names = <String>{};
    for (final entity in _folder!.listSync()) {
      final name = _nameIn(entity);
      if (needed.contains(name) || !parts && name.contains('.part')) {
        names.add(name);
      } else {
        try {
          entity.deleteSync(recursive: true);
        } on FileSystemException {
          // Tried again next time.
        }
      }
    }
    return names;
  }

  void _work() {
    if (_folder == null || source == null || _paused) return;
    while (_workers < _parallel) {
      unawaited(_worker());
    }
  }

  Future<void> _worker() async {
    _workers++;
    try {
      do {
        if (!await _downloadSongs()) return;
        await _downloadCovers();
        // Something new may have come while the covers were loading.
      } while (_nextSong() != null);
    } finally {
      _workers--;
    }
  }

  Song? _nextSong() => _folder == null || _paused
      ? null
      : _wanted.values
            .where(
              (song) =>
                  !_ready.contains(song.id) &&
                  !_failed.contains(song.id) &&
                  !_active.containsKey(song.id),
            )
            .firstOrNull;

  /// Returns false when there is no point in going on for now.
  Future<bool> _downloadSongs() async {
    while (true) {
      final song = _nextSong();
      if (song == null) return true;
      final abort = _active[song.id] = Completer<void>();
      bool stopped() => abort.isCompleted;
      try {
        await _download(song, abort);
        if (!stopped()) _ready.add(song.id);
      } on ApiError catch (error) {
        if (stopped()) continue;
        // The session calls [resume] once the server is back.
        if (error.isNetwork || error.kind == ApiErrorKind.badCredentials) {
          return false;
        }
        _failed.add(song.id);
      } on FileSystemException {
        if (stopped()) continue;
        _problems.add(
          'Downloads stopped: a file could not be written. Is the disk full?',
        );
        return false;
      } finally {
        if (!stopped()) {
          _active.remove(song.id);
          _notify();
        }
      }
    }
  }

  Future<void> _download(Song song, Completer<void> abort) async {
    // Before the sound, whose presence means that the song is complete.
    if (song.coverArt case final id?) await _downloadCover(id);
    if (abort.isCompleted || _folder == null) return;
    final file = _file('s', song.id);
    final part = File('${file.path}.part${_parts++}');
    try {
      await source!.downloadSong(song, part, abort.future);
      if (!abort.isCompleted) await part.rename(file.path);
    } finally {
      if (part.existsSync()) await _delete(part);
    }
  }

  /// Covers of playlists and albums, which no song has.
  Future<void> _downloadCovers() async {
    try {
      for (final id in _covers) {
        if (_folder == null || _paused) return;
        await _downloadCover(id);
      }
    } on ApiError {
      // Tried again with the next change or connection.
    } on FileSystemException {
      // Not worth a message of its own.
    }
  }

  Future<void> _downloadCover(String id) async {
    if (_missingCovers.contains(id)) return;
    for (final size in const [smallCover, largeCover]) {
      if (_folder == null || source == null) return;
      final file = _file('c$size', id);
      if (file.existsSync()) continue;
      try {
        final bytes = await source!.downloadCover(id, size);
        // Written at once, so that half a cover never looks like a whole one.
        if (file.parent.existsSync() && _folder?.path == file.parent.path) {
          file.writeAsBytesSync(bytes);
        }
      } on ApiError catch (error) {
        if (error.isNetwork) rethrow;
        _missingCovers.add(id);
        return;
      }
    }
  }

  File _file(String kind, String id) =>
      File('${_folder!.path}/${_name(kind, id)}');

  static String _name(String kind, String id) =>
      '$kind-${sha1.convert(utf8.encode(id))}';

  static String _nameOf(ServerConfig account) =>
      '${sha1.convert(utf8.encode('${account.url} ${account.username}'))}';

  /// The last part of a path. Whole paths are no good for comparing: Windows
  /// lists files with other separators than the app uses.
  static String _nameIn(FileSystemEntity entity) =>
      entity.uri.pathSegments.lastWhere((part) => part.isNotEmpty);

  static List<Json> _songs(Iterable<Song> songs) => [
    for (final song in songs) song.toJson(),
  ];

  static bool _same(Object a, Object b) => jsonEncode(a) == jsonEncode(b);

  static Future<void> _delete(FileSystemEntity entity) async {
    try {
      await entity.delete(recursive: true);
    } on FileSystemException {
      // Already gone.
    }
  }
}
