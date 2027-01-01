import 'dart:async';
import 'dart:io';

import 'package:flutter/animation.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'channel_secret_store.dart';
import 'platform_services.dart';

/// Windows, through windows/runner/platform_channel.cpp.
class WindowsPlatform implements PlatformServices {
  WindowsPlatform._(this._start) {
    _channel.setMethodCallHandler((call) async {
      final command = MenuCommand.values.asNameMap()[call.arguments];
      if (call.method == 'menu' && command != null) _commands.add(command);
    });
  }

  static Future<WindowsPlatform> create() async => WindowsPlatform._(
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

  /// The window has a title bar of its own, above the app.
  @override
  double get windowButtonsWidth => 8;

  @override
  bool get menuHandlesShortcuts => false;

  @override
  int get defaultCoverCacheMegabytes => 500;

  @override
  SecretStore get secrets => const ChannelSecretStore(_channel);

  @override
  ValueListenable<bool> get mobileData => const AlwaysStoppedAnimation(false);

  @override
  Stream<void> get networkChanges => const Stream.empty();

  /// Windows lets the app work with its window hidden as it is.
  @override
  void updateWork({required bool playing, String? downloading}) {}

  /// Commands from the menu of the tray icon.
  @override
  Stream<MenuCommand> get menuCommands => _commands.stream;

  @override
  void updateMenu({required bool signedIn, required bool typing}) =>
      _channel.invokeMethod('updateMenu', {'signedIn': signedIn});

  @override
  bool get hasTray => true;

  @override
  void setCloseToTray(bool on) =>
      _channel.invokeMethod('setCloseToTray', {'on': on});

  @override
  void startWindowDrag() {}

  @override
  void titleBarDoubleClick() {}
}
