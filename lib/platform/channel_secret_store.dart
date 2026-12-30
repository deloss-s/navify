import 'package:flutter/services.dart';

import 'platform_services.dart';

/// The password store of the system, behind the app's own channel.
class ChannelSecretStore implements SecretStore {
  const ChannelSecretStore(this._channel);

  final MethodChannel _channel;

  Future<String?> _call(String method, Map<String, String> arguments) async {
    try {
      return await _channel.invokeMethod<String>(method, arguments);
    } on PlatformException catch (error) {
      throw SecretStoreException(error.message ?? 'Unknown error');
    }
  }

  @override
  Future<String?> read(String key) => _call('readSecret', {'key': key});

  @override
  Future<void> write(String key, String value) =>
      _call('writeSecret', {'key': key, 'value': value});

  @override
  Future<void> delete(String key) => _call('deleteSecret', {'key': key});
}
