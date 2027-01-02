import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../state/session.dart';
import '../../state/ui_state.dart';
import '../shell.dart';
import '../theme.dart';
import '../widgets/cover.dart';
import 'remote.dart';
import 'tv_player.dart';

/// Everything after signing in, on a TV: a menu at the top and the page.
class TvShell extends ConsumerStatefulWidget {
  const TvShell({super.key});

  static const menuHeight = 68.0;

  @override
  ConsumerState<TvShell> createState() => _TvShellState();
}

class _TvShellState extends ConsumerState<TvShell> {
  final _page = FocusScopeNode(debugLabel: 'Page');
  final _menu = FocusScopeNode(debugLabel: 'Menu');
  final _tabs = {
    for (final tab in _Menu.tabs) tab.$1: FocusNode(debugLabel: tab.$3),
  };
  late final StreamSubscription<void> _started;

  /// Where the focus was on pages that are left, by their keys in the history.
  final _places = <int, Offset>{};

  /// Whether the page was there before. Then the focus goes where it was, and
  /// not to the start.
  bool _returning = false;
  bool _playerOpen = false;

  @override
  void initState() {
    super.initState();
    _started = ref.read(playerProvider).started.listen((_) => _openPlayer());
    _watchFocus();
  }

  @override
  void dispose() {
    unawaited(_started.cancel());
    _menu.dispose();
    _page.dispose();
    for (final node in _tabs.values) {
      node.dispose();
    }
    super.dispose();
  }

  Future<void> _openPlayer() async {
    if (_playerOpen || !mounted) return;
    _playerOpen = true;
    await showTvPlayer(context);
    _playerOpen = false;
  }

  /// Without a focus a remote control can do nothing. Looks after every frame,
  /// because pages load their content and throw it away whenever they like.
  void _watchFocus() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!mounted) return;
    _watchFocus();
    // After those that ask for the focus themselves.
    scheduleMicrotask(_findFocus);
  });

  void _findFocus() {
    if (!mounted || ModalRoute.isCurrentOf(context) == false) return;
    if (_menu.hasFocus ? _menu.hasPrimaryFocus : !_page.hasFocus) {
      _page.requestFocus();
    }
    if (!_returning && !_page.hasPrimaryFocus) return;
    final nodes = _page.traversalDescendants.toList();
    if (nodes.isEmpty) return;
    _returning = false;
    final place = _places[ref.read(historyProvider).key];
    if (place == null) {
      FocusTraversalGroup.of(context)
          .findFirstFocus(_page, ignoreCurrentFocus: true)
          ?.requestFocus();
      return;
    }
    double distance(FocusNode node) =>
        (node.rect.center - place).distanceSquared;
    nodes.reduce((a, b) => distance(b) < distance(a) ? b : a).requestFocus();
  }

  void _leave(History? left) {
    final node = FocusManager.instance.primaryFocus;
    if (left != null && node != null && _page.hasFocus && node != _page) {
      _places[left.key] = node.rect.center;
    }
  }

  void _onHistory(History? before, History now) {
    if (before?.key == now.key) return;
    _leave(before);
    _places.removeWhere((key, _) => !now.entries.any((e) => e.$1 == key));
    _returning = _places.containsKey(now.key);
    // The new page is there after this frame.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _page.requestFocus();
    });
  }

  bool _onEdge(TraversalDirection direction) {
    if (_menu.hasFocus) {
      if (direction == TraversalDirection.down) _page.requestFocus();
      return true;
    }
    // Flutter would look for something above or below.
    if (direction == TraversalDirection.left ||
        direction == TraversalDirection.right) {
      return true;
    }
    if (direction != TraversalDirection.up) return false;
    final focus = FocusManager.instance.primaryFocus;
    final scroll = focus?.context == null
        ? null
        : Scrollable.maybeOf(focus!.context!, axis: Axis.vertical)?.position;
    if (scroll != null && scroll.pixels > 0) {
      // Text was scrolled past what is in focus: back to it first.
      if (focus!.rect.bottom < TvShell.menuHeight) return false;
      unawaited(
        scroll.animateTo(
          0,
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOut,
        ),
      );
    }
    final page = ref.read(historyProvider).page.runtimeType;
    _tabs.entries
        .firstWhere(
          (tab) => tab.key.runtimeType == page,
          // Pages without an entry of their own.
          orElse: () => _tabs.entries.firstWhere((tab) => tab.key is HomePage),
        )
        .value
        .requestFocus();
    return true;
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(historyProvider, _onHistory);
    final history = ref.watch(historyProvider);
    return PopScope(
      canPop: !history.canGoBack,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) ref.read(historyProvider.notifier).back();
      },
      child: Scaffold(
        backgroundColor: AppColors.surface,
        body: RemoteEdges(
          onEdge: _onEdge,
          child: Column(
            children: [
              FocusScope(
                node: _menu,
                child: _Menu(
                  page: history.page,
                  nodes: _tabs,
                  onPlayer: _openPlayer,
                  onLeave: _page.requestFocus,
                ),
              ),
              Expanded(
                child: ClipRect(
                  child: FocusScope(
                    node: _page,
                    autofocus: true,
                    child: const CurrentPage(),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Menu extends ConsumerWidget {
  const _Menu({
    required this.page,
    required this.nodes,
    required this.onPlayer,
    required this.onLeave,
  });

  static const tabs = [
    (SearchPage(), Icons.search_rounded, 'Search'),
    (HomePage(), Icons.home_rounded, 'Home'),
    (LibraryPage(), Icons.library_music_rounded, 'Your Library'),
    (SettingsPage(), Icons.settings_rounded, 'Settings'),
  ];

  final AppPage page;

  final Map<AppPage, FocusNode> nodes;
  final VoidCallback onPlayer;
  final VoidCallback onLeave;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final song = ref.watch(playerProvider.select((player) => player.current));
    final offline = ref.watch(sessionProvider.select((s) => s.offline));
    final history = ref.read(historyProvider.notifier);
    return Material(
      color: AppColors.background,
      child: Container(
        height: TvShell.menuHeight,
        // The labels are in line with the page.
        padding: EdgeInsets.symmetric(horizontal: context.gutter - 14),
        child: Row(
          spacing: 6,
          children: [
            for (final (tab, icon, label) in tabs)
              _Entry(
                icon: Icon(icon, size: 22),
                label: label,
                selected: tab.runtimeType == page.runtimeType,
                focusNode: nodes[tab],
                onPress: () {
                  history.openTab(tab);
                  // Also when that page is open already.
                  onLeave();
                },
              ),
            const Spacer(),
            if (offline)
              _Entry(
                icon: const Icon(Icons.cloud_off_rounded, size: 22),
                label: 'Offline',
                detail: 'Press to try again',
                onPress: ref.read(sessionProvider.notifier).refresh,
              ),
            if (song != null)
              _Entry(
                icon: Cover(song.coverArt, size: 36),
                label: song.title,
                detail: 'Now playing',
                onPress: onPlayer,
              ),
          ],
        ),
      ),
    );
  }
}

class _Entry extends StatelessWidget {
  const _Entry({
    required this.icon,
    required this.label,
    required this.onPress,
    this.detail,
    this.selected = false,
    this.focusNode,
  });

  final Widget icon;
  final String label;
  final String? detail;
  final bool selected;
  final FocusNode? focusNode;
  final VoidCallback onPress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return Pressable(
      focusNode: focusNode,
      onPress: onPress,
      builder: (context, {required focused}) {
        final color = focused
            ? AppColors.background
            : selected
            ? context.accent
            : AppColors.textMuted;
        return Container(
          height: 48,
          padding: EdgeInsets.fromLTRB(detail == null ? 14 : 8, 0, 14, 0),
          decoration: BoxDecoration(
            color: focused ? AppColors.text : null,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            children: [
              IconTheme.merge(
                data: IconThemeData(color: color),
                child: icon,
              ),
              const SizedBox(width: 10),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 150),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.titleSmall!.copyWith(color: color),
                    ),
                    if (detail != null)
                      Text(
                        detail!,
                        maxLines: 1,
                        style: theme.bodySmall!.copyWith(color: color),
                      ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
