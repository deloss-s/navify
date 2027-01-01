import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../api/models.dart';
import '../../state/library.dart';
import '../../state/session.dart';
import '../../state/ui_state.dart';
import '../theme.dart';
import '../top_bar.dart';
import '../tv/tv_search_field.dart';
import '../widgets/common.dart';
import '../widgets/cover.dart';
import '../widgets/media_card.dart';
import '../widgets/track_table.dart';
import 'collection_pages.dart';
import 'page_parts.dart';

class SearchView extends ConsumerStatefulWidget {
  const SearchView({super.key, required this.storageKey});

  final int storageKey;

  @override
  ConsumerState<SearchView> createState() => _SearchViewState();
}

class _SearchViewState extends ConsumerState<SearchView> {
  /// Stays on screen while the next results load.
  (String, SearchResults)? _shown;

  @override
  Widget build(BuildContext context) => context.isTv
      ? Column(
          children: [
            const TvSearchField(),
            Expanded(child: _found(context)),
          ],
        )
      : !context.isCompact
      ? _found(context)
      : Column(
          children: [
            // There is no top bar for it.
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 10, 16, 6),
              child: Center(child: SearchField()),
            ),
            Expanded(child: _found(context)),
          ],
        );

  Widget _found(BuildContext context) {
    final query = ref.watch(searchQueryProvider).trim();
    if (query.length < 2) {
      _shown = null;
      return _Genres(storageKey: widget.storageKey);
    }
    final found = ref.watch(searchProvider(query));
    if (found.hasValue) _shown = (query, found.requireValue);
    if (found.hasError && !found.isLoading) {
      return ErrorNotice(
        found.error!,
        onRetry: () => ref.invalidate(searchProvider(query)),
      );
    }
    final shown = _shown;
    if (shown == null) {
      return const SingleChildScrollView(
        padding: EdgeInsets.only(top: 24),
        child: SkeletonRows(),
      );
    }
    return _results(context, shown.$1, shown.$2);
  }

  Widget _results(BuildContext context, String query, SearchResults results) {
    final user = ref.watch(sessionProvider.select((s) => s.username));
    // The server does not search playlists.
    final playlists = [
      for (final playlist in ref.watch(playlistsProvider).value ?? <Playlist>[])
        if (playlist.name.toLowerCase().contains(query.toLowerCase())) playlist,
    ];
    if (results.isEmpty && playlists.isEmpty) {
      return Notice(
        icon: Icons.search_off_rounded,
        text: 'Nothing found for "$query"',
        detail: 'Check the spelling or try fewer words.',
      );
    }
    final top = topResult(results, query);
    return CustomScrollView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      key: PageStorageKey(widget.storageKey),
      slivers: [
        if (top != null) ...[
          const SliverToBoxAdapter(child: SectionTitle('Top result')),
          SliverToBoxAdapter(child: _TopResult(top)),
        ],
        if (results.songs.isNotEmpty) ...[
          const SliverToBoxAdapter(child: SectionTitle('Songs')),
          SliverPadding(
            padding: tablePadding(context),
            sliver: TrackTable(songs: results.songs, source: 'Search: $query'),
          ),
        ],
        if (results.artists.isNotEmpty)
          SliverToBoxAdapter(
            child: CardRow(
              key: const PageStorageKey('artists'),
              title: 'Artists',
              cards: [
                for (final artist in results.artists) artistCard(ref, artist),
              ],
            ),
          ),
        if (results.albums.isNotEmpty)
          SliverToBoxAdapter(
            child: CardRow(
              key: const PageStorageKey('albums'),
              title: 'Albums',
              cards: [
                for (final album in results.albums) albumCard(ref, album),
              ],
            ),
          ),
        if (playlists.isNotEmpty)
          SliverToBoxAdapter(
            child: CardRow(
              key: const PageStorageKey('playlists'),
              title: 'Playlists',
              cards: [
                for (final playlist in playlists)
                  playlistCard(ref, playlist, user),
              ],
            ),
          ),
        const SliverPadding(padding: EdgeInsets.only(bottom: 32)),
      ],
    );
  }
}

/// The best match: an [Artist], [Album] or [Song]. The closer the name is to
/// [query] the better, and artists come before albums and songs.
Object? topResult(SearchResults results, String query) {
  final wanted = query.toLowerCase();
  int distance(String name) {
    final lower = name.toLowerCase();
    if (lower == wanted) return 0;
    if (lower.startsWith(wanted)) return 1;
    return lower.contains(wanted) ? 2 : 3;
  }

  Object? best;
  var bestDistance = 4;
  for (final (item, name) in [
    for (final artist in results.artists) (artist as Object, artist.name),
    for (final album in results.albums) (album, album.name),
    for (final song in results.songs) (song, song.title),
  ]) {
    if (distance(name) < bestDistance) {
      best = item;
      bestDistance = distance(name);
    }
  }
  return best;
}

class _TopResult extends ConsumerWidget {
  const _TopResult(this.item);

  final Object item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final item = this.item;
    final history = ref.read(historyProvider.notifier);
    final (title, kind, cover, open, play) = switch (item) {
      Artist() => (
        item.name,
        'Artist',
        item.coverArt,
        () => history.open(ArtistPage(item.id)),
        null,
      ),
      Album() => (
        item.name,
        'Album · ${item.artist}',
        item.coverArt,
        () => history.open(AlbumPage(item.id)),
        () => unawaited(playAlbum(ref, item.id)),
      ),
      _ => _song(ref, item as Song),
    };
    final theme = Theme.of(context).textTheme;
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: context.gutter),
      child: Align(
        alignment: Alignment.centerLeft,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Material(
            color: AppColors.raised,
            borderRadius: BorderRadius.circular(10),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: open,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    Cover(
                      cover,
                      size: 88,
                      radius: 6,
                      round: item is Artist,
                      icon: item is Artist
                          ? Icons.person_rounded
                          : Icons.album_rounded,
                    ),
                    const SizedBox(width: 18),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.headlineSmall,
                          ),
                          const SizedBox(height: 6),
                          Text(
                            kind,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    if (play != null) PlayCircle(size: 44, onPressed: play),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  (String, String, String?, VoidCallback, VoidCallback?) _song(
    WidgetRef ref,
    Song song,
  ) {
    void play() => unawaited(
      ref.read(playerProvider).playSongs([song], source: song.title),
    );
    return (
      song.title,
      'Song · ${song.artist}',
      song.coverArt,
      song.albumId == null
          ? play
          : () => ref
                .read(historyProvider.notifier)
                .open(AlbumPage(song.albumId!)),
      play,
    );
  }
}

class _Genres extends ConsumerWidget {
  const _Genres({required this.storageKey});

  final int storageKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) => AsyncView(
    ref.watch(genresProvider),
    onRetry: () => ref.invalidate(genresProvider),
    builder: (genres) => genres.isEmpty
        ? const Notice(
            icon: Icons.search_rounded,
            text: 'Search your library',
            detail: 'Type at least two letters.',
          )
        : CustomScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            key: PageStorageKey(storageKey),
            slivers: [
              const SliverToBoxAdapter(child: SectionTitle('Browse genres')),
              SliverPadding(
                padding: EdgeInsets.fromLTRB(
                  context.gutter,
                  0,
                  context.gutter,
                  32,
                ),
                sliver: SliverGrid.builder(
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 220,
                    mainAxisExtent: 96,
                    crossAxisSpacing: 14,
                    mainAxisSpacing: 14,
                  ),
                  itemCount: genres.length,
                  itemBuilder: (context, index) {
                    final genre = genres[index];
                    return Material(
                      color: genreColor(genre.name),
                      borderRadius: BorderRadius.circular(8),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () => ref
                            .read(historyProvider.notifier)
                            .open(GenrePage(genre.name)),
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Text(
                            genre.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.titleSmall!
                                .copyWith(fontSize: 16),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
  );
}
