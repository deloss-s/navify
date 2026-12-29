import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../api/models.dart';

/// A small JSON document on disk. Writes are atomic and never overlap.
class JsonFile {
  JsonFile(this._file);

  final File _file;
  Json? _pending;
  Future<void>? _writing;

  /// Returns an empty object when the file is missing or damaged.
  Json read() {
    try {
      final content = jsonDecode(_file.readAsStringSync());
      return content is Json ? content : {};
    } on Object {
      return {};
    }
  }

  /// Saves [content]. Of several quick calls only the last one is written.
  Future<void> write(Json content) {
    _pending = content;
    return _writing ??= _writeAll().whenComplete(() => _writing = null);
  }

  Future<void> _writeAll() async {
    while (_pending != null) {
      final content = _pending!;
      _pending = null;
      final temporary = File('${_file.path}.tmp');
      try {
        await temporary.writeAsString(jsonEncode(content), flush: true);
        await temporary.rename(_file.path);
      } on FileSystemException {
        // A full disk must not stop the music.
      }
    }
  }

  Future<void> delete() async {
    _pending = null;
    await _writing;
    if (_file.existsSync()) await _file.delete();
  }
}
