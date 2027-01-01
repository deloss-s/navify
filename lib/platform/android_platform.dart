import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'channel_secret_store.dart';
import 'platform_services.dart';

/// Android, through android/app/src/main/kotlin/…/PlatformChannel.kt.
class AndroidPlatform implements PlatformServices {
  AndroidPlatform._(this._start)
    : _mobileData = ValueNotifier(
        _start['tv'] != true && _start['mobileData'] == true,
      ) {
    _channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'mobileData':
          // Settings for it are on phones only.
          _mobileData.value = !isTv && call.arguments == true;
        case 'networkChanged':
          _networkChanges.add(null);
      }
    });
  }

  static Future<AndroidPlatform> create() async => AndroidPlatform._(
    (await _channel.invokeMapMethod<String, Object?>('start'))!,
  );

  static const _channel = MethodChannel('navify/platform');

  final Map<String, Object?> _start;
  final ValueNotifier<bool> _mobileData;
  final _networkChanges = StreamController<void>.broadcast();

  @override
  Directory get dataDirectory => Directory(_start['data']! as String);

  @override
  Directory get cacheDirectory => Directory(_start['cache']! as String);

  @override
  String? get extraAuthorities => _start['authorities'] as String?;

  @override
  String get version => _start['version'] as String? ?? '';

  @override
  bool get isTouch => !isTv;

  @override
  bool get isTv => _start['tv'] == true;

  @override
  double get windowButtonsWidth => 0;

  @override
  bool get menuHandlesShortcuts => false;

  @override
  int get defaultCoverCacheMegabytes => 200;

  @override
  SecretStore get secrets => const ChannelSecretStore(_channel);

  @override
  ValueListenable<bool> get mobileData => _mobileData;

  @override
  Stream<void> get networkChanges => _networkChanges.stream;

  @override
  void updateWork({required bool playing, String? downloading}) =>
      _channel.invokeMethod('updateWork', {
        'playing': playing,
        'downloading': downloading,
      });

  // Android has neither a menu bar nor windows to move.

  @override
  Stream<MenuCommand> get menuCommands => const Stream.empty();

  @override
  void updateMenu({required bool signedIn, required bool typing}) {}

  @override
  bool get hasTray => false;

  @override
  void setCloseToTray(bool on) {}

  @override
  void startWindowDrag() {}

  @override
  void titleBarDoubleClick() {}
}
