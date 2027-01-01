import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../api/models.dart';
import '../../state/session.dart';
import '../../state/ui_state.dart';
import '../format.dart';
import '../theme.dart';
import '../tv/tv_song_row.dart';
import 'common.dart';
import 'cover.dart';
import 'download_button.dart';
import 'song_menu.dart';

/// Songs on their way to a playlist.
class SongDrag {
  const SongDrag(this.songs, this.table, this.indexes);

  final List<Song> songs;

  /// The table they come from, with their positions there.
  final Object table;
  final Set<int> indexes;
}

/// A table of songs, as a sliver that only builds the rows on screen.
///
/// A click selects, Shift and Cmd/Ctrl select more, a double click plays the
/// whole list from there. With fingers a tap plays and holding opens the menu.
class TrackTable extends ConsumerStatefulWidget {
  const TrackTable({
    super.key,
    required this.songs,
    required this.source,
    this.album = false,
    this.onRemove,
    this.onMove,
  });

  final List<Song> songs;

  /// What the queue says these songs come from.
  final String source;

  /// Whether this is one album: numbers come from the tags, discs are apart,
  /// and there are no covers.
  final bool album;

  final void Function(Set<int> indexes)? onRemove;

  /// Moves songs in front of the one at `target`.
  final void Function(Set<int> indexes, int target)? onMove;

  @override
  ConsumerState<TrackTable> createState() => _TrackTableState();
}

class _TrackTableState extends ConsumerState<TrackTable> {
  static const _discHeight = 44.0;
  static const _doubleClick = Duration(milliseconds: 400);

  Set<int> _selected = {};
  int _anchor = 0;
  int? _lastTapped;
  DateTime _lastTap = DateTime(0);
  int? _dropTarget;
  EdgeDraggingAutoScroller? _scroller;

  /// Row numbers: a song's index, or -n for the header of disc n.
  late List<int> _rows = _buildRows();

  List<int> _buildRows() {
    final songs = widget.songs;
    final discs = {for (final song in songs) song.disc ?? 1};
    if (!widget.album || discs.length < 2) {
      return [for (var i = 0; i < songs.length; i++) i];
    }
    return [
      for (final (i, song) in songs.indexed) ...[
        if (i == 0 || (song.disc ?? 1) != (songs[i - 1].disc ?? 1))
          -(song.disc ?? 1),
        i,
      ],
    ];
  }

  @override
  void didUpdateWidget(TrackTable old) {
    super.didUpdateWidget(old);
    if (identical(old.songs, widget.songs)) return;
    _rows = _buildRows();
    _selected = {};
    _dropTarget = null;
  }

  void _tap(int index) {
    final keys = HardwareKeyboard.instance;
    final now = DateTime.now();
    final again =
        _lastTapped == index && now.difference(_lastTap) < _doubleClick;
    _lastTapped = index;
    _lastTap = now;
    if (keys.isShiftPressed) {
      final from = _anchor < index ? _anchor : index;
      final to = _anchor < index ? index : _anchor;
      setState(() => _selected = {for (var i = from; i <= to; i++) i});
    } else if (keys.isMetaPressed || keys.isControlPressed) {
      _anchor = index;
      setState(() {
        _selected = {..._selected};
        if (!_selected.remove(index)) _selected.add(index);
      });
    } else if (again) {
      _play(index);
    } else {
      _anchor = index;
      setState(() => _selected = {index});
    }
  }

  void _play(int index) => unawaited(
    ref
        .read(playerProvider)
        .playSongs(widget.songs, index: index, source: widget.source),
  );

  /// Acts on the selection when the row belongs to it, otherwise on the row.
  Set<int> _targets(int index) =>
      _selected.contains(index) ? _selected : {index};

  List<Song> _songsAt(Set<int> indexes) => [
    for (final index in indexes.toList()..sort()) widget.songs[index],
  ];

  void _menu(int index, Offset position) {
    final targets = _targets(index);
    if (!context.isTouch && !context.isTv && !_selected.contains(index)) {
      setState(() => _selected = {index});
    }
    final onRemove = widget.onRemove;
    unawaited(
      showSongMenu(
        context,
        ref,
        position,
        _songsAt(targets),
        onRemove: onRemove == null ? null : () => onRemove(targets),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => SliverLayoutBuilder(
    builder: (context, constraints) {
      final wide = constraints.crossAxisExtent > 640;
      final rowHeight = context.isTv
          ? TvSongRow.height
          : context.isTouch
          ? 60.0
          : 54.0;
      return SliverVariedExtentList.builder(
        itemCount: _rows.length,
        itemExtentBuilder: (index, _) => index >= _rows.length
            ? null
            : _rows[index] < 0
            ? _discHeight
            : rowHeight,
        itemBuilder: (context, row) {
          final index = _rows[row];
          if (index < 0) return _DiscHeader(-index);
          return _row(context, index, wide: wide);
        },
      );
    },
  );

  Widget _row(BuildContext context, int index, {required bool wide}) {
    final song = widget.songs[index];
    final number = widget.album ? song.track ?? index + 1 : index + 1;
    if (context.isTv) {
      return TvSongRow(
        song: song,
        number: number,
        showAlbum: wide && !widget.album,
        showCover: !widget.album,
        onPress: () => _play(index),
        onHold: () => _menu(index, Offset.zero),
      );
    }
    final row = TrackRow(
      song: song,
      number: number,
      showAlbum: wide && !widget.album,
      showCover: !widget.album,
      selected: _selected.contains(index),
      dropAbove: _dropTarget == index,
      onTap: () => context.isTouch ? _play(index) : _tap(index),
      onPlay: () => _play(index),
      onMenu: (position) => _menu(index, position),
    );
    // A drag of a finger scrolls.
    if (context.isTouch) return row;
    final targets = _targets(index);
    final drag = SongDrag(_songsAt(targets), this, targets);
    final draggable = Draggable<SongDrag>(
      data: drag,
      dragAnchorStrategy: pointerDragAnchorStrategy,
      feedback: _DragLabel(drag.songs),
      onDragUpdate: widget.onMove == null ? null : _scrollNearEdges,
      onDragEnd: (_) => _scroller?.stopAutoScroll(),
      // The secondary button opens the menu.
      allowedButtonsFilter: (buttons) => buttons == kPrimaryButton,
      child: row,
    );
    if (widget.onMove == null) return draggable;
    return DragTarget<SongDrag>(
      onWillAcceptWithDetails: (details) {
        if (details.data.table != this) return false;
        setState(() => _dropTarget = index);
        return true;
      },
      onLeave: (_) {
        if (_dropTarget == index) setState(() => _dropTarget = null);
      },
      onAcceptWithDetails: (details) {
        setState(() => _dropTarget = null);
        if (!details.data.indexes.contains(index)) {
          // Down past the last row there is nothing to drop in front of.
          final last = index == widget.songs.length - 1;
          final moved = details.data.indexes.every((i) => i < index);
          widget.onMove!(
            details.data.indexes,
            last && moved ? index + 1 : index,
          );
        }
      },
      builder: (_, _, _) => draggable,
    );
  }

  void _scrollNearEdges(DragUpdateDetails details) {
    final scrollable = Scrollable.of(context);
    final scroller = _scroller ??= EdgeDraggingAutoScroller(
      scrollable,
      velocityScalar: 40,
    );
    scroller.startAutoScrollIfNecessary(
      Rect.fromCenter(center: details.globalPosition, width: 1, height: 80),
    );
  }

  @override
  void dispose() {
    _scroller?.stopAutoScroll();
    super.dispose();
  }
}

class _DiscHeader extends StatelessWidget {
  const _DiscHeader(this.disc);

  final int disc;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: 16),
    child: Row(
      children: [
        const Icon(Icons.album_outlined, size: 18),
        const SizedBox(width: 10),
        Text('Disc $disc', style: Theme.of(context).textTheme.titleSmall),
      ],
    ),
  );
}

class _DragLabel extends StatelessWidget {
  const _DragLabel(this.songs);

  final List<Song> songs;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: 14, top: 10),
    child: Material(
      color: context.accent,
      borderRadius: BorderRadius.circular(6),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Text(
          songs.length == 1 ? songs.single.title : count(songs.length, 'song'),
          style: TextStyle(
            color: context.onAccent,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    ),
  );
}

/// One song in a table.
class TrackRow extends ConsumerStatefulWidget {
  const TrackRow({
    super.key,
    required this.song,
    required this.number,
    required this.onTap,
    required this.onPlay,
    required this.onMenu,
    this.showAlbum = true,
    this.showCover = true,
    this.selected = false,
    this.dropAbove = false,
  });

  final Song song;
  final int number;
  final bool showAlbum;
  final bool showCover;
  final bool selected;

  /// Marks that a dragged song would land here.
  final bool dropAbove;
  final VoidCallback onTap;
  final VoidCallback onPlay;
  final void Function(Offset position) onMenu;

  @override
  ConsumerState<TrackRow> createState() => _TrackRowState();
}

class _TrackRowState extends ConsumerState<TrackRow> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final song = widget.song;
    final history = ref.read(historyProvider.notifier);
    final current = ref.watch(
      playerProvider.select((player) => player.current?.id == song.id),
    );
    final playing =
        current && ref.watch(playerProvider.select((p) => p.isPlaying));
    final downloaded = ref.watch(
      downloadsProvider.select((downloads) => downloads.isReady(song.id)),
    );
    final playable =
        downloaded || !ref.watch(sessionProvider.select((s) => s.offline));
    final small = Theme.of(context).textTheme.bodySmall!;
    final active = _hovered || _focused;
    final touch = context.isTouch;
    return FocusableActionDetector(
      onShowHoverHighlight: (value) => setState(() => _hovered = value),
      onFocusChange: (value) => setState(() => _focused = value),
      shortcuts: const {
        SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
      },
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) => widget.onPlay(),
        ),
      },
      child: Semantics(
        selected: widget.selected,
        child: MenuArea(
          onMenu: widget.onMenu,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onTap,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: widget.selected
                    ? AppColors.selected
                    : active
                    ? AppColors.hover
                    : null,
                borderRadius: BorderRadius.circular(6),
                border: widget.dropAbove
                    ? Border(top: BorderSide(color: context.accent, width: 2))
                    : _focused
                    ? Border.all(color: context.accent)
                    : null,
              ),
              child: Row(
                children: [
                  if (touch && widget.showCover)
                    const SizedBox(width: 6)
                  else
                    SizedBox(
                      width: touch ? 40 : 52,
                      child: Center(
                        child: _hovered && !touch
                            ? IconButton(
                                tooltip: playing
                                    ? 'Pause'
                                    : 'Play "${song.title}"',
                                onPressed: current
                                    ? ref.read(playerProvider).togglePlay
                                    : widget.onPlay,
                                icon: Icon(
                                  playing
                                      ? Icons.pause_rounded
                                      : Icons.play_arrow_rounded,
                                  color: AppColors.text,
                                ),
                              )
                            : playing
                            ? Icon(
                                Icons.graphic_eq_rounded,
                                size: 18,
                                color: context.accent,
                                semanticLabel: 'Playing',
                              )
                            : Text(
                                '${widget.number}',
                                style: small.copyWith(
                                  color: current ? context.accent : null,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                      ),
                    ),
                  if (widget.showCover) ...[
                    Cover(song.coverArt, size: touch ? 44 : 40),
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    flex: 5,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          song.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14,
                            letterSpacing: 0,
                            fontWeight: FontWeight.w500,
                            color: current
                                ? context.accent
                                : playable
                                ? AppColors.text
                                : AppColors.textMuted,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Row(
                          children: [
                            if (downloaded) const DownloadedMark(),
                            Flexible(
                              child: LinkText(
                                song.artist,
                                style: small,
                                // Too easy to hit by mistake.
                                onTap: touch || song.artistId == null
                                    ? null
                                    : () => history.open(
                                        ArtistPage(song.artistId!),
                                      ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  if (widget.showAlbum) ...[
                    const SizedBox(width: 16),
                    Expanded(
                      flex: 4,
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: LinkText(
                          song.album,
                          style: small,
                          onTap: touch || song.albumId == null
                              ? null
                              : () => history.open(AlbumPage(song.albumId!)),
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(width: 8),
                  if (!touch || widget.showAlbum)
                    LikeButton(song.id, liked: song.starred, quiet: !active),
                  if (!touch || widget.showAlbum)
                    SizedBox(
                      width: 52,
                      child: Text(
                        formatTime(song.duration),
                        textAlign: TextAlign.right,
                        style: small.copyWith(
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  Opacity(
                    opacity: active || touch ? 1 : 0,
                    child: Builder(
                      builder: (context) => IconButton(
                        tooltip: 'More',
                        onPressed: () {
                          final box = context.findRenderObject()! as RenderBox;
                          widget.onMenu(
                            box.localToGlobal(box.size.bottomLeft(Offset.zero)),
                          );
                        },
                        icon: const Icon(Icons.more_horiz_rounded),
                      ),
                    ),
                  ),
                  SizedBox(width: touch ? 0 : 6),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
