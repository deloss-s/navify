import 'dart:async';

import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../api/models.dart';
import '../player/play_queue.dart';
import '../state/library.dart';
import '../state/ui_state.dart';
import 'theme.dart';
import 'widgets/common.dart';
import 'widgets/cover.dart';
import 'widgets/song_menu.dart';

/// The right side of the window: the queue or the lyrics.
class SidePanelView extends ConsumerWidget {
  const SidePanelView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final panel = ref.watch(sidePanelProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  panel == SidePanel.queue ? 'Queue' : 'Lyrics',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ),
              IconButton(
                tooltip: 'Close',
                onPressed: () =>
                    ref.read(sidePanelProvider.notifier).toggle(panel),
                icon: const Icon(Icons.close_rounded),
              ),
            ],
          ),
        ),
        Expanded(
          child: panel == SidePanel.queue
              ? const QueueView()
              : const LyricsView(),
        ),
      ],
    );
  }
}

class QueueView extends ConsumerWidget {
  const QueueView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final player = ref.watch(playerProvider);
    final current = player.currentItem;
    if (current == null) {
      return const Notice(
        icon: Icons.queue_music_rounded,
        text: 'Your queue is empty',
        detail: 'Play an album or add songs to see them here.',
      );
    }
    final manual = player.manual;
    final upcoming = player.upcoming;

    Widget title(String text) => SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
        child: Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.bodySmall!
              .copyWith(fontWeight: FontWeight.w600),
        ),
      ),
    );
    Widget list(
      List<QueueItem> items,
      void Function(int from, int to) onMove,
    ) => SliverReorderableList(
      itemCount: items.length,
      itemExtent: context.isTouch ? 60 : 54,
      onReorderItem: onMove,
      proxyDecorator: (child, _, _) => Material(
        color: AppColors.raised,
        borderRadius: BorderRadius.circular(6),
        child: child,
      ),
      itemBuilder: (context, index) => _QueueRow(
        key: ValueKey(items[index].uid),
        item: items[index],
        index: index,
      ),
    );

    return CustomScrollView(
      slivers: [
        title('Now playing'),
        SliverToBoxAdapter(
          child: SizedBox(
            height: context.isTouch ? 60 : 54,
            child: _QueueRow(item: current),
          ),
        ),
        if (manual.isNotEmpty) ...[
          title('Next in queue'),
          list(manual, player.moveManual),
        ],
        if (upcoming.isNotEmpty) ...[
          title(player.source.isEmpty ? 'Next' : 'Next from: ${player.source}'),
          list(upcoming, player.moveUpcoming),
        ],
        const SliverPadding(padding: EdgeInsets.only(bottom: 16)),
      ],
    );
  }
}

class _QueueRow extends ConsumerStatefulWidget {
  const _QueueRow({super.key, required this.item, this.index});

  final QueueItem item;

  /// Null for the current song, which cannot be moved or removed.
  final int? index;

  @override
  ConsumerState<_QueueRow> createState() => _QueueRowState();
}

class _QueueRowState extends ConsumerState<_QueueRow> {
  bool _active = false;

  @override
  Widget build(BuildContext context) {
    final song = widget.item.song;
    final index = widget.index;
    final player = ref.read(playerProvider);
    final touch = context.isTouch;
    void play() => unawaited(
      index == null ? player.togglePlay() : player.jumpTo(widget.item.uid),
    );
    final row = FocusableActionDetector(
      onShowHoverHighlight: (value) => setState(() => _active = value),
      onShowFocusHighlight: (value) => setState(() => _active = value),
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) => index == null
              ? player.togglePlay()
              : player.jumpTo(widget.item.uid),
        ),
      },
      child: MenuArea(
        onMenu: (position) =>
            unawaited(showSongMenu(context, ref, position, [song])),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: touch ? play : null,
          onDoubleTap: touch ? null : play,
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 8),
            padding: const EdgeInsets.symmetric(horizontal: 8),
            decoration: BoxDecoration(
              color: _active ? AppColors.hover : null,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Row(
              children: [
                Cover(song.coverArt, size: 40),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        song.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w500,
                          color: index == null
                              ? context.accent
                              : AppColors.text,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        song.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                if (index != null && (_active || touch))
                  IconButton(
                    tooltip: 'Remove from queue',
                    onPressed: () => player.removeFromQueue(widget.item.uid),
                    icon: const Icon(Icons.close_rounded, size: 18),
                  ),
                if (index != null && touch) DragHandle(index),
              ],
            ),
          ),
        ),
      ),
    );
    return index == null || touch
        ? row
        : ReorderableDragStartListener(index: index, child: row);
  }
}

class LyricsView extends ConsumerWidget {
  const LyricsView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final song = ref.watch(playerProvider.select((player) => player.current));
    const none = Notice(
      icon: Icons.lyrics_outlined,
      text: 'No lyrics for this song',
    );
    if (song == null) {
      return const Notice(
        icon: Icons.lyrics_outlined,
        text: 'Play a song to see its lyrics',
      );
    }
    return AsyncView(
      ref.watch(lyricsProvider(song.id)),
      onRetry: () => ref.invalidate(lyricsProvider(song.id)),
      builder: (lyrics) => lyrics == null
          ? none
          : _LyricsText(key: ValueKey(song.id), lyrics: lyrics),
    );
  }
}

class _LyricsText extends ConsumerStatefulWidget {
  const _LyricsText({super.key, required this.lyrics});

  final Lyrics lyrics;

  @override
  ConsumerState<_LyricsText> createState() => _LyricsTextState();
}

class _LyricsTextState extends ConsumerState<_LyricsText> {
  late final _keys = [for (final _ in widget.lyrics.lines) GlobalKey()];
  late final _position = ref.read(playerProvider).position;
  int _line = -1;

  /// While the user reads elsewhere, the text stays where they put it.
  DateTime _scrolled = DateTime(0);

  @override
  void initState() {
    super.initState();
    if (!widget.lyrics.synced) return;
    _position.addListener(_follow);
    WidgetsBinding.instance.addPostFrameCallback((_) => _follow());
  }

  @override
  void dispose() {
    // Without times it was never asked for, and now it is too late.
    if (widget.lyrics.synced) _position.removeListener(_follow);
    super.dispose();
  }

  void _follow() {
    if (!mounted) return;
    final line = widget.lyrics.lineAt(_position.value);
    if (line == _line) return;
    setState(() => _line = line);
    final context = line < 0 ? null : _keys[line].currentContext;
    if (context == null ||
        DateTime.now().difference(_scrolled) < const Duration(seconds: 4)) {
      return;
    }
    unawaited(
      Scrollable.ensureVisible(
        context,
        alignment: 0.35,
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeOutCubic,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final player = ref.read(playerProvider);
    final synced = widget.lyrics.synced;
    return NotificationListener<UserScrollNotification>(
      onNotification: (notification) {
        if (notification.direction != ScrollDirection.idle) {
          _scrolled = DateTime.now();
        }
        return false;
      },
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 120),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final (i, line) in widget.lyrics.lines.indexed)
              GestureDetector(
                key: _keys[i],
                behavior: HitTestBehavior.opaque,
                onTap: line.start == null
                    ? null
                    : () => unawaited(player.seek(line.start!)),
                child: MouseRegion(
                  cursor: line.start == null
                      ? MouseCursor.defer
                      : SystemMouseCursors.click,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 7),
                    child: Text(
                      line.text.isEmpty ? '♪' : line.text,
                      style: TextStyle(
                        fontSize: (synced ? 19 : 15) + (context.isTv ? 4 : 0),
                        height: 1.35,
                        fontWeight: synced ? FontWeight.w700 : FontWeight.w400,
                        color: !synced || i == _line
                            ? AppColors.text
                            : AppColors.textMuted.withValues(
                                alpha: i < _line ? 0.55 : 0.85,
                              ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
