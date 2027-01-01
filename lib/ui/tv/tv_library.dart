import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../api/models.dart';
import '../../state/library.dart';
import '../../state/session.dart';
import '../../state/ui_state.dart';
import '../format.dart';
import '../sidebar.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/cover_editor.dart';
import '../widgets/media_card.dart';

/// What the library shows, kept while other pages are open.
final tvLibraryProvider =
    NotifierProvider<TvLibraryNotifier, (LibraryFilter, LibrarySort)>(
      TvLibraryNotifier.new,
    );

class TvLibraryNotifier extends Notifier<(LibraryFilter, LibrarySort)> {
  @override
  (LibraryFilter, LibrarySort) build() =>
      (LibraryFilter.playlists, LibrarySort.name);

  /// The orders that make sense here. Playlists cannot be arranged with a
  /// remote control.
  static List<LibrarySort> sorts(LibraryFilter filter) => [
    for (final sort in LibrarySort.of(filter))
      if (sort != LibrarySort.custom) sort,
  ];

  void filter(LibraryFilter filter) => state = (filter, sorts(filter).first);

  void sort(LibrarySort sort) => state = (state.$1, sort);
}

/// Your Library as a page of covers.
class TvLibraryView extends ConsumerWidget {
  const TvLibraryView({super.key, required this.storageKey});

  final int storageKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (filter, sort) = ref.watch(tvLibraryProvider);
    final library = ref.read(tvLibraryProvider.notifier);
    return CustomScrollView(
      key: PageStorageKey((storageKey, filter)),
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              context.gutter,
              28,
              context.gutter,
              14,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Your Library',
                  style: Theme.of(context).textTheme.displaySmall!
                      .copyWith(fontSize: 32),
                ),
                const SizedBox(height: 14),
                Row(
                  spacing: 8,
                  children: [
                    for (final one in LibraryFilter.values)
                      PillButton(
                        label: one.label,
                        selected: one == filter,
                        onSelected: () => library.filter(one),
                      ),
                    const Spacer(),
                    if (TvLibraryNotifier.sorts(filter).length > 1)
                      PopupMenuButton<LibrarySort>(
                        tooltip: 'Sort',
                        initialValue: sort,
                        onSelected: library.sort,
                        itemBuilder: (_) => [
                          for (final sort in TvLibraryNotifier.sorts(filter))
                            PopupMenuItem(value: sort, child: Text(sort.label)),
                        ],
                        child: Padding(
                          padding: const EdgeInsets.all(10),
                          child: Row(
                            children: [
                              const Icon(Icons.sort_rounded, size: 18),
                              const SizedBox(width: 8),
                              Text(sort.label),
                            ],
                          ),
                        ),
                      ),
                    if (filter == LibraryFilter.playlists)
                      IconButton(
                        tooltip: 'New playlist',
                        onPressed: () => unawaited(_create(context, ref)),
                        icon: const Icon(Icons.add_rounded),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
        switch (filter) {
          LibraryFilter.playlists => _playlists(context, ref, sort),
          LibraryFilter.albums => _grid(
            context,
            ref.watch(albumsProvider),
            sort: (a, b) => switch (sort) {
              LibrarySort.recent => _newest(a.created, b.created),
              LibrarySort.artist when a.artist != b.artist => _byText(
                a.artist,
                b.artist,
              ),
              _ => _byText(a.name, b.name),
            },
            card: (album) => albumCard(ref, album),
            onRetry: () => ref.invalidate(albumsProvider),
            empty: 'No albums yet',
          ),
          LibraryFilter.artists => _grid(
            context,
            ref.watch(artistsProvider),
            sort: (a, b) => _byText(a.name, b.name),
            card: (artist) => artistCard(ref, artist),
            onRetry: () => ref.invalidate(artistsProvider),
            empty: 'No artists yet',
          ),
        },
        const SliverPadding(padding: EdgeInsets.only(bottom: 32)),
      ],
    );
  }

  static int _byText(String a, String b) =>
      a.toLowerCase().compareTo(b.toLowerCase());

  static int _newest(DateTime? a, DateTime? b) {
    final old = DateTime(0);
    return (b ?? old).compareTo(a ?? old);
  }

  Widget _playlists(BuildContext context, WidgetRef ref, LibrarySort sort) {
    final user = ref.watch(sessionProvider.select((s) => s.username));
    final history = ref.read(historyProvider.notifier);
    final downloaded = ref.watch(
      downloadsProvider.select((downloads) => downloads.readyCount),
    );
    return _grid<Playlist>(
      context,
      ref.watch(playlistsProvider),
      first: [
        MediaCard(
          title: 'Liked Songs',
          subtitle: 'Songs you liked',
          cover: null,
          art: const SpecialCover(Icons.favorite_rounded, radius: 6),
          onOpen: () => history.open(const LikedPage()),
        ),
        if (downloaded > 0)
          MediaCard(
            title: 'Downloaded',
            subtitle: count(downloaded, 'song'),
            cover: null,
            art: const SpecialCover(Icons.download_rounded, radius: 6),
            onOpen: () => history.open(const DownloadsPage()),
          ),
      ],
      sort: (a, b) => sort == LibrarySort.recent
          ? _newest(a.created, b.created)
          : _byText(a.name, b.name),
      card: (playlist) => playlistCard(ref, playlist, user),
      onRetry: () => ref.invalidate(playlistsProvider),
    );
  }

  Widget _grid<T>(
    BuildContext context,
    AsyncValue<List<T>> value, {
    List<Widget> first = const [],
    required int Function(T a, T b) sort,
    required Widget Function(T item) card,
    required VoidCallback onRetry,
    String empty = '',
  }) {
    if (!value.hasValue) {
      return SliverToBoxAdapter(
        child: value.hasError
            ? ErrorNotice(value.error!, onRetry: onRetry)
            : const Padding(
                padding: EdgeInsets.all(48),
                child: Center(child: CircularProgressIndicator()),
              ),
      );
    }
    final items = [...value.requireValue]..sort(sort);
    final total = first.length + items.length;
    if (total == 0) {
      return SliverToBoxAdapter(
        child: Notice(icon: Icons.library_music_outlined, text: empty),
      );
    }
    return SliverPadding(
      // The cards have a border of 10 themselves.
      padding: EdgeInsets.symmetric(horizontal: context.gutter - 10),
      sliver: SliverGrid.builder(
        gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: MediaCard.width(context) + 12,
          mainAxisExtent: MediaCard.height(context) + 8,
        ),
        itemCount: total,
        itemBuilder: (_, index) => index < first.length
            ? first[index]
            : card(items[index - first.length]),
      ),
    );
  }

  Future<void> _create(BuildContext context, WidgetRef ref) async {
    final editor = ref.read(playlistEditorProvider);
    final history = ref.read(historyProvider.notifier);
    final name = await askName(
      context,
      title: 'New playlist',
      action: 'Create',
    );
    if (name == null) return;
    await attempt(() async {
      final playlist = await editor.create(name);
      history.open(PlaylistPage(playlist.id));
    });
  }
}
