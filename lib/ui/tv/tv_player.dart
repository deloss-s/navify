import 'dart:async';
import 'dart:math';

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

/// What plays, as large as the TV. The queue and the lyrics take the place of
/// the title.
class TvPlayer extends ConsumerStatefulWidget {
  const TvPlayer({super.key});

  @override
  ConsumerState<TvPlayer> createState() => _TvPlayerState();
}

class _TvPlayerState extends ConsumerState<TvPlayer> {
  final _queueButton = FocusNode(debugLabel: 'Queue button');
  final _lyricsButton = FocusNode(debugLabel: 'Lyrics button');
  final _inQueue = FocusNode(debugLabel: 'Start of the queue');
  SidePanel? _panel;

  @override
  void dispose() {
    _queueButton.dispose();
    _lyricsButton.dispose();
    _inQueue.dispose();
    super.dispose();
  }

  FocusNode get _button =>
      _panel == SidePanel.lyrics ? _lyricsButton : _queueButton;

  void _toggle(SidePanel panel) {
    if (_panel == panel) return _closePanel();
    setState(() => _panel = panel);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _panel == SidePanel.queue) _inQueue.requestFocus();
    });
  }

  void _closePanel() {
    _button.requestFocus();
    setState(() => _panel = null);
  }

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
    return PopScope(
      canPop: _panel == null,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _closePanel();
      },
      child: Scaffold(
        body: AnimatedContainer(
          duration: const Duration(milliseconds: 300),
          padding: const EdgeInsets.fromLTRB(48, 32, 48, 24),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [tint, AppColors.background],
            ),
          ),
          child: Column(
            children: [
              Expanded(child: _top(song)),
              const SizedBox(height: 18),
              const TvSeekBar(),
              const SizedBox(height: 8),
              _buttons(song),
            ],
          ),
        ),
      ),
    );
  }

  Widget _top(Song song) => LayoutBuilder(
    builder: (context, constraints) => Row(
      children: [
        Cover(
          song.coverArt,
          size: min(constraints.maxHeight, constraints.maxWidth * 0.4),
          radius: 10,
        ),
        const SizedBox(width: 36),
        Expanded(
          child: switch (_panel) {
            null => _Title(song),
            SidePanel.queue => RemoteEdges(
              onEdge: (direction) {
                if (direction != TraversalDirection.left) return false;
                _queueButton.requestFocus();
                return true;
              },
              child: _Queue(first: _inQueue),
            ),
            SidePanel.lyrics => _Lyrics(song: song, button: _lyricsButton),
          },
        ),
      ],
    ),
  );

  Widget _buttons(Song song) => Row(
    children: [
      Expanded(
        child: Row(
          children: [LikeButton(song.id, liked: song.starred, size: 26)],
        ),
      ),
      const SizedBox(width: 340, child: PlayerControls(large: true)),
      Expanded(
        child: Row(
          mainAxisAlignment: MainAxisAlignment.end,
          spacing: 8,
          children: [
            IconButton(
              focusNode: _lyricsButton,
              tooltip: 'Lyrics',
              isSelected: _panel == SidePanel.lyrics,
              onPressed: () => _toggle(SidePanel.lyrics),
              icon: const Icon(Icons.lyrics_outlined),
            ),
            IconButton(
              focusNode: _queueButton,
              tooltip: 'Queue',
              isSelected: _panel == SidePanel.queue,
              onPressed: () => _toggle(SidePanel.queue),
              icon: const Icon(Icons.queue_music_rounded),
            ),
            IconButton(
              tooltip: 'More',
              onPressed: () =>
                  unawaited(showSongMenu(context, ref, Offset.zero, [song])),
              icon: const Icon(Icons.more_horiz_rounded),
            ),
          ],
        ),
      ),
    ],
  );
}

class _Title extends ConsumerWidget {
  const _Title(this.song);

  final Song song;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context).textTheme;
    final source = ref.watch(playerProvider.select((player) => player.source));
    final soft = AppColors.text.withValues(alpha: 0.75);
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (source.isNotEmpty) ...[
          Text(
            'Playing from $source',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.bodyMedium!.copyWith(color: soft),
          ),
          const SizedBox(height: 14),
        ],
        Text(
          song.title,
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
          style: theme.displaySmall!.copyWith(
            fontSize: song.title.length < 28 ? 44 : 32,
          ),
        ),
        const SizedBox(height: 12),
        Text(
          song.artist,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: theme.headlineSmall,
        ),
        const SizedBox(height: 6),
        Text(
          song.album,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.bodyMedium!.copyWith(fontSize: 16, color: soft),
        ),
      ],
    );
  }
}

class _Queue extends ConsumerWidget {
  const _Queue({required this.first});

  /// The focus of the song that plays.
  final FocusNode first;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final player = ref.watch(playerProvider);
    final current = player.currentItem;
    if (current == null) return const SizedBox();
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
      key: ValueKey(item.uid),
      focusNode: focusNode,
      song: item.song,
      onPress: () => unawaited(
        focusNode == null ? player.jumpTo(item.uid) : player.togglePlay(),
      ),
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
      slivers: [
        title('Now playing'),
        SliverToBoxAdapter(
          child: SizedBox(
            height: TvSongRow.height,
            child: row(current, focusNode: first),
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
