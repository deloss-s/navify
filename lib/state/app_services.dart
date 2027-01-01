import 'dart:io';
import 'dart:typed_data';

import '../api/api_error.dart';
import '../api/models.dart';
import '../api/subsonic_client.dart';
import '../data/cover_cache.dart';
import '../data/credentials.dart';
import '../data/downloads.dart';
import '../data/json_file.dart';
import '../data/settings.dart';
import '../platform/platform_services.dart';
import '../player/player_controller.dart';
import '../player/player_engine.dart';
import '../player/scrobbler.dart';

/// The long-lived parts of the app, made once before the first frame.
class AppServices {
  AppServices._({
    required this.platform,
    required this.settingsFile,
    required this.settings,
    required this.credentials,
    required this.covers,
    required this.downloads,
    required this.library,
    required this.scrobbler,
    required this.player,
  });

  factory AppServices.create(PlatformServices platform, PlayerEngine engine) {
    File data(String name) => File('${platform.dataDirectory.path}/$name');
    final settingsFile = JsonFile(data('settings.json'));
    final settings = Settings.fromJson(
      settingsFile.read(),
      defaultCacheMegabytes: platform.defaultCoverCacheMegabytes,
      // On a phone it would cover the page.
      defaultPanelOpen: !platform.isTouch && !platform.isTv,
    );
    final mobileData = platform.mobileData.value;
    final covers = CoverCache(
      Directory('${platform.cacheDirectory.path}/covers'),
      maxBytes: settings.coverCacheMegabytes * 1024 * 1024,
    );
    final downloads = Downloads(
      Directory('${platform.dataDirectory.path}/downloads'),
    )..paused = mobileData && !settings.downloadOnMobile;
    final library = ServerLibrary(covers, downloads)
      ..downloadQuality = settings.downloadQuality;
    final scrobbler = Scrobbler(
      library.scrobble,
      JsonFile(data('scrobbles.json')),
    );
    return AppServices._(
      platform: platform,
      settingsFile: settingsFile,
      settings: settings,
      credentials: CredentialStore(platform.secrets),
      covers: covers,
      downloads: downloads,
      library: library,
      scrobbler: scrobbler,
      player: PlayerController(
        engine: engine,
        source: library,
        scrobbler: scrobbler,
        queueFile: JsonFile(data('queue.json')),
        positionFile: JsonFile(data('position.json')),
        quality: settings.qualityFor(mobileData: mobileData),
        volume: settings.volume,
        replayGain: settings.replayGain,
      ),
    );
  }

  final PlatformServices platform;
  final JsonFile settingsFile;

  /// As they were at the start. The current ones are in `settingsProvider`.
  final Settings settings;
  final CredentialStore credentials;
  final CoverCache covers;
  final Downloads downloads;
  final ServerLibrary library;
  final Scrobbler scrobbler;
  final PlayerController player;
}

/// Connects the player and the covers to whichever server is signed in.
class ServerLibrary implements PlayerSource, DownloadSource {
  ServerLibrary(this._covers, this._downloads);

  /// Covers are downloaded in a few sizes only, so that places which show them
  /// slightly differently share files.
  static const smallCover = 120;
  static const mediumCover = 400;
  static const largeCover = 800;

  /// For the system's player. macOS keeps the last 32 covers there, each blown
  /// up to several times its size: 800 took 500 MB of memory.
  static const systemCover = 256;

  final CoverCache _covers;
  final Downloads _downloads;
  Quality downloadQuality = Quality.original;

  @override
  bool isOffline = false;

  SubsonicClient? client;

  SubsonicClient get _signedIn => client ?? (throw StateError('Signed out'));

  Future<void> scrobble(
    String id, {
    required bool submission,
    DateTime? time,
  }) => _signedIn.scrobble(id, submission: submission, time: time);

  Future<File> cover(String id, int size) async =>
      _downloads.cover(id, size) ?? await _covers.get(id, size, _load);

  @override
  Future<Uint8List> downloadCover(String id, int size) => _load(id, size);

  @override
  Future<void> downloadSong(Song song, File target, Future<void> abort) =>
      _signedIn.download(
        song.id,
        target,
        abort: abort,
        transcodeTo: SubsonicClient.needsTranscoding(song, downloadQuality)
            ? downloadQuality.bitRate
            : null,
      );

  @override
  Uri? localUrl(String id) => _downloads.song(id)?.absolute.uri;

  Future<Uint8List> _load(String id, int size) async {
    final plain = id.split(coverVersionMark).first;
    // Only playlists have a version, and only theirs may take a while.
    if (plain != id) {
      for (final seconds in const [1, 2, 4]) {
        try {
          return await _signedIn.coverArt(plain, size: size);
        } on ApiError catch (error) {
          if (error.kind != ApiErrorKind.notFound) rethrow;
          await Future<void>.delayed(Duration(seconds: seconds));
        }
      }
    }
    return _signedIn.coverArt(plain, size: size);
  }

  @override
  Uri streamUrl(
    String id, {
    int? transcodeTo,
    Duration offset = Duration.zero,
  }) => _signedIn.streamUrl(id, transcodeTo: transcodeTo, offset: offset);

  @override
  bool get canSeekTranscoded => client?.canSeekTranscoded ?? false;

  @override
  Future<String?> coverPath(Song song) async {
    final id = song.coverArt;
    if (id == null) return null;
    try {
      return (await cover(id, systemCover)).path;
    } on Object {
      return null;
    }
  }
}
