import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../api/models.dart';
import '../data/settings.dart';
import '../state/library.dart';
import '../state/session.dart';
import '../state/ui_state.dart';
import 'format.dart';
import 'theme.dart';
import 'widgets/common.dart';
import 'widgets/cover.dart';
import 'widgets/cover_editor.dart';
import 'widgets/download_button.dart';
import 'widgets/media_card.dart';
import 'widgets/playlist_actions.dart';
import 'widgets/song_menu.dart';
import 'widgets/track_table.dart';

enum LibraryFilter {
  playlists('Playlists'),
  albums('Albums'),
  artists('Artists');

  const LibraryFilter(this.label);

  final String label;
}

enum LibrarySort {
  name('Name'),
  recent('Recently added'),
  artist('Artist'),

  /// As arranged in the editing mode.
  custom('My order');

  const LibrarySort(this.label);

  final String label;

  static List<LibrarySort> of(LibraryFilter filter) => switch (filter) {
    LibraryFilter.playlists => [custom, name, recent],
    LibraryFilter.albums => [recent, name, artist],
    LibraryFilter.artists => [name],
  };
}

/// How the lists that the app makes itself are called in the settings, next to
/// the IDs of playlists.
const likedId = 'liked';
const downloadedId = 'downloaded';

/// Puts playlists into the user's [order]. Those without a place yet come last,
/// by name. Liked and downloaded songs come first.
List<T> inMyOrder<T>(
  Iterable<T> items,
  List<String> order, {
  required String Function(T item) id,
  required String Function(T item) name,
}) {
  final places = {for (final (i, id) in order.indexed) id: i};
  int place(T item) =>
      places[id(item)] ??
      switch (id(item)) {
        likedId => -2,
        downloadedId => -1,
        _ => order.length,
      };
  return [...items]..sort((a, b) {
    final byPlace = place(a).compareTo(place(b));
    return byPlace != 0
        ? byPlace
        : name(a).toLowerCase().compareTo(name(b).toLowerCase());
  });
}

/// One line of the library, whatever it is.
class _Entry {
  const _Entry({
    required this.title,
    required this.subtitle,
    required this.page,
    this.cover,
    this.icon = Icons.album_rounded,
    this.round = false,
    this.special = '',
    this.added,
    this.artist = '',
    this.playlist,
    this.onPlay,
  });

  static const likedSongs = _Entry(
    title: 'Liked Songs',
    subtitle: 'Songs you liked',
    page: LikedPage(),
    special: likedId,
    icon: Icons.favorite_rounded,
  );
  static const downloaded = _Entry(
    title: 'Downloaded',
    subtitle: 'On this computer',
    page: DownloadsPage(),
    special: downloadedId,
    icon: Icons.download_rounded,
  );

  final String title;
  final String subtitle;
  final AppPage page;
  final String? cover;
  final IconData icon;
  final bool round;

  /// The name of a list that the app makes itself. Its cover is the icon.
  final String special;
  final DateTime? added;
  final String artist;
  final Playlist? playlist;
  final VoidCallback? onPlay;

  /// The name of a playlist in the settings.
  String get id => playlist?.id ?? special;
}

/// Your Library: everything on the server, on the left side of the window or as
/// a page of its own.
class Sidebar extends ConsumerStatefulWidget {
  const Sidebar({super.key, required this.collapsed});

  /// Shows covers only.
  final bool collapsed;

  @override
  ConsumerState<Sidebar> createState() => _SidebarState();
}

class _SidebarState extends ConsumerState<Sidebar> {
  LibraryFilter _filter = LibraryFilter.playlists;
  final _sorts = {
    for (final filter in LibraryFilter.values)
      filter: LibrarySort.of(filter).first,
  };
  final _search = TextEditingController();
  bool _searching = false;
  bool _editing = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    final name = await askName(
      context,
      title: 'New playlist',
      action: 'Create',
    );
    if (name == null) return;
    await attempt(() async {
      final playlist = await ref.read(playlistEditorProvider).create(name);
      ref.read(historyProvider.notifier).open(PlaylistPage(playlist.id));
    });
  }

  AsyncValue<List<_Entry>> _entries() {
    final user = ref.watch(sessionProvider.select((s) => s.username));
    return switch (_filter) {
      LibraryFilter.playlists =>
        ref
            .watch(playlistsProvider)
            .whenData(
              (playlists) => [
                for (final playlist in playlists)
                  _Entry(
                    title: playlist.name,
                    subtitle: [
                      if (playlist.isSmartFor(user)) 'Smart',
                      if (!playlist.isOwnedBy(user)) playlist.owner,
                      count(playlist.songCount, 'song'),
                    ].join(' · '),
                    page: PlaylistPage(playlist.id),
                    cover: playlist.coverArt,
                    icon: Icons.queue_music_rounded,
                    added: playlist.created,
                    playlist: playlist,
                    onPlay: () => unawaited(playPlaylist(ref, playlist.id)),
                  ),
              ],
            ),
      LibraryFilter.albums =>
        ref
            .watch(albumsProvider)
            .whenData(
              (albums) => [
                for (final album in albums)
                  _Entry(
                    title: album.name,
                    subtitle: album.artist,
                    artist: album.artist,
                    page: AlbumPage(album.id),
                    cover: album.coverArt,
                    added: album.created,
                    onPlay: () => unawaited(playAlbum(ref, album.id)),
                  ),
              ],
            ),
      LibraryFilter.artists =>
        ref
            .watch(artistsProvider)
            .whenData(
              (artists) => [
                for (final artist in artists)
                  _Entry(
                    title: artist.name,
                    subtitle: count(artist.albumCount, 'album'),
                    page: ArtistPage(artist.id),
                    cover: artist.coverArt,
                    icon: Icons.person_rounded,
                    round: true,
                  ),
              ],
            ),
    };
  }

  /// Filters by the search field and sorts. A search finds hidden playlists
  /// too.
  List<_Entry> _arrange(List<_Entry> entries) {
    final (order, hidden) = ref.watch(
      settingsProvider.select((s) => (s.playlistOrder, s.hiddenPlaylists)),
    );
    final query = _searching ? _search.text.trim().toLowerCase() : '';
    final shown = [
      for (final entry in entries)
        if (query.isEmpty
            ? entry.playlist == null || !hidden.contains(entry.id)
            : entry.title.toLowerCase().contains(query) ||
                  entry.artist.toLowerCase().contains(query))
          entry,
    ];
    final special = [
      if (_filter == LibraryFilter.playlists && query.isEmpty)
        for (final entry in _special())
          if (!hidden.contains(entry.id)) entry,
    ];
    final old = DateTime(0);
    switch (_sorts[_filter]!) {
      case LibrarySort.custom:
        return _inMyOrder([...special, ...shown], order);
      case LibrarySort.name:
        shown.sort(_byName);
      case LibrarySort.recent:
        shown.sort((a, b) => (b.added ?? old).compareTo(a.added ?? old));
      case LibrarySort.artist:
        shown.sort((a, b) {
          final byArtist = a.artist.toLowerCase().compareTo(
            b.artist.toLowerCase(),
          );
          return byArtist != 0 ? byArtist : _byName(a, b);
        });
    }
    return [...special, ...shown];
  }

  /// Downloaded songs get a line once there are any.
  List<_Entry> _special() => [
    _Entry.likedSongs,
    if (ref.watch(downloadsProvider.select((d) => d.totalCount > 0)))
      _Entry.downloaded,
  ];

  static int _byName(_Entry a, _Entry b) =>
      a.title.toLowerCase().compareTo(b.title.toLowerCase());

  static List<_Entry> _inMyOrder(List<_Entry> entries, List<String> order) =>
      inMyOrder(
        entries,
        order,
        id: (entry) => entry.id,
        name: (entry) => entry.title,
      );

  /// Every playlist, to be dragged around, shown and hidden.
  Widget _editor(List<_Entry> playlists) {
    final (order, hidden) = ref.watch(
      settingsProvider.select((s) => (s.playlistOrder, s.hiddenPlaylists)),
    );
    final change = ref.read(settingsProvider.notifier).change;
    final all = _inMyOrder([..._special(), ...playlists], order);
    return ReorderableListView.builder(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
      buildDefaultDragHandles: false,
      itemExtent: 60,
      itemCount: all.length,
      proxyDecorator: (child, _, _) => Material(
        color: AppColors.raised,
        borderRadius: BorderRadius.circular(6),
        child: child,
      ),
      onReorderItem: (from, to) {
        final moved = [for (final entry in all) entry.id];
        moved.insert(to, moved.removeAt(from));
        change((s) => s.copyWith(playlistOrder: moved));
      },
      itemBuilder: (context, index) {
        final entry = all[index];
        final shown = !hidden.contains(entry.id);
        return Row(
          key: ValueKey(entry.id),
          children: [
            Expanded(
              child: _Draggable(
                index: index,
                child: MouseRegion(
                  cursor: SystemMouseCursors.grab,
                  child: Opacity(
                    opacity: shown ? 1 : 0.4,
                    child: ColoredBox(
                      color: Colors.transparent,
                      child: Row(
                        children: [
                          if (context.isTouch)
                            DragHandle(index)
                          else
                            const Icon(Icons.drag_indicator_rounded, size: 18),
                          const SizedBox(width: 6),
                          SizedBox.square(
                            dimension: 40,
                            child: entry.special.isNotEmpty
                                ? SpecialCover(entry.icon)
                                : Cover(entry.cover, icon: entry.icon),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              entry.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.titleSmall,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            IconButton(
              tooltip: shown
                  ? 'Hide "${entry.title}"'
                  : 'Show "${entry.title}"',
              isSelected: shown,
              onPressed: () => change(
                (s) => s.copyWith(
                  hiddenPlaylists: shown
                      ? {...s.hiddenPlaylists, entry.id}
                      : ({...s.hiddenPlaylists}..remove(entry.id)),
                ),
              ),
              icon: Icon(
                shown
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined,
                size: 18,
              ),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final entries = _entries();
    // Fixed, so that resizing the library changes the covers, not their number.
    final (grid, chosen) = ref.watch(
      settingsProvider.select((s) => (s.libraryGrid, s.libraryColumns)),
    );
    final columns = grid ? chosen ?? (context.isCompact ? 3 : 2) : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _header(context),
        if (!widget.collapsed) ...[_filters(), _tools(context, columns)],
        const SizedBox(height: 4),
        Expanded(
          child: AsyncView(
            entries,
            loading: widget.collapsed ? const SizedBox() : const SkeletonRows(),
            onRetry: () => ref
              ..invalidate(playlistsProvider)
              ..invalidate(albumsProvider)
              ..invalidate(artistsProvider),
            builder: (all) {
              if (_editing && !widget.collapsed) return _editor(all);
              final shown = _arrange(all);
              if (shown.isEmpty) {
                return widget.collapsed
                    ? const SizedBox()
                    : Notice(
                        icon: Icons.search_off_rounded,
                        text: _searching && _search.text.isNotEmpty
                            ? 'Nothing found'
                            : all.isEmpty
                            ? 'Nothing here yet'
                            : 'Every playlist is hidden',
                      );
              }
              if (columns != null && !widget.collapsed) {
                return _grid(shown, columns);
              }
              return ListView.builder(
                padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                itemExtent: context.isTouch ? 78 : 60,
                itemCount: shown.length,
                itemBuilder: (_, i) => _EntryView(
                  shown[i],
                  widget.collapsed ? _Shape.cover : _Shape.row,
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _grid(List<_Entry> shown, int columns) => LayoutBuilder(
    builder: (context, constraints) {
      const space = 4.0;
      const padding = 8.0;
      final tile =
          (constraints.maxWidth - 2 * padding - (columns - 1) * space) /
          columns;
      // A square cover with the line of the title under it.
      final title = MediaQuery.textScalerOf(context).scale(20);
      return GridView.builder(
        padding: const EdgeInsets.all(padding),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: columns,
          mainAxisExtent: tile + title + (context.isTouch ? 8 : 2),
          crossAxisSpacing: space,
          mainAxisSpacing: space,
        ),
        itemCount: shown.length,
        itemBuilder: (_, i) => _EntryView(shown[i], _Shape.tile),
      );
    },
  );

  Widget _header(BuildContext context) {
    final toggle = IconButton(
      tooltip: widget.collapsed ? 'Expand library' : 'Collapse library',
      onPressed: () => ref
          .read(settingsProvider.notifier)
          .change((s) => s.copyWith(sidebarCollapsed: !s.sidebarCollapsed)),
      icon: const Icon(Icons.library_music_outlined, size: 22),
    );
    if (widget.collapsed) {
      return SizedBox(height: 52, child: Center(child: toggle));
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 6, 8, 2),
      child: Row(
        children: [
          if (context.isCompact) const SizedBox(width: 8) else toggle,
          const SizedBox(width: 4),
          Expanded(
            child: Text(
              'Your Library',
              style: context.isCompact
                  ? Theme.of(context).textTheme.headlineSmall
                  : Theme.of(context).textTheme.titleSmall,
            ),
          ),
          IconButton(
            tooltip: 'New playlist',
            onPressed: () => unawaited(_create()),
            icon: const Icon(Icons.add_rounded, size: 22),
          ),
        ],
      ),
    );
  }

  Widget _filters() => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
    child: Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final filter in LibraryFilter.values)
          PillButton(
            label: filter.label,
            selected: _filter == filter,
            onSelected: () => setState(() {
              _filter = filter;
              _editing = false;
            }),
          ),
      ],
    ),
  );

  Widget _sortMenu() => PopupMenuButton<LibrarySort>(
    tooltip: 'Sort',
    initialValue: _sorts[_filter],
    onSelected: (sort) => setState(() => _sorts[_filter] = sort),
    itemBuilder: (_) => [
      for (final sort in LibrarySort.of(_filter))
        PopupMenuItem(value: sort, child: Text(sort.label)),
    ],
    child: Padding(
      padding: const EdgeInsets.all(6),
      child: Text(
        _sorts[_filter]!.label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: Theme.of(context).textTheme.bodySmall,
      ),
    ),
  );

  /// [columns] is null for a list.
  Widget _tools(BuildContext context, int? columns) => SizedBox(
    height: context.isTouch ? 48 : 40,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Row(
        children: [
          IconButton(
            tooltip: _searching ? 'Close search' : 'Search in library',
            onPressed: () => setState(() {
              _searching = !_searching;
              _editing = false;
              _search.clear();
            }),
            icon: Icon(_searching ? Icons.close_rounded : Icons.search_rounded),
          ),
          Expanded(
            child: _searching
                ? TextField(
                    controller: _search,
                    autofocus: true,
                    style: Theme.of(context).textTheme.bodyMedium,
                    decoration: const InputDecoration(
                      hintText: 'Search in library',
                      isDense: true,
                      contentPadding: EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                    ),
                    onChanged: (_) => setState(() {}),
                  )
                : _editing || LibrarySort.of(_filter).length < 2
                ? const SizedBox()
                : Align(alignment: Alignment.centerRight, child: _sortMenu()),
          ),
          if (_filter == LibraryFilter.playlists && !_searching)
            IconButton(
              tooltip: _editing ? 'Done' : 'Arrange playlists',
              isSelected: _editing,
              onPressed: () => setState(() {
                _editing = !_editing;
                _sorts[_filter] = LibrarySort.custom;
              }),
              icon: Icon(
                _editing ? Icons.check_rounded : Icons.edit_outlined,
                size: 18,
              ),
            ),
          if (!_editing)
            PopupMenuButton<int>(
              tooltip: 'View',
              initialValue: columns ?? 0,
              onSelected: (value) => ref
                  .read(settingsProvider.notifier)
                  .change(
                    (s) => s.copyWith(
                      libraryGrid: value > 0,
                      libraryColumns: value > 0 ? value : null,
                    ),
                  ),
              itemBuilder: (_) => [
                const PopupMenuItem(value: 0, child: Text('List')),
                for (final count in Settings.columnChoices)
                  PopupMenuItem(
                    value: count,
                    child: Text('$count covers in a row'),
                  ),
              ],
              icon: Icon(
                columns == null
                    ? Icons.view_list_rounded
                    : Icons.grid_view_rounded,
                size: 18,
              ),
            ),
        ],
      ),
    ),
  );
}

/// A row that a mouse can drag anywhere. Fingers need its handle.
class _Draggable extends StatelessWidget {
  const _Draggable({required this.index, required this.child});

  final int index;
  final Widget child;

  @override
  Widget build(BuildContext context) => context.isTouch
      ? child
      : ReorderableDragStartListener(index: index, child: child);
}

enum _Shape { row, tile, cover }

class _EntryView extends ConsumerStatefulWidget {
  const _EntryView(this.entry, this.shape);

  final _Entry entry;
  final _Shape shape;

  @override
  ConsumerState<_EntryView> createState() => _EntryViewState();
}

class _EntryViewState extends ConsumerState<_EntryView> {
  bool _hovered = false;
  bool _focused = false;
  bool _dropping = false;

  @override
  Widget build(BuildContext context) {
    final entry = widget.entry;
    final touch = context.isTouch;
    final theme = Theme.of(context).textTheme;
    final user = ref.watch(sessionProvider.select((s) => s.username));
    final open = ref.watch(
      historyProvider.select((h) => _isOpen(h.page, entry.page)),
    );
    void show() => ref.read(historyProvider.notifier).open(entry.page);

    final cover = entry.special.isNotEmpty
        ? SpecialCover(entry.icon)
        : Cover(entry.cover, icon: entry.icon, round: entry.round);
    final title = Text(
      entry.title,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: theme.titleSmall!.copyWith(
        fontSize: touch ? 14.5 : 13.5,
        color: open ? context.accent : null,
      ),
    );
    // "3 of 12 songs" while they are being downloaded.
    final (kept, ready, total) = ref.watch(
      downloadsProvider.select((downloads) {
        final downloaded = entry.page is DownloadsPage;
        return (
          switch (entry.page) {
            PlaylistPage(:final id) => downloads.playlists.containsKey(id),
            AlbumPage(:final id) => downloads.albums.containsKey(id),
            LikedPage() => downloads.liked != null,
            _ => false,
          },
          downloaded ? downloads.readyCount : 0,
          downloaded ? downloads.totalCount : 0,
        );
      }),
    );
    final subtitle = Row(
      children: [
        if (kept) const DownloadedMark(),
        Expanded(
          child: Text(
            total == 0
                ? entry.subtitle
                : ready == total
                ? count(total, 'song')
                : '$ready of ${count(total, 'song')}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.bodySmall,
          ),
        ),
      ],
    );
    final content = switch (widget.shape) {
      _Shape.cover => Tooltip(
        message: entry.title,
        child: Center(child: cover),
      ),
      _Shape.row => Row(
        children: [
          SizedBox.square(dimension: touch ? 52 : 44, child: cover),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [title, const SizedBox(height: 3), subtitle],
            ),
          ),
          if (_hovered && !context.isTouch && entry.onPlay != null)
            IconButton(
              tooltip: 'Play "${entry.title}"',
              onPressed: entry.onPlay,
              icon: const Icon(Icons.play_arrow_rounded),
            ),
        ],
      ),
      _Shape.tile => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: Center(child: cover)),
          const SizedBox(height: 4),
          title,
        ],
      ),
    };

    final playlist = entry.playlist;
    final view = Semantics(
      button: true,
      selected: open,
      child: FocusableActionDetector(
        mouseCursor: SystemMouseCursors.click,
        onShowHoverHighlight: (value) => setState(() => _hovered = value),
        onShowFocusHighlight: (value) => setState(() => _focused = value),
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) => show(),
          ),
        },
        child: MenuArea(
          onMenu: playlist == null
              ? null
              : (position) => unawaited(
                  showActions(
                    context,
                    position,
                    playlistActions(context, ref, playlist),
                    header: _title(context, playlist.name),
                  ),
                ),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: show,
            child: Container(
              margin: EdgeInsets.symmetric(vertical: touch ? 3 : 0),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              decoration: BoxDecoration(
                color: _dropping
                    ? AppColors.selected
                    : open || _hovered
                    ? AppColors.hover
                    : null,
                borderRadius: BorderRadius.circular(touch ? 10 : 6),
                border: Border.all(
                  color: _focused || _dropping
                      ? context.accent
                      // Without a pointer nothing else shows where a row ends.
                      : touch
                      ? const Color(0x1FFFFFFF)
                      : Colors.transparent,
                ),
              ),
              child: content,
            ),
          ),
        ),
      ),
    );
    if (playlist == null || !playlist.isEditableBy(user)) return view;
    return DragTarget<SongDrag>(
      onWillAcceptWithDetails: (_) {
        setState(() => _dropping = true);
        return true;
      },
      onLeave: (_) => setState(() => _dropping = false),
      onAcceptWithDetails: (details) {
        setState(() => _dropping = false);
        final songs = details.data.songs;
        unawaited(
          attempt(
            () => ref.read(playlistEditorProvider).add(playlist.id, songs),
            'Added ${count(songs.length, 'song')} to "${playlist.name}"',
          ),
        );
      },
      builder: (_, _, _) => view,
    );
  }

  static bool _isOpen(AppPage page, AppPage entry) => switch ((page, entry)) {
    (AlbumPage(:final id), AlbumPage(id: final other)) => id == other,
    (ArtistPage(:final id), ArtistPage(id: final other)) => id == other,
    (PlaylistPage(:final id), PlaylistPage(id: final other)) => id == other,
    (LikedPage(), LikedPage()) => true,
    (DownloadsPage(), DownloadsPage()) => true,
    _ => false,
  };
}

Widget _title(BuildContext context, String name) => Padding(
  padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
  child: Text(
    name,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: Theme.of(context).textTheme.titleSmall,
  ),
);

/// The cover of a list that the app makes itself.
class SpecialCover extends StatelessWidget {
  const SpecialCover(this.icon, {super.key, this.radius = 4});

  final IconData icon;
  final double radius;

  @override
  Widget build(BuildContext context) => AspectRatio(
    aspectRatio: 1,
    child: DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [context.accent, accentShade(context.accent)],
        ),
      ),
      child: FractionallySizedBox(
        widthFactor: 0.45,
        heightFactor: 0.45,
        child: FittedBox(child: Icon(icon, color: AppColors.text)),
      ),
    ),
  );
}
