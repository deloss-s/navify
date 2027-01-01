import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../state/library.dart';
import '../../state/ui_state.dart';
import '../format.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/cover.dart';
import '../widgets/media_card.dart';
import '../widgets/track_table.dart';
import 'page_parts.dart';

class ArtistView extends ConsumerWidget {
  const ArtistView(this.id, {super.key, required this.storageKey});

  final String id;
  final int storageKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) => AsyncView(
    ref.watch(artistProvider(id)),
    loading: const PageSkeleton(),
    onRetry: () => ref.invalidate(artistProvider(id)),
    builder: (artist) {
      final info = ref.watch(artistInfoProvider(id)).value;
      final top = ref.watch(topSongsProvider(artist.name)).value ?? const [];
      final popular = top.take(5).toList();
      final albums = [...artist.albums]
        ..sort((a, b) => (b.year ?? 0).compareTo(a.year ?? 0));

      // All albums, the oldest first. Loaded only when asked for.
      Future<void> playAll({required bool shuffled}) => attempt(() async {
        final player = ref.read(playerProvider);
        final fetch = ref.read(fetchProvider);
        final full = await Future.wait([
          for (final album in albums.reversed) fetch.album(album.id),
        ]);
        final songs = [for (final album in full) ...album.songs];
        if (songs.isEmpty) return;
        shuffled
            ? await player.playShuffled(songs, source: artist.name)
            : await player.playSongs(songs, source: artist.name);
      });

      final reading = Theme.of(context).textTheme.bodyMedium!
          .copyWith(height: 1.55);
      return TintedPage(
        storageKey: storageKey,
        cover: artist.coverArt,
        slivers: [
          SliverToBoxAdapter(
            child: PageHeader(
              kind: 'Artist',
              title: artist.name,
              art: Cover(
                artist.coverArt,
                round: true,
                size: 208,
                icon: Icons.person_rounded,
              ),
              facts: [Text(count(albums.length, 'album'))],
              actions: [
                PlayCircle(
                  size: 52,
                  autofocus: context.isTv,
                  onPressed: albums.isEmpty
                      ? null
                      : () => playAll(shuffled: false),
                ),
                IconButton(
                  tooltip: 'Shuffle',
                  style: const ButtonStyle(
                    iconSize: WidgetStatePropertyAll(26),
                  ),
                  onPressed: albums.isEmpty
                      ? null
                      : () => playAll(shuffled: true),
                  icon: const Icon(Icons.shuffle_rounded),
                ),
                LikeButton(
                  artist.id,
                  liked: artist.starred,
                  kind: Likeable.artist,
                  size: 26,
                ),
              ],
            ),
          ),
          if (popular.isNotEmpty) ...[
            const SliverToBoxAdapter(child: SectionTitle('Popular')),
            SliverPadding(
              padding: tablePadding(context),
              sliver: TrackTable(songs: popular, source: artist.name),
            ),
          ],
          if (albums.isNotEmpty)
            SliverToBoxAdapter(
              child: CardRow(
                title: 'Albums',
                cards: [
                  for (final album in albums)
                    albumCard(ref, album, showYear: true),
                ],
              ),
            ),
          if (info != null && info.similar.isNotEmpty)
            SliverToBoxAdapter(
              child: CardRow(
                title: 'Similar artists',
                cards: [
                  for (final artist in info.similar) artistCard(ref, artist),
                ],
              ),
            ),
          if (info != null && info.biography.isNotEmpty) ...[
            const SliverToBoxAdapter(child: SectionTitle('About')),
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: context.gutter),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 680),
                    child: context.isTv
                        ? Text(info.biography, style: reading)
                        : SelectableText(info.biography, style: reading),
                  ),
                ),
              ),
            ),
          ],
        ],
      );
    },
  );
}
