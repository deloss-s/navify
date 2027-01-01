import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../api/models.dart';
import '../../state/library.dart';
import '../../state/session.dart';
import '../../state/ui_state.dart';
import '../format.dart';
import '../theme.dart';
import 'common.dart';
import 'cover.dart';
import 'download_button.dart';

PopupMenuItem<VoidCallback> menuItem(
  IconData icon,
  String text,
  VoidCallback action,
) => PopupMenuItem(
  value: action,
  height: 38,
  child: Row(
    children: [
      Icon(icon, size: 18),
      const SizedBox(width: 12),
      Flexible(child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis)),
    ],
  ),
);

/// Opens a menu as soon as the secondary button goes down. A tap recognizer
/// would wait for the release. Fingers hold instead.
class MenuArea extends StatelessWidget {
  const MenuArea({super.key, required this.onMenu, required this.child});

  final void Function(Offset position)? onMenu;
  final Widget child;

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: (event) {
      if (event.buttons == kSecondaryButton) onMenu?.call(event.position);
    },
    child: !context.isTouch || onMenu == null
        ? child
        : GestureDetector(
            onLongPressStart: (details) {
              unawaited(HapticFeedback.selectionClick());
              onMenu!(details.globalPosition);
            },
            child: child,
          ),
  );
}

/// Opens a menu and runs what was chosen: at [position] on the screen, or from
/// below with [header] on top when there is no mouse.
Future<void> showActions(
  BuildContext context,
  Offset position,
  List<PopupMenuEntry<VoidCallback>> items, {
  Widget? header,
}) async {
  if (context.isTouch || context.isTv) {
    final action = await showModalBottomSheet<VoidCallback>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: context.isTouch,
      constraints: const BoxConstraints(maxWidth: 560),
      builder: (sheet) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(bottom: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (context.isTv) const SizedBox(height: 20),
              if (header != null) ...[header, const PopupMenuDivider()],
              for (final (i, item) in items.indexed)
                item is PopupMenuItem<VoidCallback>
                    ? Semantics(
                        button: true,
                        child: InkWell(
                          autofocus: context.isTv && i == 0,
                          onTap: () => Navigator.pop(sheet, item.value),
                          child: Container(
                            constraints: const BoxConstraints(minHeight: 50),
                            padding: const EdgeInsets.symmetric(horizontal: 24),
                            child: item.child,
                          ),
                        ),
                      )
                    : item,
            ],
          ),
        ),
      ),
    );
    action?.call();
    return;
  }
  final overlay = Overlay.of(context).context.findRenderObject()! as RenderBox;
  final action = await showMenu(
    context: context,
    // At once, like the menus of the system.
    popUpAnimationStyle: AnimationStyle.noAnimation,
    position: RelativeRect.fromRect(
      overlay.globalToLocal(position) & Size.zero,
      Offset.zero & overlay.size,
    ),
    items: items,
  );
  action?.call();
}

/// The menu for one song or for several selected ones.
Future<void> showSongMenu(
  BuildContext context,
  WidgetRef ref,
  Offset position,
  List<Song> songs, {
  VoidCallback? onRemove,
  String removeLabel = 'Remove from this playlist',
  bool canDownload = true,
}) {
  final downloads = ref.read(downloadsProvider);
  final player = ref.read(playerProvider);
  final history = ref.read(historyProvider.notifier);
  final single = songs.length == 1 ? songs.single : null;
  final liked = songs.every(
    (song) => ref.read(likesProvider)[song.id] ?? song.starred,
  );
  final likes = ref.read(likesProvider.notifier);
  return showActions(context, position, header: _header(context, songs), [
    menuItem(Icons.playlist_play_rounded, 'Play next', () {
      player.playNext(songs);
      showMessage('Playing next');
    }),
    menuItem(Icons.queue_music_rounded, 'Add to queue', () {
      player.addToQueue(songs);
      showMessage('Added to queue');
    }),
    menuItem(
      Icons.playlist_add_rounded,
      'Add to playlist',
      () => unawaited(addToPlaylist(context, ref, songs)),
    ),
    if (canDownload && !songs.every((song) => downloads.isWanted(song.id)))
      menuItem(Icons.download_rounded, 'Download', () {
        downloads.keepSongs(songs);
        showMessage(downloadMessage(downloads));
      })
    else if (canDownload && songs.every((song) => downloads.isSingle(song.id)))
      menuItem(
        Icons.file_download_off_outlined,
        'Remove download',
        () => downloads.removeSongs(songs.map((song) => song.id)),
      ),
    if (onRemove != null)
      menuItem(Icons.playlist_remove_rounded, removeLabel, onRemove),
    if (single != null &&
        (single.albumId != null || single.artistId != null)) ...[
      const PopupMenuDivider(),
      if (single.albumId case final id?)
        menuItem(
          Icons.album_outlined,
          'Go to album',
          () => history.open(AlbumPage(id)),
        ),
      if (single.artistId case final id?)
        menuItem(
          Icons.person_outline_rounded,
          'Go to artist',
          () => history.open(ArtistPage(id)),
        ),
    ],
    const PopupMenuDivider(),
    menuItem(
      liked ? Icons.heart_broken_outlined : Icons.favorite_border_rounded,
      liked ? 'Unlike' : 'Like',
      () => unawaited(
        attempt(() async {
          for (final song in songs) {
            await likes.set(song.id, liked: !liked);
          }
        }),
      ),
    ),
  ]);
}

Widget _header(BuildContext context, List<Song> songs) {
  final theme = Theme.of(context).textTheme;
  final song = songs.length == 1 ? songs.single : null;
  return Padding(
    padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
    child: Row(
      children: [
        if (song != null) ...[
          Cover(song.coverArt, size: 44),
          const SizedBox(width: 14),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                song?.title ?? count(songs.length, 'song'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.titleSmall,
              ),
              if (song != null) ...[
                const SizedBox(height: 3),
                Text(
                  song.artist,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.bodySmall,
                ),
              ],
            ],
          ),
        ),
      ],
    ),
  );
}

/// Lets the user pick one of their playlists, or make a new one.
Future<void> addToPlaylist(
  BuildContext context,
  WidgetRef ref,
  List<Song> songs,
) async {
  final editor = ref.read(playlistEditorProvider);
  final chosen = await showDialog<Playlist>(
    context: context,
    builder: (context) => const _PlaylistDialog(),
  );
  if (chosen == null) return;
  if (chosen.id.isEmpty) {
    if (!context.mounted) return;
    final name = await askName(
      context,
      title: 'New playlist',
      action: 'Create',
      initial: songs.length == 1 ? songs.single.title : '',
    );
    if (name == null) return;
    await attempt(
      () => editor.create(name, songs),
      'Added ${count(songs.length, 'song')} to "$name"',
    );
  } else {
    await attempt(
      () => editor.add(chosen.id, songs),
      'Added ${count(songs.length, 'song')} to "${chosen.name}"',
    );
  }
}

class _PlaylistDialog extends ConsumerWidget {
  const _PlaylistDialog();

  static const _newPlaylist = Playlist(id: '', name: '');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(sessionProvider.select((s) => s.username));
    return SimpleDialog(
      title: Text(
        'Add to playlist',
        style: Theme.of(context).textTheme.headlineSmall,
      ),
      children: [
        SizedBox(
          width: 360,
          height: 360,
          child: AsyncView(
            ref.watch(playlistsProvider),
            onRetry: () => ref.invalidate(playlistsProvider),
            builder: (playlists) {
              final editable = [
                for (final playlist in playlists)
                  if (playlist.isEditableBy(user)) playlist,
              ];
              return ListView.builder(
                itemCount: editable.length + 1,
                itemBuilder: (context, index) {
                  final playlist = index == 0
                      ? _newPlaylist
                      : editable[index - 1];
                  return ListTile(
                    autofocus: index == 0,
                    leading: Icon(
                      index == 0
                          ? Icons.add_rounded
                          : Icons.queue_music_rounded,
                    ),
                    title: Text(
                      index == 0 ? 'New playlist' : playlist.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: index == 0
                        ? null
                        : Text(count(playlist.songCount, 'song')),
                    onTap: () => Navigator.pop(context, playlist),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }
}
