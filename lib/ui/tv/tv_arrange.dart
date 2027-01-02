import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../api/models.dart';
import '../../state/library.dart';
import '../../state/ui_state.dart';
import '../sidebar.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/cover.dart';
import 'remote.dart';

/// A playlist, or a list that the app makes itself. Those have no [playlist].
typedef ListedPlaylist = ({String id, String name, Playlist? playlist});

extension ListedIcon on ListedPlaylist {
  IconData get icon => switch (id) {
    likedId => Icons.favorite_rounded,
    downloadedId => Icons.download_rounded,
    _ => Icons.queue_music_rounded,
  };
}

/// Everything that is among the playlists, hidden or not.
final listedPlaylistsProvider = Provider<AsyncValue<List<ListedPlaylist>>>((
  ref,
) {
  final downloaded = ref.watch(
    downloadsProvider.select((downloads) => downloads.totalCount > 0),
  );
  return ref
      .watch(playlistsProvider)
      .whenData(
        (playlists) => [
          (id: likedId, name: 'Liked Songs', playlist: null),
          if (downloaded)
            (id: downloadedId, name: 'Downloaded', playlist: null),
          for (final one in playlists)
            (id: one.id, name: one.name, playlist: one),
        ],
      );
});

List<ListedPlaylist> arranged(
  List<ListedPlaylist> playlists,
  List<String> order,
) => inMyOrder(playlists, order, id: (one) => one.id, name: (one) => one.name);

/// Moves, hides and shows playlists with a remote control.
Future<void> arrangePlaylists(BuildContext context) => showDialog<void>(
  context: context,
  builder: (_) => const Dialog.fullscreen(
    backgroundColor: AppColors.surface,
    child: TvArrange(),
  ),
);

class TvArrange extends ConsumerStatefulWidget {
  const TvArrange({super.key});

  @override
  ConsumerState<TvArrange> createState() => _TvArrangeState();
}

class _TvArrangeState extends ConsumerState<TvArrange> {
  static const _rowHeight = 60.0;

  final _scroll = ScrollController();

  /// The playlist that follows the arrows.
  String? _carried;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  KeyEventResult _onKey(List<ListedPlaylist> all, KeyEvent event) {
    final from = all.indexWhere((one) => one.id == _carried);
    if (from < 0) return KeyEventResult.ignored;
    final step = switch (event.logicalKey) {
      LogicalKeyboardKey.arrowUp => -1,
      LogicalKeyboardKey.arrowDown => 1,
      // It would be left behind.
      LogicalKeyboardKey.arrowLeft || LogicalKeyboardKey.arrowRight => 0,
      _ => null,
    };
    if (step == null) return KeyEventResult.ignored;
    final to = from + step;
    if (event is KeyUpEvent || step == 0 || to < 0 || to >= all.length) {
      return KeyEventResult.handled;
    }
    final moved = [for (final one in all) one.id];
    moved.insert(to, moved.removeAt(from));
    ref
        .read(settingsProvider.notifier)
        .change((s) => s.copyWith(playlistOrder: moved));
    final position = _scroll.position;
    unawaited(
      position.animateTo(
        (to * _rowHeight - (position.viewportDimension - _rowHeight) / 2).clamp(
          0,
          position.maxScrollExtent,
        ),
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOut,
      ),
    );
    return KeyEventResult.handled;
  }

  void _toggle(String id, {required bool shown}) => ref
      .read(settingsProvider.notifier)
      .change(
        (s) => s.copyWith(
          hiddenPlaylists: shown
              ? {...s.hiddenPlaylists, id}
              : ({...s.hiddenPlaylists}..remove(id)),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final (order, hidden) = ref.watch(
      settingsProvider.select((s) => (s.playlistOrder, s.hiddenPlaylists)),
    );
    return PopScope(
      canPop: _carried == null,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) setState(() => _carried = null);
      },
      child: Center(
        child: SizedBox(
          width: 640,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 24, 12, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Arrange playlists',
                      style: theme.displaySmall!.copyWith(fontSize: 28),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      _carried == null
                          ? 'Press OK to move a playlist. The eye on the '
                                'right hides it.'
                          : 'Move it up or down, then press OK.',
                      style: theme.bodyMedium!.copyWith(
                        color: AppColors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: AsyncView(
                  ref.watch(listedPlaylistsProvider),
                  onRetry: () => ref.invalidate(playlistsProvider),
                  builder: (playlists) {
                    final all = arranged(playlists, order);
                    return Focus(
                      canRequestFocus: false,
                      skipTraversal: true,
                      onKeyEvent: (_, event) => _onKey(all, event),
                      child: ListView.builder(
                        controller: _scroll,
                        padding: const EdgeInsets.only(bottom: 24),
                        itemExtent: _rowHeight,
                        itemCount: all.length,
                        // Keeps the focus on a playlist that moves.
                        findChildIndexCallback: (key) {
                          final index = all.indexWhere(
                            (one) => ValueKey(one.id) == key,
                          );
                          return index < 0 ? null : index;
                        },
                        itemBuilder: (_, index) => _row(
                          all[index],
                          first: index == 0,
                          shown: !hidden.contains(all[index].id),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _row(ListedPlaylist one, {required bool first, required bool shown}) {
    final carried = one.id == _carried;
    return Row(
      key: ValueKey(one.id),
      children: [
        Expanded(
          child: Pressable(
            autofocus: first,
            onPress: () => setState(() => _carried = carried ? null : one.id),
            builder: (context, {required focused}) => Container(
              height: _rowHeight - 4,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              decoration: BoxDecoration(
                color: carried
                    ? AppColors.raised
                    : focused
                    ? AppColors.selected
                    : null,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: carried
                      ? context.accent
                      : focused
                      ? AppColors.text
                      : Colors.transparent,
                  width: 2,
                ),
              ),
              child: Opacity(
                opacity: shown ? 1 : 0.4,
                child: Row(
                  children: [
                    SizedBox.square(
                      dimension: 40,
                      child: one.playlist == null
                          ? SpecialCover(one.icon)
                          : Cover(one.playlist!.coverArt, icon: one.icon),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Text(
                        one.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                    ),
                    if (carried)
                      Icon(Icons.swap_vert_rounded, color: context.accent),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        IconButton(
          tooltip: shown ? 'Hide "${one.name}"' : 'Show "${one.name}"',
          isSelected: shown,
          onPressed: () => _toggle(one.id, shown: shown),
          icon: Icon(
            shown ? Icons.visibility_outlined : Icons.visibility_off_outlined,
          ),
        ),
        const SizedBox(width: 12),
      ],
    );
  }
}
