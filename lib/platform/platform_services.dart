import 'dart:io';

import 'package:flutter/foundation.dart' show ValueListenable;

/// What the app needs from the operating system beyond Flutter and the audio
/// engine. Each platform has its own implementation.
abstract interface class PlatformServices {
  /// Where settings and the queue are kept.
  Directory get dataDirectory;

  /// Where files that can be downloaded again are kept.
  Directory get cacheDirectory;

  /// A PEM file with the authorities that the user added to the system's
  /// trusted list, or null when there are none.
  String? get extraAuthorities;

  /// The app's own version.
  String get version;

  /// Whether it is used with fingers: larger targets, long presses in place of
  /// right clicks, and the system's own volume.
  bool get isTouch;

  /// Whether it is a TV, used with a remote control: there is always something
  /// in focus, and holding OK does what a right click does.
  bool get isTv;

  /// The space that the system's window buttons take in the top left corner.
  double get windowButtonsWidth;

  /// Whether the system's menu bar already handles the app's shortcuts.
  bool get menuHandlesShortcuts;

  /// The default limit of the cover cache, in megabytes.
  int get defaultCoverCacheMegabytes;

  SecretStore get secrets;

  /// Whether the connection is one that the user may pay for by the megabyte.
  ValueListenable<bool> get mobileData;

  /// Fires when the system has moved to another network.
  Stream<void> get networkChanges;

  /// Tells the system what goes on without the window: music, or downloads
  /// with a text about their progress.
  void updateWork({required bool playing, String? downloading});

  /// Commands chosen in the system's menu bar.
  Stream<MenuCommand> get menuCommands;

  /// Tells the menu bar what makes sense now. While the user types, arrow
  /// shortcuts must move the cursor and not skip tracks.
  void updateMenu({required bool signedIn, required bool typing});

  /// Whether the app can live on next to the clock without its window.
  bool get hasTray;

  /// Whether closing the window hides it there instead of ending the app.
  void setCloseToTray(bool on);

  /// Moves the window with the mouse, which is already down.
  void startWindowDrag();

  /// Does what a double click on a title bar does.
  void titleBarDoubleClick();
}

enum MenuCommand {
  refresh,
  settings,
  search,
  playPause,
  next,
  previous,
  volumeUp,
  volumeDown,
  like,
}

/// The system's store for passwords.
abstract interface class SecretStore {
  /// Returns null when there is no [key].
  Future<String?> read(String key);

  /// Throws [SecretStoreException] when the system refuses.
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

class SecretStoreException implements Exception {
  const SecretStoreException(this.message);

  final String message;

  @override
  String toString() => 'SecretStoreException: $message';
}
