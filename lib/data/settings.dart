import '../api/models.dart';
import '../api/subsonic_client.dart';

enum ReplayGainMode {
  off('Off'),
  track('Track'),
  album('Album');

  const ReplayGainMode(this.label);

  final String label;
}

/// What the user chose, plus the sizes of the panels.
class Settings {
  const Settings({
    this.quality = Quality.original,
    this.mobileQuality = Quality.original,
    this.downloadOnMobile = false,
    this.replayGain = ReplayGainMode.off,
    required this.coverCacheMegabytes,
    this.volume = 1,
    this.sidebarWidth = 280,
    this.sidebarCollapsed = false,
    this.panelWidth = 320,
    this.panelOpen = true,
    this.tvQueue = true,
    this.libraryGrid = false,
    this.libraryColumns,
    this.accent = defaultAccent,
    this.downloadQuality = Quality.original,
    this.playlistOrder = const [],
    this.hiddenPlaylists = const {},
    this.closeToTray = false,
  });

  factory Settings.fromJson(
    Json json, {
    required int defaultCacheMegabytes,
    bool defaultPanelOpen = true,
  }) {
    T byName<T extends Enum>(List<T> values, Object? name) =>
        values.asNameMap()[name] ?? values.first;
    double number(Object? value, double fallback, double min, double max) =>
        value is num ? value.toDouble().clamp(min, max) : fallback;
    Iterable<String> strings(Object? value) =>
        value is List ? value.whereType<String>() : const [];
    return Settings(
      quality: byName(Quality.values, json['quality']),
      mobileQuality: byName(Quality.values, json['mobileQuality']),
      downloadOnMobile: json['downloadOnMobile'] == true,
      replayGain: byName(ReplayGainMode.values, json['replayGain']),
      coverCacheMegabytes: number(
        json['coverCacheMegabytes'],
        defaultCacheMegabytes.toDouble(),
        50,
        10000,
      ).round(),
      volume: number(json['volume'], 1, 0, 1),
      sidebarWidth: number(
        json['sidebarWidth'],
        280,
        minSidebarWidth,
        maxSidebarWidth,
      ),
      sidebarCollapsed: json['sidebarCollapsed'] == true,
      panelWidth: number(json['panelWidth'], 320, minPanelWidth, maxPanelWidth),
      panelOpen: json['panelOpen'] is bool
          ? json['panelOpen'] as bool
          : defaultPanelOpen,
      tvQueue: json['tvQueue'] != false,
      libraryGrid: json['libraryGrid'] == true,
      libraryColumns: columnChoices.contains(json['libraryColumns'])
          ? json['libraryColumns'] as int
          : null,
      downloadQuality: byName(Quality.values, json['downloadQuality']),
      accent: json['accent'] is int ? json['accent'] as int : defaultAccent,
      playlistOrder: [...strings(json['playlistOrder'])],
      hiddenPlaylists: {...strings(json['hiddenPlaylists'])},
      closeToTray: json['closeToTray'] == true,
    );
  }

  static const defaultAccent = 0xFFFF8F6B;
  static const columnChoices = [2, 3, 4];
  static const minSidebarWidth = 220.0;
  static const maxSidebarWidth = 420.0;
  static const minPanelWidth = 260.0;
  static const maxPanelWidth = 480.0;

  final Quality quality;

  /// In place of [quality] over mobile data.
  final Quality mobileQuality;
  final bool downloadOnMobile;
  final ReplayGainMode replayGain;
  final int coverCacheMegabytes;

  /// From 0 to 1.
  final double volume;
  final double sidebarWidth;
  final bool sidebarCollapsed;
  final double panelWidth;
  final bool panelOpen;

  /// Whether the player on a TV has the queue next to it.
  final bool tvQueue;
  final bool libraryGrid;

  /// Covers in a row of the library. Null until the user chooses.
  final int? libraryColumns;

  /// Applies to songs downloaded from then on.
  final Quality downloadQuality;

  /// The main color, as 0xAARRGGBB.
  final int accent;

  /// IDs of playlists in the order the user gave them. Navidrome has no place
  /// for this, nor for the hidden ones.
  final List<String> playlistOrder;
  final Set<String> hiddenPlaylists;

  /// Whether the app stays in the tray when its window is closed.
  final bool closeToTray;

  Quality qualityFor({required bool mobileData}) =>
      mobileData ? mobileQuality : quality;

  Json toJson() => {
    'quality': quality.name,
    'mobileQuality': mobileQuality.name,
    'downloadOnMobile': downloadOnMobile,
    'replayGain': replayGain.name,
    'coverCacheMegabytes': coverCacheMegabytes,
    'volume': volume,
    'sidebarWidth': sidebarWidth,
    'sidebarCollapsed': sidebarCollapsed,
    'panelWidth': panelWidth,
    'panelOpen': panelOpen,
    'tvQueue': tvQueue,
    'libraryGrid': libraryGrid,
    'libraryColumns': libraryColumns,
    'accent': accent,
    'downloadQuality': downloadQuality.name,
    'playlistOrder': playlistOrder,
    'hiddenPlaylists': [...hiddenPlaylists],
    'closeToTray': closeToTray,
  };

  Settings copyWith({
    Quality? quality,
    Quality? mobileQuality,
    bool? downloadOnMobile,
    ReplayGainMode? replayGain,
    int? coverCacheMegabytes,
    double? volume,
    double? sidebarWidth,
    bool? sidebarCollapsed,
    double? panelWidth,
    bool? panelOpen,
    bool? tvQueue,
    bool? libraryGrid,
    int? libraryColumns,
    int? accent,
    Quality? downloadQuality,
    List<String>? playlistOrder,
    Set<String>? hiddenPlaylists,
    bool? closeToTray,
  }) => Settings(
    quality: quality ?? this.quality,
    mobileQuality: mobileQuality ?? this.mobileQuality,
    downloadOnMobile: downloadOnMobile ?? this.downloadOnMobile,
    replayGain: replayGain ?? this.replayGain,
    coverCacheMegabytes: coverCacheMegabytes ?? this.coverCacheMegabytes,
    volume: volume ?? this.volume,
    sidebarWidth: sidebarWidth ?? this.sidebarWidth,
    sidebarCollapsed: sidebarCollapsed ?? this.sidebarCollapsed,
    panelWidth: panelWidth ?? this.panelWidth,
    panelOpen: panelOpen ?? this.panelOpen,
    tvQueue: tvQueue ?? this.tvQueue,
    libraryGrid: libraryGrid ?? this.libraryGrid,
    libraryColumns: libraryColumns ?? this.libraryColumns,
    accent: accent ?? this.accent,
    downloadQuality: downloadQuality ?? this.downloadQuality,
    playlistOrder: playlistOrder ?? this.playlistOrder,
    hiddenPlaylists: hiddenPlaylists ?? this.hiddenPlaylists,
    closeToTray: closeToTray ?? this.closeToTray,
  );
}
