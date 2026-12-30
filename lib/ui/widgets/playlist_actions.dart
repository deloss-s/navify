import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../api/models.dart';
import '../../state/library.dart';
import '../../state/session.dart';
import '../../state/ui_state.dart';
import 'common.dart';
import 'cover_editor.dart';
import 'media_card.dart';
import 'song_menu.dart';

/// What can be done with a playlist. Smart ones can get another cover, those of
/// others can only be played.
List<PopupMenuEntry<VoidCallback>> playlistActions(
  BuildContext context,
  WidgetRef ref,
  Playlist playlist,
) => [
  menuItem(
    Icons.play_arrow_rounded,
    'Play',
    () => unawaited(playPlaylist(ref, playlist.id)),
  ),
  if (playlist.isOwnedBy(ref.read(sessionProvider).username))
    menuItem(
      Icons.palette_outlined,
      'Edit cover',
      () => unawaited(editCover(context, playlist)),
    ),
  if (playlist.isEditableBy(ref.read(sessionProvider).username)) ...[
    menuItem(
      Icons.edit_outlined,
      'Rename',
      () => unawaited(renamePlaylist(context, ref, playlist)),
    ),
    menuItem(
      Icons.delete_outline_rounded,
      'Delete',
      () => unawaited(deletePlaylist(context, ref, playlist)),
    ),
  ],
];

Future<void> renamePlaylist(
  BuildContext context,
  WidgetRef ref,
  Playlist playlist,
) async {
  final editor = ref.read(playlistEditorProvider);
  final name = await askName(
    context,
    title: 'Rename playlist',
    action: 'Rename',
    initial: playlist.name,
  );
  if (name == null || name == playlist.name) return;
  await attempt(() => editor.rename(playlist.id, name));
}

Future<void> deletePlaylist(
  BuildContext context,
  WidgetRef ref,
  Playlist playlist,
) async {
  final editor = ref.read(playlistEditorProvider);
  final history = ref.read(historyProvider.notifier);
  final sure = await confirm(
    context,
    title: 'Delete playlist?',
    text:
        '"${playlist.name}" will be deleted from the server. The songs stay '
        'in your library.',
    action: 'Delete',
  );
  if (!sure) return;
  if (await attempt(() => editor.delete(playlist.id), 'Playlist deleted')) {
    history.forget(PlaylistPage(playlist.id));
  }
}
