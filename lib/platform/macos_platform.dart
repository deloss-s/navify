import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

import 'platform_services.dart';

/// macOS, through macos/Runner/PlatformChannel.swift.
class MacosPlatform implements PlatformServices {
  MacosPlatform._(this._start) {
    _channel.setMethodCallHandler((call) async {
      final command = MenuCommand.values.asNameMap()[call.arguments];
      if (call.method == 'menu' && command != null) _commands.add(command);
    });
  }

  static Future<MacosPlatform> create() async => MacosPlatform._(
    (await _channel.invokeMapMethod<String, String?>('start'))!,
  );

  static const _channel = MethodChannel('navify/platform');

  final Map<String, String?> _start;
  final _commands = StreamController<MenuCommand>.broadcast();

  @override
  Directory get dataDirectory => Directory(_start['data']!);

  @override
  Directory get cacheDirectory => Directory(_start['cache']!);

  @override
  String? get extraAuthorities => _start['authorities'];

  @override
  String get version => _start['version'] ?? '';

  @override
  double get windowButtonsWidth => 84;

  @override
  bool get menuHandlesShortcuts => true;

  @override
  int get defaultCoverCacheMegabytes => 500;

  @override
  SecretStore get secrets => const _Keychain(_channel);

  @override
  Stream<MenuCommand> get menuCommands => _commands.stream;

  @override
  void updateMenu({required bool signedIn, required bool typing}) => _channel
      .invokeMethod('updateMenu', {'signedIn': signedIn, 'typing': typing});

  @override
  void startWindowDrag() => _channel.invokeMethod('startDrag');

  @override
  void titleBarDoubleClick() => _channel.invokeMethod('titleBarDoubleClick');
}

class _Keychain implements SecretStore {
  const _Keychain(this._channel);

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
