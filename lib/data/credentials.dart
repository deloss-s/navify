import 'dart:convert';

import '../api/models.dart';
import '../api/server_config.dart';
import '../platform/platform_services.dart';

/// Remembers the sign-in, all of it in the system's password store.
class CredentialStore {
  const CredentialStore(this._secrets);

  static const _key = 'server';

  final SecretStore _secrets;

  /// Returns null when nobody signed in or the store cannot be read.
  Future<ServerConfig?> load() async {
    try {
      final saved = await _secrets.read(_key);
      if (saved == null) return null;
      final json = jsonDecode(saved) as Json;
      return ServerConfig(
        url: Uri.parse(json['url'] as String),
        username: json['username'] as String,
        password: json['password'] as String,
      );
    } on SecretStoreException {
      return null;
    } on FormatException {
      return null;
    } on TypeError {
      return null;
    }
  }

  Future<void> save(ServerConfig config) => _secrets.write(
    _key,
    jsonEncode({
      'url': '${config.url}',
      'username': config.username,
      'password': config.password,
    }),
  );

  Future<void> clear() => _secrets.delete(_key);
}
