import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

typedef CoverLoader = Future<Uint8List> Function(String id, int size);

/// Covers on disk. When they take more than [maxBytes], those not shown for
/// the longest time go first.
class CoverCache {
  CoverCache(this._directory, {required this.maxBytes});

  final Directory _directory;
  int maxBytes;

  /// Name to size, from the least to the most recently used.
  final _entries = <String, int>{};
  final _loading = <String, Future<File>>{};
  Future<void>? _opening;
  int _bytes = 0;

  /// The space in use.
  Future<int> size() async {
    await _open();
    return _bytes;
  }

  /// The cover as a file, downloaded with [load] when it is not here yet.
  Future<File> get(String id, int size, CoverLoader load) async {
    await _open();
    final name = '${sha1.convert(utf8.encode('$id@$size'))}';
    final file = File('${_directory.path}/$name');
    final known = _entries.remove(name);
    if (known != null) {
      if (file.existsSync()) {
        _entries[name] = known;
        // Keeps the order for the next start.
        unawaited(
          file.setLastModified(DateTime.now()).catchError((Object _) {}),
        );
        return file;
      }
      _bytes -= known;
    }
    return _loading[name] ??= _download(file, name, () => load(id, size))
        // A block body: returning the removed future would wait for itself.
        .whenComplete(() {
          _loading.remove(name);
        });
  }

  Future<void> clear() async {
    await _open();
    _entries.clear();
    _bytes = 0;
    await for (final file in _directory.list()) {
      await file.delete().catchError((Object _) => file);
    }
  }

  /// Deletes covers until they fit into [maxBytes].
  Future<void> trim() async {
    while (_bytes > maxBytes && _entries.isNotEmpty) {
      final name = _entries.keys.first;
      _bytes -= _entries.remove(name)!;
      try {
        await File('${_directory.path}/$name').delete();
      } on FileSystemException {
        // Already gone.
      }
    }
  }

  Future<void> _open() => _opening ??= () async {
    await _directory.create(recursive: true);
    final found = <(String, FileStat)>[];
    await for (final entity in _directory.list()) {
      if (entity is! File) continue;
      if (entity.path.endsWith('.part')) {
        await entity.delete();
      } else {
        found.add((entity.uri.pathSegments.last, await entity.stat()));
      }
    }
    found.sort((a, b) => a.$2.modified.compareTo(b.$2.modified));
    for (final (name, stat) in found) {
      _entries[name] = stat.size;
      _bytes += stat.size;
    }
  }();

  Future<File> _download(
    File file,
    String name,
    Future<Uint8List> Function() load,
  ) async {
    final bytes = await load();
    // A half-written cover must never look like a whole one.
    final part = File('${file.path}.part');
    await part.writeAsBytes(bytes);
    await part.rename(file.path);
    _entries[name] = bytes.length;
    _bytes += bytes.length;
    await trim();
    return file;
  }
}
