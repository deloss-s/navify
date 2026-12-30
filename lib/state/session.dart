import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../api/api_error.dart';
import '../api/models.dart';
import '../api/server_config.dart';
import '../api/subsonic_client.dart';
import '../data/downloads.dart';
import '../platform/platform_services.dart';
import 'app_services.dart';

final servicesProvider = Provider<AppServices>(
  (ref) => throw UnimplementedError('Set in main'),
);

/// Makes connections. Tests replace it.
final httpClientProvider = Provider<http.Client Function()>(
  (ref) => http.Client.new,
);

class Session {
  const Session({
    this.config,
    this.offline = false,
    this.epoch = 0,
    this.message,
  });

  /// Null when signed out.
  final ServerConfig? config;
  final bool offline;

  /// Grows when everything from the server should be loaded again.
  final int epoch;

  /// Why the user has to sign in again.
  final String? message;

  bool get signedIn => config != null;
  String get username => config?.username ?? '';
}

final sessionProvider = NotifierProvider<SessionNotifier, Session>(
  SessionNotifier.new,
);

/// The saved sign-in, read before the first frame.
final savedConfigProvider = Provider<ServerConfig?>((ref) => null);

class SessionNotifier extends Notifier<Session> {
  static const _firstPause = Duration(seconds: 1);
  static const _longestPause = Duration(minutes: 1);

  /// Without an answer in this time downloaded music is shown.
  static const _patience = Duration(seconds: 5);

  SubsonicClient? _client;

  /// Completes when the server has answered the first request.
  Future<void>? _connected;
  Timer? _reconnect;
  Duration _pause = _firstPause;

  AppServices get _services => ref.read(servicesProvider);

  @override
  Session build() {
    ref.onDispose(() => _reconnect?.cancel());
    final networks = _services.platform.networkChanges.listen((_) {
      if (state.offline) refresh();
    });
    ref.onDispose(networks.cancel);
    final saved = ref.read(savedConfigProvider);
    if (saved == null) return const Session();
    _use(_newClient(saved));
    unawaited(Future.microtask(_start));
    return Session(config: saved);
  }

  /// Signs in. Throws [ApiError] when the server refuses. Returns a warning
  /// when the password could not be saved.
  Future<String?> signIn(ServerConfig config) async {
    final client = _newClient(config);
    try {
      await client.connect();
    } on Object {
      client.close();
      rethrow;
    }
    String? warning;
    try {
      await _services.credentials.save(config);
    } on SecretStoreException {
      warning =
          'The system password store is not available. You will have to sign '
          'in again next time.';
    }
    _use(client);
    _connected = Future.value();
    state = Session(config: config, epoch: state.epoch + 1);
    _services.downloads.resume();
    unawaited(_services.downloads.deleteOthers());
    return warning;
  }

  /// Forgets the user: password, queue, covers, downloads and unsent listens.
  /// With a [message] it was not the user's wish, and downloads stay for when
  /// they are back.
  Future<void> signOut({String? message}) async {
    _reconnect?.cancel();
    if (message == null && !state.offline) {
      await _services.scrobbler.flush().timeout(
        const Duration(seconds: 3),
        onTimeout: () {},
      );
    }
    state = Session(epoch: state.epoch + 1, message: message);
    await _services.player.reset();
    _client?.close();
    _client = null;
    _services.library.client = null;
    message == null
        ? await _services.downloads.clear()
        : _services.downloads.close();
    await _services.scrobbler.clear();
    await _services.covers.clear();
    try {
      await _services.credentials.clear();
    } on SecretStoreException {
      // Nothing can be read from there either.
    }
  }

  /// Runs a request once the server is known to accept the password. Of many
  /// requests at the start only one can fail to sign in this way: Navidrome
  /// blocks those who try too often.
  Future<T> run<T>(Future<T> Function(SubsonicClient client) request) async {
    final client = _client;
    if (client == null) throw const ApiError(ApiErrorKind.cancelled);
    try {
      final connected = _connected ??= client.connect().timeout(
        _patience,
        onTimeout: () => throw const ApiError(ApiErrorKind.unreachable),
      );
      try {
        await connected;
      } on ApiError {
        // The next request may try again.
        if (identical(_connected, connected)) _connected = null;
        rethrow;
      }
      return await request(client);
    } on ApiError catch (error) {
      if (identical(client, _client)) _onError(error);
      rethrow;
    }
  }

  /// Loads everything again.
  void refresh() {
    if (state.offline) {
      _pause = _firstPause;
      _tryAgain();
    } else {
      state = Session(config: state.config, epoch: state.epoch + 1);
    }
  }

  Future<void> _start() async {
    try {
      await run((client) async {});
      _services.downloads.resume();
      await _services.scrobbler.flush();
    } on ApiError {
      // The session already shows it.
    }
  }

  void _onError(ApiError error) {
    if (error.kind == ApiErrorKind.badCredentials) {
      unawaited(signOut(message: error.message));
    } else if (error.isNetwork) {
      if (!state.offline) {
        _pause = _firstPause;
        state = Session(
          config: state.config,
          epoch: state.epoch,
          offline: true,
        );
        _services.library.isOffline = true;
        _services.player.preferLocalNext();
      }
      if (_reconnect?.isActive != true) {
        _reconnect = Timer(_pause, _tryAgain);
      }
    }
  }

  Future<void> _tryAgain() async {
    _reconnect?.cancel();
    final client = _client;
    if (client == null) return;
    final attempt = client.connect();
    try {
      await attempt;
    } on ApiError catch (error) {
      if (!identical(client, _client)) return;
      _pause = _pause * 2 > _longestPause ? _longestPause : _pause * 2;
      if (error.isNetwork || error.kind == ApiErrorKind.server) {
        _reconnect = Timer(_pause, _tryAgain);
      } else {
        _onError(error);
      }
      return;
    }
    if (!identical(client, _client)) return;
    _connected = Future.value();
    _services.library.isOffline = false;
    state = Session(config: state.config, epoch: state.epoch + 1);
    _services.downloads.resume();
    unawaited(_services.scrobbler.flush());
    if (_services.player.isWaiting) unawaited(_services.player.retry());
  }

  SubsonicClient _newClient(ServerConfig config) =>
      SubsonicClient(config, httpClient: ref.read(httpClientProvider)());

  void _use(SubsonicClient client) {
    _client?.close();
    _client = client;
    _connected = null;
    _services.library
      ..client = client
      ..isOffline = false;
    _services.downloads
      ..source = _DownloadsInSession(this)
      ..open(client.config);
  }
}

/// Downloads through the session, which then notices when the server is gone
/// or refuses the password.
class _DownloadsInSession implements DownloadSource {
  const _DownloadsInSession(this._session);

  final SessionNotifier _session;

  DownloadSource get _library => _session._services.library;

  @override
  Future<void> downloadSong(Song song, File target, Future<void> abort) =>
      _session.run((_) => _library.downloadSong(song, target, abort));

  @override
  Future<Uint8List> downloadCover(String id, int size) =>
      _session.run((_) => _library.downloadCover(id, size));
}
