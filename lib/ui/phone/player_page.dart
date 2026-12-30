import 'dart:async';
import 'dart:math';
import 'dart:ui' show DisplayFeatureState;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../api/models.dart';
import '../../state/ui_state.dart';
import '../player_bar.dart';
import '../side_panel.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/cover.dart';
import '../widgets/song_menu.dart';

/// Opens the full player from below.
Future<void> showPlayer(BuildContext context) => Navigator.of(context).push(
  PageRouteBuilder<void>(
    settings: const RouteSettings(name: 'player'),
    transitionDuration: const Duration(milliseconds: 260),
    reverseTransitionDuration: const Duration(milliseconds: 200),
    pageBuilder: (_, _, _) => const PlayerPage(),
    transitionsBuilder: (_, animation, _, child) => SlideTransition(
      position: animation.drive(
        Tween(
          begin: const Offset(0, 1),
          end: Offset.zero,
        ).chain(CurveTween(curve: Curves.easeOutCubic)),
      ),
      child: child,
    ),
  ),
);

/// The player over the whole screen. It stays open when the phone is folded or
/// unfolded and takes the shape that fits:
///
/// - upright: the cover above the controls;
/// - wide: the player next to the queue or the lyrics;
/// - low, as a phone on its side: the cover next to the controls;
/// - half folded on a table: the cover on the upper half, the controls on the
///   lower one.
class PlayerPage extends ConsumerStatefulWidget {
  const PlayerPage({super.key});

  @override
  ConsumerState<PlayerPage> createState() => _PlayerPageState();
}

class _PlayerPageState extends ConsumerState<PlayerPage> {
  /// What is shown in place of the cover, or next to it. Null for the cover.
  SidePanel? _panel;

  void _toggle(SidePanel panel) =>
      setState(() => _panel = _panel == panel ? null : panel);

  void _close() {
    if (mounted) Navigator.of(context).popUntil((route) => route.isFirst);
  }

  @override
  Widget build(BuildContext context) {
    // "Go to album" and the like lead to a page under this one.
    ref.listen(historyProvider, (_, _) => _close());
    ref.listen(playerProvider.select((player) => player.current == null), (
      _,
      empty,
    ) {
      if (empty) _close();
    });
    final song = ref.watch(playerProvider.select((player) => player.current));
    if (song == null) return const Scaffold();
    final cover = song.coverArt;
    final tint =
        (cover == null ? null : ref.watch(coverColorProvider(cover)).value) ??
        AppColors.raised;
    return Scaffold(
      body: AnimatedContainer(
        duration: const Duration(milliseconds: 300),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [tint, AppColors.background],
          ),
        ),
        child: GestureDetector(
          onVerticalDragEnd: (details) {
            if ((details.primaryVelocity ?? 0) > 300) _close();
          },
          child: SafeArea(child: _layout(context, song)),
        ),
      ),
    );
  }

  Widget _layout(BuildContext context, Song song) {
    final media = MediaQuery.of(context);
    final fold = media.displayFeatures
        .where((f) => f.state == DisplayFeatureState.postureHalfOpened)
        .firstOrNull
        ?.bounds;
    final cover = _panel == null ? _CoverArt(song) : _panelView(_panel!);

    if (fold != null && fold.width > fold.height) {
      return Column(
        children: [
          SizedBox(
            height: max(0, fold.top - media.padding.top),
            child: Column(
              children: [
                _top(song),
                Expanded(child: cover),
              ],
            ),
          ),
          SizedBox(height: fold.height),
          Expanded(child: Center(child: _controls(song))),
        ],
      );
    }
    final size = media.size;
    if (size.width > size.height && context.isCompact) {
      return Row(
        children: [
          Expanded(child: cover),
          Expanded(
            child: SingleChildScrollView(
              child: Column(children: [_top(song), _controls(song)]),
            ),
          ),
        ],
      );
    }
    if (size.width > size.height) {
      final side = _panel ?? SidePanel.queue;
      return Row(
        children: [
          Expanded(child: _upright(song, _CoverArt(song), shown: side)),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(0, 8, 16, 16),
              child: Material(
                color: const Color(0x66000000),
                borderRadius: BorderRadius.circular(14),
                clipBehavior: Clip.antiAlias,
                child: _panelView(side),
              ),
            ),
          ),
        ],
      );
    }
    return _upright(song, cover);
  }

  Widget _upright(Song song, Widget middle, {SidePanel? shown}) => Column(
    children: [
      _top(song),
      Expanded(child: middle),
      _controls(song, shown: shown),
      const SizedBox(height: 28),
    ],
  );

  Widget _panelView(SidePanel panel) => switch (panel) {
    SidePanel.queue => const QueueView(),
    SidePanel.lyrics => const LyricsView(),
  };

  Widget _top(Song song) {
    final source = ref.watch(playerProvider.select((player) => player.source));
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Row(
        children: [
          IconButton(
            tooltip: 'Close the player',
            onPressed: _close,
            icon: const Icon(
              Icons.keyboard_arrow_down_rounded,
              size: 30,
              color: AppColors.text,
            ),
          ),
          Expanded(
            child: Text(
              source,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleSmall!
                  .copyWith(fontSize: 13),
            ),
          ),
          IconButton(
            tooltip: 'More',
            onPressed: () =>
                unawaited(showSongMenu(context, ref, Offset.zero, [song])),
            icon: const Icon(Icons.more_horiz_rounded, color: AppColors.text),
          ),
        ],
      ),
    );
  }

  Widget _controls(Song song, {SidePanel? shown}) {
    shown ??= _panel;
    final theme = Theme.of(context).textTheme;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 560),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.only(left: 8),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          song.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.headlineSmall,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          song.artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.bodyMedium!.copyWith(
                            color: AppColors.text.withValues(alpha: 0.75),
                          ),
                        ),
                      ],
                    ),
                  ),
                  LikeButton(song.id, liked: song.starred, size: 26),
                ],
              ),
            ),
            const SizedBox(height: 4),
            const SeekBar(),
            const SizedBox(height: 4),
            const PlayerControls(large: true),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                IconButton(
                  tooltip: 'Lyrics',
                  isSelected: shown == SidePanel.lyrics,
                  onPressed: () => _toggle(SidePanel.lyrics),
                  icon: const Icon(Icons.lyrics_outlined),
                ),
                IconButton(
                  tooltip: 'Queue',
                  isSelected: shown == SidePanel.queue,
                  onPressed: () => _toggle(SidePanel.queue),
                  icon: const Icon(Icons.queue_music_rounded),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// The cover, with some air around it. A swipe changes the song.
class _CoverArt extends ConsumerWidget {
  const _CoverArt(this.song);

  final Song song;

  @override
  Widget build(BuildContext context, WidgetRef ref) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onHorizontalDragEnd: (details) {
      final speed = details.primaryVelocity ?? 0;
      final player = ref.read(playerProvider);
      if (speed < -300) unawaited(player.next());
      if (speed > 300) unawaited(player.previous());
    },
    child: Padding(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
      child: LayoutBuilder(
        builder: (context, constraints) => Center(
          child: Cover(
            song.coverArt,
            size: constraints.biggest.shortestSide * 0.83,
            radius: 10,
          ),
        ),
      ),
    ),
  );
}
