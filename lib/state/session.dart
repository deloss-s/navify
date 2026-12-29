import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../api/api_error.dart';
import '../api/server_config.dart';
import '../api/subsonic_client.dart';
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

  SubsonicClient? _client;

  /// Completes when the server has answered the first request.
  Future<void>? _connected;
  Timer? _reconnect;
  Duration _pause = _firstPause;

  AppServices get _services => ref.read(servicesProvider);

  @override
  Session build() {
    ref.onDispose(() => _reconnect?.cancel());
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
    return warning;
  }

  /// Forgets the user: password, queue, covers and unsent listens.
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
      final connected = _connected ??= client.connect();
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
    state = Session(config: state.config, epoch: state.epoch + 1);
    unawaited(_services.scrobbler.flush());
    if (_services.player.isWaiting) unawaited(_services.player.retry());
  }

  SubsonicClient _newClient(ServerConfig config) =>
      SubsonicClient(config, httpClient: ref.read(httpClientProvider)());

  void _use(SubsonicClient client) {
    _client?.close();
    _client = client;
    _connected = null;
    _services.library.client = client;
  }
}
