import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../api/models.dart';
import '../../player/play_queue.dart';
import '../../state/library.dart';
import '../../state/ui_state.dart';
import '../format.dart';
import '../player_bar.dart';
import '../side_panel.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/cover.dart';
import '../widgets/song_menu.dart';
import 'remote.dart';
import 'tv_song_row.dart';

/// Opens the player over everything else.
Future<void> showTvPlayer(BuildContext context) => Navigator.of(context).push(
  PageRouteBuilder<void>(
    settings: const RouteSettings(name: 'player'),
    transitionDuration: const Duration(milliseconds: 200),
    reverseTransitionDuration: const Duration(milliseconds: 150),
    pageBuilder: (_, _, _) => const TvPlayer(),
    transitionsBuilder: (_, animation, _, child) =>
        FadeTransition(opacity: animation, child: child),
  ),
);

/// The player on the left, and the queue or the lyrics on the right, as on the
/// inner screen of a foldable phone.
class TvPlayer extends ConsumerStatefulWidget {
  const TvPlayer({super.key});

  @override
  ConsumerState<TvPlayer> createState() => _TvPlayerState();
}

class _TvPlayerState extends ConsumerState<TvPlayer> {
  // A scope for each side, so that the arrows do not wander between them.
  final _left = FocusScopeNode(debugLabel: 'Player');
  final _right = FocusScopeNode(debugLabel: 'Queue or lyrics');
  final _lyricsButton = FocusNode(debugLabel: 'Lyrics button');
  final _current = FocusNode(debugLabel: 'The song that plays');
  final _scroll = ScrollController();
  SidePanel _panel = SidePanel.queue;

  @override
  void dispose() {
    _left.dispose();
    _right.dispose();
    _lyricsButton.dispose();
    _current.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _show(SidePanel panel) => setState(() => _panel = panel);

  /// Goes to the song that plays, at the top of the queue.
  void _toCurrent() {
    if (!mounted || _panel != SidePanel.queue) return;
    if (_scroll.hasClients) _scroll.jumpTo(0);
    _current.requestFocus();
  }

  void _close() {
    if (mounted) Navigator.of(context).popUntil((route) => route.isFirst);
  }

  bool _fromLeft(TraversalDirection direction) {
    if (direction == TraversalDirection.right &&
        _right.traversalDescendants.isNotEmpty) {
      if (_right.focusedChild == null && _panel == SidePanel.queue) {
        _toCurrent();
      } else {
        _right.requestFocus();
      }
    }
    // Nothing else is outside.
    return true;
  }

  bool _fromRight(TraversalDirection direction) {
    if (direction == TraversalDirection.left) _left.requestFocus();
    return true;
  }

  @override
  Widget build(BuildContext context) {
    // "Go to album" and the like lead to a page under this one.
    ref.listen(historyProvider, (_, _) => _close());
    ref.listen(playerProvider.select((player) => player.currentItem?.uid), (
      _,
      now,
    ) {
      if (now == null) return _close();
      // The row in focus may be the one that plays now, and gone from its
      // place.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _right.hasPrimaryFocus) _toCurrent();
      });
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
        padding: const EdgeInsets.fromLTRB(40, 28, 32, 28),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [tint, AppColors.background],
          ),
        ),
        child: Row(
          children: [
            Expanded(
              child: RemoteEdges(
                onEdge: _fromLeft,
                child: FocusScope(
                  node: _left,
                  autofocus: true,
                  child: _player(song),
                ),
              ),
            ),
            const SizedBox(width: 32),
            Expanded(
              child: RemoteEdges(
                onEdge: _fromRight,
                child: FocusScope(
                  node: _right,
                  child: Material(
                    color: const Color(0x66000000),
                    borderRadius: BorderRadius.circular(14),
                    clipBehavior: Clip.antiAlias,
                    child: switch (_panel) {
                      SidePanel.queue => Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        child: _Queue(
                          current: _current,
                          scroll: _scroll,
                          onJump: _toCurrent,
                        ),
                      ),
                      SidePanel.lyrics => Padding(
                        padding: const EdgeInsets.all(12),
                        child: _Lyrics(song: song, button: _lyricsButton),
                      ),
                    },
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _player(Song song) {
    final theme = Theme.of(context).textTheme;
    return Column(
      children: [
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) => Center(
              child: Cover(
                song.coverArt,
                size: constraints.biggest.shortestSide,
                radius: 10,
              ),
            ),
          ),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    song.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.headlineSmall!.copyWith(fontSize: 24),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    song.artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.bodyMedium!.copyWith(
                      fontSize: 16,
                      color: AppColors.text.withValues(alpha: 0.75),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            LikeButton(song.id, liked: song.starred, size: 26),
          ],
        ),
        const SizedBox(height: 10),
        const TvSeekBar(),
        const SizedBox(height: 8),
        const SizedBox(width: 340, child: PlayerControls(large: true)),
        const SizedBox(height: 6),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            IconButton(
              focusNode: _lyricsButton,
              tooltip: 'Lyrics',
              isSelected: _panel == SidePanel.lyrics,
              onPressed: () => _show(
                _panel == SidePanel.lyrics ? SidePanel.queue : SidePanel.lyrics,
              ),
              icon: const Icon(Icons.lyrics_outlined),
            ),
            IconButton(
              tooltip: 'More',
              onPressed: () =>
                  unawaited(showSongMenu(context, ref, Offset.zero, [song])),
              icon: const Icon(Icons.more_horiz_rounded),
            ),
            IconButton(
              tooltip: 'Queue',
              isSelected: _panel == SidePanel.queue,
              onPressed: () {
                _show(SidePanel.queue);
                // It is there after this frame.
                WidgetsBinding.instance.addPostFrameCallback(
                  (_) => _toCurrent(),
                );
              },
              icon: const Icon(Icons.queue_music_rounded),
            ),
          ],
        ),
      ],
    );
  }
}

class _Queue extends ConsumerWidget {
  const _Queue({
    required this.current,
    required this.scroll,
    required this.onJump,
  });

  /// The focus of the song that plays.
  final FocusNode current;
  final ScrollController scroll;

  /// Called once another song of the queue plays.
  final VoidCallback onJump;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final player = ref.watch(playerProvider);
    final playing = player.currentItem;
    if (playing == null) return const SizedBox();
    Widget title(String text) => SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 14, 12, 6),
        child: Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.bodySmall!.copyWith(
            fontWeight: FontWeight.w600,
            color: AppColors.text.withValues(alpha: 0.75),
          ),
        ),
      ),
    );
    Widget row(QueueItem item, {FocusNode? focusNode}) => TvSongRow(
      // The first row stays and shows another song.
      key: focusNode == null ? ValueKey(item.uid) : null,
      focusNode: focusNode,
      song: item.song,
      onPress: () {
        if (focusNode != null) return unawaited(player.togglePlay());
        unawaited(player.jumpTo(item.uid));
        WidgetsBinding.instance.addPostFrameCallback((_) => onJump());
      },
      onHold: () => unawaited(
        showSongMenu(
          context,
          ref,
          Offset.zero,
          [item.song],
          removeLabel: 'Remove from queue',
          onRemove: focusNode == null
              ? () => player.removeFromQueue(item.uid)
              : null,
        ),
      ),
    );
    Widget list(List<QueueItem> items) => SliverFixedExtentList.builder(
      itemExtent: TvSongRow.height,
      itemCount: items.length,
      itemBuilder: (_, index) => row(items[index]),
    );
    return CustomScrollView(
      controller: scroll,
      slivers: [
        title('Now playing'),
        SliverToBoxAdapter(
          child: SizedBox(
            height: TvSongRow.height,
            child: row(playing, focusNode: current),
          ),
        ),
        if (player.manual.isNotEmpty) ...[
          title('Next in queue'),
          list(player.manual),
        ],
        if (player.upcoming.isNotEmpty) ...[
          title(player.source.isEmpty ? 'Next' : 'Next from: ${player.source}'),
          list(player.upcoming),
        ],
        const SliverPadding(padding: EdgeInsets.only(bottom: 12)),
      ],
    );
  }
}

/// Lyrics with times follow the song. Others scroll with the arrows.
class _Lyrics extends ConsumerStatefulWidget {
  const _Lyrics({required this.song, required this.button});

  final Song song;

  /// The button that opened them.
  final FocusNode button;

  @override
  ConsumerState<_Lyrics> createState() => _LyricsState();
}

class _LyricsState extends ConsumerState<_Lyrics> {
  final _scroll = ScrollController();
  final _focus = FocusNode(debugLabel: 'Lyrics');

  /// Whether the focus has moved here once. After that the user decides.
  bool _offered = false;

  @override
  void dispose() {
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final step = switch (event.logicalKey) {
      LogicalKeyboardKey.arrowUp => -140.0,
      LogicalKeyboardKey.arrowDown => 140.0,
      _ => 0.0,
    };
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    if (step == 0 || !_scroll.hasClients) {
      if (event.logicalKey != LogicalKeyboardKey.arrowLeft) {
        return KeyEventResult.ignored;
      }
      widget.button.requestFocus();
      return KeyEventResult.handled;
    }
    final position = _scroll.position;
    if (step > 0 && position.pixels >= position.maxScrollExtent) {
      widget.button.requestFocus();
      return KeyEventResult.handled;
    }
    unawaited(
      position.animateTo(
        (position.pixels + step).clamp(0, position.maxScrollExtent),
        duration: const Duration(milliseconds: 150),
        curve: Curves.easeOut,
      ),
    );
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final lyrics = ref.watch(lyricsProvider(widget.song.id)).value;
    // The view inside scrolls with the controller that is around it.
    final view = PrimaryScrollController(
      controller: _scroll,
      child: const LyricsView(),
    );
    if (lyrics == null || lyrics.synced) return view;
    // They come a moment after the button was pressed.
    if (!_offered && widget.button.hasFocus) {
      _offered = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.button.hasFocus) _focus.requestFocus();
      });
    }
    return ListenableBuilder(
      listenable: _focus,
      builder: (context, child) => DecoratedBox(
        decoration: BoxDecoration(
          color: _focus.hasFocus ? AppColors.hover : null,
          borderRadius: BorderRadius.circular(10),
        ),
        child: child,
      ),
      child: Focus(focusNode: _focus, onKeyEvent: _onKey, child: view),
    );
  }
}

/// How far the song is. Left and right go elsewhere in it, faster when held.
class TvSeekBar extends ConsumerStatefulWidget {
  const TvSeekBar({super.key});

  @override
  ConsumerState<TvSeekBar> createState() => _TvSeekBarState();
}

class _TvSeekBarState extends ConsumerState<TvSeekBar> {
  static const _patience = Duration(milliseconds: 400);

  bool _focused = false;

  /// Where the user is going. The song follows when they stop.
  Duration? _target;
  int _held = 0;
  Timer? _seek;

  @override
  void dispose() {
    _seek?.cancel();
    super.dispose();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final player = ref.read(playerProvider);
    final direction = switch (event.logicalKey) {
      LogicalKeyboardKey.arrowLeft => -1,
      LogicalKeyboardKey.arrowRight => 1,
      _ => 0,
    };
    if (isOk(event.logicalKey)) {
      if (event is KeyDownEvent) unawaited(player.togglePlay());
      return KeyEventResult.handled;
    }
    final length = player.current?.duration ?? Duration.zero;
    if (direction == 0) return KeyEventResult.ignored;
    if (event is KeyUpEvent) {
      _held = 0;
      return KeyEventResult.handled;
    }
    _held++;
    final step = Duration(seconds: (_held > 8 ? 20 : 10) * direction);
    final target = (_target ?? player.position.value) + step;
    setState(
      () => _target = target < Duration.zero
          ? Duration.zero
          : target > length
          ? length
          : target,
    );
    _seek?.cancel();
    _seek = Timer(_patience, () async {
      await player.seek(_target!);
      if (mounted) setState(() => _target = null);
    });
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(playerProvider.select((player) => player.currentItem?.uid), (
      _,
      _,
    ) {
      _seek?.cancel();
      _target = null;
    });
    final player = ref.read(playerProvider);
    final (song, waiting) = ref.watch(
      playerProvider.select((player) => (player.current, player.isWaiting)),
    );
    final length = song?.duration ?? Duration.zero;
    final style = Theme.of(context).textTheme.bodyMedium!
        .copyWith(fontFeatures: const [FontFeature.tabularFigures()]);
    return Semantics(
      slider: true,
      label: 'Position in the song',
      child: Focus(
        onKeyEvent: _onKey,
        onFocusChange: (focused) => setState(() => _focused = focused),
        child: RepaintBoundary(
          child: ValueListenableBuilder(
            valueListenable: player.position,
            builder: (context, position, _) {
              final shown = _target ?? position;
              final part = length == Duration.zero
                  ? 0.0
                  : (shown.inMilliseconds / length.inMilliseconds).clamp(
                      0.0,
                      1.0,
                    );
              return Row(
                children: [
                  SizedBox(
                    width: 56,
                    child: Text(
                      formatTime(shown > length ? length : shown),
                      style: style,
                    ),
                  ),
                  Expanded(
                    child: SizedBox(
                      height: 24,
                      child: CustomPaint(
                        painter: _Bar(
                          part: part,
                          color: _focused ? context.accent : AppColors.text,
                          focused: _focused,
                        ),
                        child: waiting
                            ? const Center(
                                child: LinearProgressIndicator(
                                  minHeight: 4,
                                  backgroundColor: Colors.transparent,
                                  semanticsLabel: 'Waiting for the network',
                                ),
                              )
                            : null,
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 56,
                    child: Text(
                      formatTime(length),
                      textAlign: TextAlign.right,
                      style: style,
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _Bar extends CustomPainter {
  const _Bar({required this.part, required this.color, required this.focused});

  final double part;
  final Color color;
  final bool focused;

  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height / 2;
    final paint = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = focused ? 8 : 5
      ..color = const Color(0x33FFFFFF);
    canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    final x = size.width * part;
    paint.color = color;
    if (part > 0) canvas.drawLine(Offset(0, y), Offset(x, y), paint);
    if (focused) canvas.drawCircle(Offset(x, y), 10, paint);
  }

  @override
  bool shouldRepaint(_Bar old) =>
      old.part != part || old.color != color || old.focused != focused;
}
