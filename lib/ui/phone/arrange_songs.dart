import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../api/models.dart';
import '../../state/library.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/cover.dart';

/// Moves and removes the songs of a playlist with fingers. In the playlist
/// itself a drag scrolls.
Future<void> arrangeSongs(BuildContext context, String playlistId) =>
    showDialog<void>(
      context: context,
      builder: (_) => Dialog.fullscreen(
        backgroundColor: AppColors.surface,
        child: _ArrangeSongs(playlistId),
      ),
    );

class _ArrangeSongs extends ConsumerStatefulWidget {
  const _ArrangeSongs(this.id);

  final String id;

  @override
  ConsumerState<_ArrangeSongs> createState() => _ArrangeSongsState();
}

class _ArrangeSongsState extends ConsumerState<_ArrangeSongs> {
  /// How the list will look once the server has taken the change.
  List<Song>? _saving;

  Future<void> _change(List<Song> result, Future<void> Function() save) async {
    setState(() => _saving = result);
    await attempt(() async {
      await save();
      await ref.read(playlistProvider(widget.id).future);
    });
    if (mounted) setState(() => _saving = null);
  }

  @override
  Widget build(BuildContext context) {
    final editor = ref.read(playlistEditorProvider);
    final theme = Theme.of(context).textTheme;
    return Scaffold(
      backgroundColor: AppColors.surface,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        surfaceTintColor: Colors.transparent,
        automaticallyImplyLeading: false,
        title: Text('Arrange songs', style: theme.headlineSmall),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Done'),
          ),
          const SizedBox(width: 8),
        ],
        bottom: _saving == null
            ? null
            : const PreferredSize(
                preferredSize: Size.fromHeight(2),
                child: LinearProgressIndicator(
                  minHeight: 2,
                  semanticsLabel: 'Saving',
                ),
              ),
      ),
      body: AsyncView(
        ref.watch(playlistProvider(widget.id)),
        onRetry: () => ref.invalidate(playlistProvider(widget.id)),
        builder: (playlist) {
          final songs = _saving ?? playlist.songs;
          // One change at a time: each goes by position.
          return AbsorbPointer(
            absorbing: _saving != null,
            child: ReorderableListView.builder(
              buildDefaultDragHandles: false,
              padding: EdgeInsets.only(
                bottom: MediaQuery.paddingOf(context).bottom + 16,
              ),
              itemExtent: 60,
              itemCount: songs.length,
              proxyDecorator: (child, _, _) =>
                  Material(color: AppColors.raised, child: child),
              onReorderItem: (from, to) {
                if (from == to) return;
                // In front of which song, counted before it was taken out.
                final target = to > from ? to + 1 : to;
                final moved = [...songs];
                moved.insert(to, moved.removeAt(from));
                unawaited(
                  _change(moved, () => editor.move(playlist, {from}, target)),
                );
              },
              itemBuilder: (context, index) {
                final song = songs[index];
                return Row(
                  key: ValueKey((song.id, index)),
                  children: [
                    IconButton(
                      tooltip: 'Remove "${song.title}"',
                      onPressed: () => unawaited(
                        _change(
                          [...songs]..removeAt(index),
                          () => editor.remove(playlist, {index}),
                        ),
                      ),
                      icon: const Icon(Icons.remove_circle_outline_rounded),
                    ),
                    Cover(song.coverArt, size: 40),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            song.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.titleSmall,
                          ),
                          const SizedBox(height: 3),
                          Text(
                            song.artist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    DragHandle(index),
                  ],
                );
              },
            ),
          );
        },
      ),
    );
  }
}
