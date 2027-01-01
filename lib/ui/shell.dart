import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../data/settings.dart';
import '../state/library.dart';
import '../state/ui_state.dart';
import 'pages/artist_page.dart';
import 'pages/collection_pages.dart';
import 'pages/home_page.dart';
import 'pages/search_page.dart';
import 'pages/settings_page.dart';
import 'phone/compact_shell.dart';
import 'phone/mini_player.dart';
import 'player_bar.dart';
import 'side_panel.dart';
import 'sidebar.dart';
import 'theme.dart';
import 'top_bar.dart';
import 'tv/tv_library.dart';
import 'tv/tv_shell.dart';

/// Everything after signing in. In a wide window the library, the page and the
/// queue are side by side, with the player below. A narrow one gets the
/// [CompactShell], a TV the [TvShell]. Folding a phone switches between the
/// first two on the same page.
class Shell extends ConsumerWidget {
  const Shell({super.key});

  static const _collapsedWidth = 72.0;

  /// When the page would get narrower than this, the right panel covers it.
  static const _minPageWidth = 440.0;
  static const _gap = 8.0;

  /// Keeps the state of the library when the layout changes.
  static final libraryKey = GlobalKey(debugLabel: 'Library');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    // Loading these brings downloads up to date, so they stay loaded.
    final (playlists, liked) = ref.watch(
      downloadsProvider.select(
        (d) => (d.playlists.isNotEmpty, d.liked != null),
      ),
    );
    if (playlists) ref.listen(playlistsProvider, (_, _) {});
    if (liked) ref.listen(starredProvider, (_, _) {});
    if (context.isTv) return const TvShell();
    if (!context.isTouch) return _wide(context, ref, settings);
    final history = ref.watch(historyProvider);
    final compact = context.isCompact;
    final panelCovers = !compact && settings.panelOpen;
    return PopScope(
      canPop: !history.canGoBack && !panelCovers,
      onPopInvokedWithResult: (popped, _) {
        if (popped) return;
        panelCovers
            ? ref
                  .read(sidePanelProvider.notifier)
                  .toggle(ref.read(sidePanelProvider))
            : ref.read(historyProvider.notifier).back();
      },
      child: compact ? const CompactShell() : _wide(context, ref, settings),
    );
  }

  Widget _wide(BuildContext context, WidgetRef ref, Settings settings) {
    final change = ref.read(settingsProvider.notifier).change;
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            const TopBar(),
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final sidebar = settings.sidebarCollapsed
                      ? _collapsedWidth
                      : settings.sidebarWidth;
                  final room = constraints.maxWidth - sidebar - 4 * _gap;
                  final overlay = room - settings.panelWidth < _minPageWidth;
                  final panel = !settings.panelOpen
                      ? null
                      : SizedBox(
                          width: settings.panelWidth,
                          child: const _Pane(child: SidePanelView()),
                        );
                  final panelEdge = _Edge(
                    label: 'Resize the right panel',
                    onDrag: (delta) => change(
                      (s) => s.copyWith(
                        panelWidth: (s.panelWidth - delta).clamp(
                          Settings.minPanelWidth,
                          Settings.maxPanelWidth,
                        ),
                      ),
                    ),
                  );
                  return Row(
                    children: [
                      const SizedBox(width: _gap),
                      SizedBox(
                        width: sidebar,
                        child: _Pane(
                          child: Sidebar(
                            key: libraryKey,
                            collapsed: settings.sidebarCollapsed,
                          ),
                        ),
                      ),
                      if (settings.sidebarCollapsed)
                        const SizedBox(width: _gap)
                      else
                        _Edge(
                          label: 'Resize the library',
                          onDrag: (delta) => change(
                            (s) => s.copyWith(
                              sidebarWidth: (s.sidebarWidth + delta).clamp(
                                Settings.minSidebarWidth,
                                Settings.maxSidebarWidth,
                              ),
                            ),
                          ),
                        ),
                      Expanded(
                        child: Stack(
                          children: [
                            const Positioned.fill(
                              child: _Pane(child: CurrentPage()),
                            ),
                            if (overlay && panel != null)
                              Positioned(
                                top: 0,
                                bottom: 0,
                                right: 0,
                                child: Row(
                                  children: [
                                    panelEdge,
                                    DecoratedBox(
                                      decoration: const BoxDecoration(
                                        boxShadow: [
                                          BoxShadow(
                                            blurRadius: 24,
                                            color: Color(0x99000000),
                                          ),
                                        ],
                                      ),
                                      child: panel,
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ),
                      if (!overlay && panel != null) ...[panelEdge, panel],
                      const SizedBox(width: _gap),
                    ],
                  );
                },
              ),
            ),
            if (context.isTouch)
              const MiniPlayer(wide: true)
            else
              const PlayerBar(),
          ],
        ),
      ),
    );
  }
}

/// The page that the history points at.
class CurrentPage extends ConsumerWidget {
  const CurrentPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final history = ref.watch(historyProvider);
    final key = history.key;
    return KeyedSubtree(
      key: ValueKey(key),
      child: switch (history.page) {
        LibraryPage() when context.isTv => TvLibraryView(storageKey: key),
        HomePage() || LibraryPage() => HomeView(storageKey: key),
        SearchPage() => SearchView(storageKey: key),
        SettingsPage() => const SettingsView(),
        DownloadsPage() => DownloadsView(storageKey: key),
        LikedPage() => LikedView(storageKey: key),
        AlbumPage(:final id) => AlbumView(id, storageKey: key),
        ArtistPage(:final id) => ArtistView(id, storageKey: key),
        PlaylistPage(:final id) => PlaylistView(id, storageKey: key),
        GenrePage(:final name) => GenreView(name, storageKey: key),
      },
    );
  }
}

class _Pane extends StatelessWidget {
  const _Pane({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Material(
    color: AppColors.surface,
    borderRadius: BorderRadius.circular(10),
    clipBehavior: Clip.antiAlias,
    child: child,
  );
}

/// The gap between two panes, which can be dragged.
class _Edge extends StatefulWidget {
  const _Edge({required this.label, required this.onDrag});

  final String label;
  final ValueChanged<double> onDrag;

  @override
  State<_Edge> createState() => _EdgeState();
}

class _EdgeState extends State<_Edge> {
  bool _active = false;

  @override
  Widget build(BuildContext context) => Semantics(
    label: widget.label,
    child: MouseRegion(
      cursor: SystemMouseCursors.resizeColumn,
      onEnter: (_) => setState(() => _active = true),
      onExit: (_) => setState(() => _active = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onHorizontalDragUpdate: (details) => widget.onDrag(details.delta.dx),
        child: SizedBox(
          width: Shell._gap,
          height: double.infinity,
          child: Center(
            child: Container(
              width: 2,
              margin: const EdgeInsets.symmetric(vertical: 10),
              color: _active ? AppColors.textMuted : null,
            ),
          ),
        ),
      ),
    ),
  );
}
