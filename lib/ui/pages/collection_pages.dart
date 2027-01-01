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
import '../widgets/cover.dart';
import '../widgets/download_button.dart';
import '../widgets/playlist_actions.dart';
import '../widgets/song_menu.dart';
import '../widgets/track_table.dart';
import 'page_parts.dart';

class AlbumView extends ConsumerWidget {
  const AlbumView(this.id, {super.key, required this.storageKey});

  final String id;
  final int storageKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) => AsyncView(
    ref.watch(albumProvider(id)),
    loading: const PageSkeleton(),
    onRetry: () => ref.invalidate(albumProvider(id)),
    builder: (album) => TintedPage(
      storageKey: storageKey,
      cover: album.coverArt,
      slivers: [
        SliverToBoxAdapter(
          child: PageHeader(
            kind: 'Album',
            title: album.name,
            art: Cover(album.coverArt, radius: 8, size: 208),
            facts: [
              LinkText(
                album.artist,
                style: const TextStyle(fontWeight: FontWeight.w700),
                onTap: album.artistId == null
                    ? null
                    : () => ref
                          .read(historyProvider.notifier)
                          .open(ArtistPage(album.artistId!)),
              ),
              if (album.year != null) Text('${album.year}'),
              Text(count(album.songs.length, 'song')),
              Text(formatLength(album.duration)),
            ],
            actions: [
              ...playActions(ref, album.songs, album.name),
              DownloadButton(
                songs: album.songs,
                isKept: (downloads) => downloads.albums.containsKey(id),
                onKeep: (downloads) => downloads.keepAlbum(album),
                onRemove: (downloads) => downloads.removeAlbum(id),
              ),
              LikeButton(
                album.id,
                liked: album.starred,
                kind: Likeable.album,
                size: 26,
              ),
              _MoreButton(
                (position) => showSongMenu(
                  context,
                  ref,
                  position,
                  album.songs,
                  canDownload: false,
                ),
              ),
            ],
          ),
        ),
        SliverPadding(
          padding: tablePadding(context),
          sliver: TrackTable(
            songs: album.songs,
            source: album.name,
            album: true,
          ),
        ),
      ],
    ),
  );
}

class PlaylistView extends ConsumerWidget {
  const PlaylistView(this.id, {super.key, required this.storageKey});

  final String id;
  final int storageKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(sessionProvider.select((s) => s.username));
    return AsyncView(
      ref.watch(playlistProvider(id)),
      loading: const PageSkeleton(),
      onRetry: () => ref.invalidate(playlistProvider(id)),
      builder: (playlist) {
        final editor = ref.read(playlistEditorProvider);
        final editable = playlist.isEditableBy(user);
        final smart = playlist.isSmartFor(user);
        return TintedPage(
          storageKey: storageKey,
          cover: playlist.coverArt,
          slivers: [
            SliverToBoxAdapter(
              child: PageHeader(
                kind: smart ? 'Smart playlist' : 'Playlist',
                title: playlist.name,
                note: playlist.comment,
                art: Cover(
                  playlist.coverArt,
                  radius: 8,
                  size: 208,
                  icon: Icons.queue_music_rounded,
                ),
                facts: [
                  if (smart) const Text('Updated by the server'),
                  if (!playlist.isOwnedBy(user)) Text('By ${playlist.owner}'),
                  Text(count(playlist.songs.length, 'song')),
                  if (playlist.songs.isNotEmpty)
                    Text(formatLength(playlist.duration)),
                ],
                actions: [
                  ...playActions(ref, playlist.songs, playlist.name),
                  DownloadButton(
                    songs: playlist.songs,
                    isKept: (downloads) => downloads.playlists.containsKey(id),
                    onKeep: (downloads) => downloads.keepPlaylist(playlist),
                    onRemove: (downloads) => downloads.removePlaylist(id),
                  ),
                  if (playlist.isOwnedBy(user))
                    _MoreButton(
                      (position) => showActions(
                        context,
                        position,
                        playlistActions(context, ref, playlist, inHeader: true),
                      ),
                    ),
                ],
              ),
            ),
            if (playlist.songs.isEmpty)
              SliverToBoxAdapter(
                child: Notice(
                  icon: Icons.queue_music_rounded,
                  text: 'This playlist is empty',
                  detail: editable && context.isTv
                      ? 'Hold OK on a song and choose Add to playlist.'
                      : editable && context.isTouch
                      ? 'Hold a song and choose Add to playlist.'
                      : editable
                      ? 'Drag songs onto it, or right-click a song and choose '
                            'Add to playlist.'
                      : null,
                ),
              ),
            SliverPadding(
              padding: tablePadding(context),
              sliver: TrackTable(
                songs: playlist.songs,
                source: playlist.name,
                onRemove: !editable
                    ? null
                    : (indexes) => unawaited(
                        attempt(() => editor.remove(playlist, indexes)),
                      ),
                onMove: !editable
                    ? null
                    : (indexes, target) => unawaited(
                        attempt(() => editor.move(playlist, indexes, target)),
                      ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class LikedView extends ConsumerWidget {
  const LikedView({super.key, required this.storageKey});

  final int storageKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) => AsyncView(
    ref.watch(starredProvider),
    loading: const PageSkeleton(),
    onRetry: () => ref.invalidate(starredProvider),
    builder: (songs) => _SongsPage(
      storageKey: storageKey,
      kind: 'Playlist',
      title: 'Liked Songs',
      art: const SpecialCover(Icons.favorite_rounded, radius: 8),
      color: accentShade(context.accent),
      songs: songs,
      actions: [
        DownloadButton(
          songs: songs,
          isKept: (downloads) => downloads.liked != null,
          onKeep: (downloads) => downloads.keepLiked(songs),
          onRemove: (downloads) => downloads.removeLiked(),
        ),
      ],
      empty: Notice(
        icon: Icons.favorite_border_rounded,
        text: 'Songs you like will appear here',
        detail: context.isTv
            ? 'Hold OK on a song and choose Like.'
            : context.isTouch
            ? 'Hold a song and choose Like.'
            : 'Press the heart next to a song.',
      ),
    ),
  );
}

/// Everything that can be played without the server.
class DownloadsView extends ConsumerWidget {
  const DownloadsView({super.key, required this.storageKey});

  final int storageKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final downloads = ref.watch(downloadsProvider);
    return _SongsPage(
      storageKey: storageKey,
      kind: 'On this ${context.device}',
      title: 'Downloaded',
      art: const SpecialCover(Icons.download_rounded, radius: 8),
      color: accentShade(context.accent),
      songs: downloads.songs.toList(),
      empty: Notice(
        icon: Icons.download_for_offline_outlined,
        text: downloads.totalCount > 0
            ? 'The first songs are on their way'
            : 'Nothing is downloaded',
        detail: 'Press the arrow on the page of a playlist or an album.',
      ),
    );
  }
}

class GenreView extends ConsumerWidget {
  const GenreView(this.name, {super.key, required this.storageKey});

  final String name;
  final int storageKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) => AsyncView(
    ref.watch(genreSongsProvider(name)),
    loading: const PageSkeleton(),
    onRetry: () => ref.invalidate(genreSongsProvider(name)),
    builder: (songs) => _SongsPage(
      storageKey: storageKey,
      kind: 'Genre',
      title: name,
      art: Cover(songs.firstOrNull?.coverArt, radius: 8, size: 208),
      color: genreColor(name),
      songs: songs,
      empty: const Notice(
        icon: Icons.music_off_rounded,
        text: 'No songs in this genre',
      ),
    ),
  );
}

/// A steady color for a genre, dark enough for white text.
Color genreColor(String name) {
  final hash = name.runes.fold(7, (hash, rune) => (hash * 31 + rune) & 0xFFFF);
  return HSLColor.fromAHSL(1, (hash % 360).toDouble(), 0.42, 0.27).toColor();
}

class _SongsPage extends ConsumerWidget {
  const _SongsPage({
    required this.storageKey,
    required this.kind,
    required this.title,
    required this.art,
    required this.color,
    required this.songs,
    required this.empty,
    this.actions = const [],
  });

  final int storageKey;
  final String kind;
  final String title;
  final Widget art;
  final Color color;
  final List<Song> songs;
  final Widget empty;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context, WidgetRef ref) => TintedPage(
    storageKey: storageKey,
    color: color,
    slivers: [
      SliverToBoxAdapter(
        child: PageHeader(
          kind: kind,
          title: title,
          art: art,
          facts: [
            Text(count(songs.length, 'song')),
            if (songs.isNotEmpty)
              Text(
                formatLength(
                  songs.fold(Duration.zero, (sum, song) => sum + song.duration),
                ),
              ),
          ],
          actions: [...playActions(ref, songs, title), ...actions],
        ),
      ),
      if (songs.isEmpty) SliverToBoxAdapter(child: empty),
      SliverPadding(
        padding: tablePadding(context),
        sliver: TrackTable(songs: songs, source: title),
      ),
    ],
  );
}

class _MoreButton extends StatelessWidget {
  const _MoreButton(this.open);

  final Future<void> Function(Offset position) open;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: 'More',
    style: const ButtonStyle(iconSize: WidgetStatePropertyAll(26)),
    onPressed: () {
      final box = context.findRenderObject()! as RenderBox;
      unawaited(open(box.localToGlobal(box.size.bottomLeft(Offset.zero))));
    },
    icon: const Icon(Icons.more_horiz_rounded),
  );
}
