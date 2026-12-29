import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../api/models.dart';
import '../state/library.dart';
import '../state/session.dart';
import '../state/ui_state.dart';
import 'format.dart';
import 'theme.dart';
import 'widgets/common.dart';
import 'widgets/cover.dart';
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
  artist('Artist');

  const LibrarySort(this.label);

  final String label;

  static List<LibrarySort> of(LibraryFilter filter) => switch (filter) {
    LibraryFilter.playlists => [name, recent],
    LibraryFilter.albums => [recent, name, artist],
    LibraryFilter.artists => [name],
  };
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
    this.liked = false,
    this.added,
    this.artist = '',
    this.playlist,
    this.onPlay,
  });

  final String title;
  final String subtitle;
  final AppPage page;
  final String? cover;
  final IconData icon;
  final bool round;

  /// The list of liked songs, which has a heart for a cover.
  final bool liked;
  final DateTime? added;
  final String artist;
  final Playlist? playlist;
  final VoidCallback? onPlay;
}

/// Your Library: everything on the server, on the left side of the window.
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

  /// Filters by the search field and sorts.
  List<_Entry> _arrange(List<_Entry> entries) {
    final query = _searching ? _search.text.trim().toLowerCase() : '';
    int byName(_Entry a, _Entry b) =>
        a.title.toLowerCase().compareTo(b.title.toLowerCase());
    final shown = [
      for (final entry in entries)
        if (query.isEmpty ||
            entry.title.toLowerCase().contains(query) ||
            entry.artist.toLowerCase().contains(query))
          entry,
    ];
    final old = DateTime(0);
    shown.sort(switch (_sorts[_filter]!) {
      LibrarySort.name => byName,
      LibrarySort.recent => (a, b) => (b.added ?? old).compareTo(
        a.added ?? old,
      ),
      LibrarySort.artist => (a, b) {
        final order = a.artist.toLowerCase().compareTo(b.artist.toLowerCase());
        return order != 0 ? order : byName(a, b);
      },
    });
    return [
      if (_filter == LibraryFilter.playlists && query.isEmpty)
        const _Entry(
          title: 'Liked Songs',
          subtitle: 'Songs you liked',
          page: LikedPage(),
          liked: true,
        ),
      ...shown,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final entries = _entries();
    final grid = ref.watch(settingsProvider.select((s) => s.libraryGrid));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _header(context),
        if (!widget.collapsed) ...[_filters(), _tools(context, grid: grid)],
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
              final shown = _arrange(all);
              if (shown.isEmpty) {
                return widget.collapsed
                    ? const SizedBox()
                    : Notice(
                        icon: Icons.search_off_rounded,
                        text: _searching && _search.text.isNotEmpty
                            ? 'Nothing found'
                            : 'Nothing here yet',
                      );
              }
              if (grid && !widget.collapsed) {
                return GridView.builder(
                  padding: const EdgeInsets.all(8),
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 130,
                    childAspectRatio: 0.8,
                    crossAxisSpacing: 4,
                    mainAxisSpacing: 4,
                  ),
                  itemCount: shown.length,
                  itemBuilder: (_, i) => _EntryView(shown[i], _Shape.tile),
                );
              }
              return ListView.builder(
                padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                itemExtent: 60,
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
          toggle,
          const SizedBox(width: 4),
          Expanded(
            child: Text(
              'Your Library',
              style: Theme.of(context).textTheme.titleSmall,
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
          ChoiceChip(
            label: Text(filter.label),
            selected: _filter == filter,
            showCheckmark: false,
            labelStyle: TextStyle(
              fontFamily: 'Inter',
              fontSize: 12.5,
              fontWeight: FontWeight.w500,
              color: _filter == filter ? AppColors.onAccent : AppColors.text,
            ),
            backgroundColor: AppColors.raised,
            selectedColor: AppColors.accent,
            side: BorderSide.none,
            shape: const StadiumBorder(),
            onSelected: (_) => setState(() => _filter = filter),
          ),
      ],
    ),
  );

  Widget _tools(BuildContext context, {required bool grid}) => SizedBox(
    height: 40,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Row(
        children: [
          IconButton(
            tooltip: _searching ? 'Close search' : 'Search in library',
            onPressed: () => setState(() {
              _searching = !_searching;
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
                : const SizedBox(),
          ),
          if (!_searching && LibrarySort.of(_filter).length > 1)
            PopupMenuButton<LibrarySort>(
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
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            ),
          IconButton(
            tooltip: grid ? 'Show as list' : 'Show as grid',
            onPressed: () => ref
                .read(settingsProvider.notifier)
                .change((s) => s.copyWith(libraryGrid: !s.libraryGrid)),
            icon: Icon(
              grid ? Icons.view_list_rounded : Icons.grid_view_rounded,
              size: 18,
            ),
          ),
        ],
      ),
    ),
  );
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
    final theme = Theme.of(context).textTheme;
    final user = ref.watch(sessionProvider.select((s) => s.username));
    final open = ref.watch(
      historyProvider.select((h) => _isOpen(h.page, entry.page)),
    );
    void show() => ref.read(historyProvider.notifier).open(entry.page);

    final cover = entry.liked
        ? const LikedCover()
        : Cover(entry.cover, icon: entry.icon, round: entry.round);
    final title = Text(
      entry.title,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: theme.titleSmall!.copyWith(
        fontSize: 13.5,
        color: open ? AppColors.accent : null,
      ),
    );
    final subtitle = Text(
      entry.subtitle,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: theme.bodySmall,
    );
    final content = switch (widget.shape) {
      _Shape.cover => Tooltip(
        message: entry.title,
        child: Center(child: cover),
      ),
      _Shape.row => Row(
        children: [
          SizedBox.square(dimension: 44, child: cover),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [title, const SizedBox(height: 3), subtitle],
            ),
          ),
          if (_hovered && entry.onPlay != null)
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
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: show,
          onSecondaryTapUp: playlist == null
              ? null
              : (details) => unawaited(
                  showActions(
                    context,
                    details.globalPosition,
                    playlistActions(context, ref, playlist),
                  ),
                ),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            decoration: BoxDecoration(
              color: _dropping
                  ? AppColors.selected
                  : open || _hovered
                  ? AppColors.hover
                  : null,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(
                color: _focused || _dropping
                    ? AppColors.accent
                    : Colors.transparent,
              ),
            ),
            child: content,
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
    _ => false,
  };
}

/// The cover of Liked Songs.
class LikedCover extends StatelessWidget {
  const LikedCover({super.key, this.radius = 4});

  final double radius;

  @override
  Widget build(BuildContext context) => AspectRatio(
    aspectRatio: 1,
    child: DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [AppColors.accent, Color(0xFF8C3B5E)],
        ),
      ),
      child: const FractionallySizedBox(
        widthFactor: 0.45,
        heightFactor: 0.45,
        child: FittedBox(
          child: Icon(Icons.favorite_rounded, color: AppColors.text),
        ),
      ),
    ),
  );
}
