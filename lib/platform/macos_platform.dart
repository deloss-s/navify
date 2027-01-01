import 'dart:async';
import 'dart:io';

import 'package:flutter/animation.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'channel_secret_store.dart';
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
  bool get isTouch => false;

  @override
  bool get isTv => false;

  @override
  double get windowButtonsWidth => 84;

  @override
  bool get menuHandlesShortcuts => true;

  @override
  int get defaultCoverCacheMegabytes => 500;

  @override
  SecretStore get secrets => const ChannelSecretStore(_channel);

  @override
  ValueListenable<bool> get mobileData => const AlwaysStoppedAnimation(false);

  @override
  Stream<void> get networkChanges => const Stream.empty();

  /// macOS lets the app work with its window closed as it is.
  @override
  void updateWork({required bool playing, String? downloading}) {}

  @override
  Stream<MenuCommand> get menuCommands => _commands.stream;

  @override
  void updateMenu({required bool signedIn, required bool typing}) => _channel
      .invokeMethod('updateMenu', {'signedIn': signedIn, 'typing': typing});

  @override
  bool get hasTray => false;

  @override
  void setCloseToTray(bool on) {}

  @override
  void startWindowDrag() => _channel.invokeMethod('startDrag');

  @override
  void titleBarDoubleClick() => _channel.invokeMethod('titleBarDoubleClick');
}
