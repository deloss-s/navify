import 'dart:async';

import 'package:flutter/widgets.dart' show FocusNode, immutable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';

import '../data/downloads.dart';
import '../data/settings.dart';
import '../player/player_controller.dart';
import 'session.dart';

final settingsProvider = NotifierProvider<SettingsNotifier, Settings>(
  SettingsNotifier.new,
);

class SettingsNotifier extends Notifier<Settings> {
  Timer? _saving;

  @override
  Settings build() {
    final services = ref.read(servicesProvider);
    final mobileData = services.platform.mobileData;
    mobileData.addListener(_onNetwork);
    ref.onDispose(() => mobileData.removeListener(_onNetwork));
    return services.settings;
  }

  /// Mobile data has a quality of its own, and may be off for downloads.
  void _onNetwork() {
    final services = ref.read(servicesProvider);
    final mobileData = services.platform.mobileData.value;
    unawaited(
      services.player.setQuality(state.qualityFor(mobileData: mobileData)),
    );
    services.downloads.paused = mobileData && !state.downloadOnMobile;
  }

  void change(Settings Function(Settings settings) change) {
    final before = state;
    state = change(state);
    final services = ref.read(servicesProvider);
    if (state.quality != before.quality ||
        state.mobileQuality != before.mobileQuality ||
        state.downloadOnMobile != before.downloadOnMobile) {
      _onNetwork();
    }
    if (state.replayGain != before.replayGain) {
      unawaited(services.player.setReplayGain(state.replayGain));
    }
    if (state.coverCacheMegabytes != before.coverCacheMegabytes) {
      services.covers.maxBytes = state.coverCacheMegabytes * 1024 * 1024;
      unawaited(services.covers.trim());
    }
    services.library.downloadQuality = state.downloadQuality;
    if (state.volume != before.volume) {
      unawaited(services.player.setVolume(state.volume));
    }
    // Sliders and panel edges change many times a second.
    _saving?.cancel();
    _saving = Timer(const Duration(milliseconds: 300), save);
  }

  Future<void> save() async {
    _saving?.cancel();
    await ref.read(servicesProvider).settingsFile.write(state.toJson());
  }
}

final playerProvider = ChangeNotifierProvider<PlayerController>(
  (ref) => ref.read(servicesProvider).player,
);

final downloadsProvider = ChangeNotifierProvider<Downloads>(
  (ref) => ref.read(servicesProvider).downloads,
);

/// A page in the middle of the window.
@immutable
sealed class AppPage {
  const AppPage();
}

class HomePage extends AppPage {
  const HomePage();
}

class SearchPage extends AppPage {
  const SearchPage();
}

/// The library as a page. In a wide window it is always there on the side.
class LibraryPage extends AppPage {
  const LibraryPage();
}

class SettingsPage extends AppPage {
  const SettingsPage();
}

class LikedPage extends AppPage {
  const LikedPage();
}

class DownloadsPage extends AppPage {
  const DownloadsPage();
}

class AlbumPage extends AppPage {
  const AlbumPage(this.id);
  final String id;
}

class ArtistPage extends AppPage {
  const ArtistPage(this.id);
  final String id;
}

class PlaylistPage extends AppPage {
  const PlaylistPage(this.id);
  final String id;
}

class GenrePage extends AppPage {
  const GenrePage(this.name);
  final String name;
}

/// Visited pages, like in a browser. The number of an entry stays the same,
/// so that a page finds its scroll position again.
class History {
  const History(this.entries, this.index);

  final List<(int, AppPage)> entries;
  final int index;

  AppPage get page => entries[index].$2;
  int get key => entries[index].$1;
  bool get canGoBack => index > 0;
  bool get canGoForward => index < entries.length - 1;
}

final historyProvider = NotifierProvider<HistoryNotifier, History>(
  HistoryNotifier.new,
);

class HistoryNotifier extends Notifier<History> {
  static const _limit = 50;
  int _nextKey = 1;

  @override
  History build() {
    ref.watch(sessionProvider.select((session) => session.config));
    return const History([(0, HomePage())], 0);
  }

  void open(AppPage page) {
    if (_same(page, state.page)) return;
    final entries = [
      ...state.entries.take(state.index + 1),
      (_nextKey++, page),
    ];
    final kept = entries.length > _limit
        ? entries.sublist(entries.length - _limit)
        : entries;
    state = History(kept, kept.length - 1);
  }

  /// Goes to a tab of the narrow layout, or an entry of the menu on a TV. From
  /// there the way back leads home and then out of the app. Tabs keep their
  /// scroll positions.
  void openTab(AppPage page) => state = switch (page) {
    HomePage() => const History([(0, HomePage())], 0),
    SearchPage() => const History([(0, HomePage()), (-1, SearchPage())], 1),
    SettingsPage() => const History([(0, HomePage()), (-3, SettingsPage())], 1),
    _ => History([(0, const HomePage()), (-2, page)], 1),
  };

  void back() {
    if (state.canGoBack) state = History(state.entries, state.index - 1);
  }

  void forward() {
    if (state.canGoForward) state = History(state.entries, state.index + 1);
  }

  /// Drops [page] everywhere, for example after a playlist was deleted.
  void forget(AppPage page) {
    final entries = [
      for (final entry in state.entries)
        if (!_same(entry.$2, page)) entry,
    ];
    if (entries.isEmpty) entries.add((_nextKey++, const HomePage()));
    state = History(entries, entries.length - 1);
  }

  static bool _same(AppPage a, AppPage b) => switch ((a, b)) {
    (AlbumPage(:final id), AlbumPage(id: final other)) => id == other,
    (ArtistPage(:final id), ArtistPage(id: final other)) => id == other,
    (PlaylistPage(:final id), PlaylistPage(id: final other)) => id == other,
    (GenrePage(:final name), GenrePage(name: final other)) => name == other,
    _ => a.runtimeType == b.runtimeType,
  };
}

final searchQueryProvider = NotifierProvider<SearchQueryNotifier, String>(
  SearchQueryNotifier.new,
);

class SearchQueryNotifier extends Notifier<String> {
  @override
  String build() {
    ref.watch(sessionProvider.select((session) => session.config));
    return '';
  }

  void set(String query) => state = query;
}

/// The search field in the top bar.
final searchFocusProvider = Provider<FocusNode>((ref) {
  final node = FocusNode(debugLabel: 'Search');
  ref.onDispose(node.dispose);
  return node;
});

enum SidePanel { queue, lyrics }

final sidePanelProvider = NotifierProvider<SidePanelNotifier, SidePanel>(
  SidePanelNotifier.new,
);

class SidePanelNotifier extends Notifier<SidePanel> {
  @override
  SidePanel build() => SidePanel.queue;

  /// Opens [panel], or closes it when it is already open.
  void toggle(SidePanel panel) {
    final settings = ref.read(settingsProvider.notifier);
    final open = ref.read(settingsProvider).panelOpen;
    final close = open && state == panel;
    state = panel;
    if (open == close) {
      settings.change((settings) => settings.copyWith(panelOpen: !close));
    }
  }
}
