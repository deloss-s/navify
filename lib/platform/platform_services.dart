import 'dart:io';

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

  /// The space that the system's window buttons take in the top left corner.
  double get windowButtonsWidth;

  /// Whether the system's menu bar already handles the app's shortcuts.
  bool get menuHandlesShortcuts;

  /// The default limit of the cover cache, in megabytes.
  int get defaultCoverCacheMegabytes;

  SecretStore get secrets;

  /// Commands chosen in the system's menu bar.
  Stream<MenuCommand> get menuCommands;

  /// Tells the menu bar what makes sense now. While the user types, arrow
  /// shortcuts must move the cursor and not skip tracks.
  void updateMenu({required bool signedIn, required bool typing});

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
