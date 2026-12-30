import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../state/ui_state.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/cover.dart';
import 'player_page.dart';

/// What plays now, as a strip that opens the full player when it is tapped or
/// pulled up. A wide window has room for more buttons.
class MiniPlayer extends ConsumerWidget {
  const MiniPlayer({super.key, this.wide = false});

  final bool wide;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final player = ref.watch(playerProvider);
    final song = player.current;
    if (song == null) return const SizedBox();
    final theme = Theme.of(context).textTheme;
    final panel = ref.watch(settingsProvider.select((s) => s.panelOpen))
        ? ref.watch(sidePanelProvider)
        : null;
    final toggle = ref.read(sidePanelProvider.notifier).toggle;
    void open() => unawaited(showPlayer(context));
    return Semantics(
      container: true,
      label: 'Player',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: open,
        onVerticalDragEnd: (details) {
          if ((details.primaryVelocity ?? 0) < -200) open();
        },
        child: Container(
          margin: const EdgeInsets.fromLTRB(8, 4, 8, 4),
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: AppColors.raised,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 7, 4, 5),
                child: Row(
                  children: [
                    Cover(song.coverArt, size: 44, radius: 6),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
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
                    if (wide) ...[
                      LikeButton(song.id, liked: song.starred, size: 24),
                      IconButton(
                        tooltip: 'Previous',
                        onPressed: () => unawaited(player.previous()),
                        icon: const Icon(Icons.skip_previous_rounded),
                      ),
                    ],
                    IconButton(
                      tooltip: player.isPlaying ? 'Pause' : 'Play',
                      style: const ButtonStyle(
                        iconSize: WidgetStatePropertyAll(30),
                        foregroundColor: WidgetStatePropertyAll(AppColors.text),
                      ),
                      onPressed: () => unawaited(player.togglePlay()),
                      icon: Icon(
                        player.isPlaying
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Next',
                      onPressed: () => unawaited(player.next()),
                      icon: const Icon(Icons.skip_next_rounded),
                    ),
                    if (wide) ...[
                      IconButton(
                        tooltip: 'Lyrics',
                        isSelected: panel == SidePanel.lyrics,
                        onPressed: () => toggle(SidePanel.lyrics),
                        icon: const Icon(Icons.lyrics_outlined),
                      ),
                      IconButton(
                        tooltip: 'Queue',
                        isSelected: panel == SidePanel.queue,
                        onPressed: () => toggle(SidePanel.queue),
                        icon: const Icon(Icons.queue_music_rounded),
                      ),
                    ],
                  ],
                ),
              ),
              RepaintBoundary(
                child: ValueListenableBuilder(
                  valueListenable: player.position,
                  builder: (_, position, _) {
                    final length = song.duration.inMilliseconds;
                    return LinearProgressIndicator(
                      minHeight: 2,
                      value: player.isWaiting
                          ? null
                          : length == 0
                          ? 0
                          : (position.inMilliseconds / length).clamp(0, 1),
                      color: AppColors.text,
                      backgroundColor: const Color(0x33FFFFFF),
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
}
