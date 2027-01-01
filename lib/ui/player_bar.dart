import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' hide RepeatMode;

import '../player/play_queue.dart';
import '../state/ui_state.dart';
import 'format.dart';
import 'theme.dart';
import 'widgets/common.dart';
import 'widgets/cover.dart';

/// The strip at the bottom: what plays, the controls and the volume.
class PlayerBar extends StatelessWidget {
  const PlayerBar({super.key});

  static const height = 88.0;

  @override
  Widget build(BuildContext context) => const SizedBox(
    height: height,
    child: Padding(
      padding: EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          Expanded(flex: 3, child: _NowPlaying()),
          Expanded(flex: 4, child: _Controls()),
          Expanded(flex: 3, child: _Extras()),
        ],
      ),
    ),
  );
}

class _NowPlaying extends ConsumerWidget {
  const _NowPlaying();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final song = ref.watch(playerProvider.select((player) => player.current));
    if (song == null) return const SizedBox();
    final history = ref.read(historyProvider.notifier);
    return Row(
      children: [
        Cover(song.coverArt, size: 56, radius: 6),
        const SizedBox(width: 14),
        Flexible(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              LinkText(
                song.title,
                style: Theme.of(context).textTheme.titleSmall,
                onTap: song.albumId == null
                    ? null
                    : () => history.open(AlbumPage(song.albumId!)),
              ),
              const SizedBox(height: 4),
              LinkText(
                song.artist,
                style: Theme.of(context).textTheme.bodySmall,
                onTap: song.artistId == null
                    ? null
                    : () => history.open(ArtistPage(song.artistId!)),
              ),
            ],
          ),
        ),
        const SizedBox(width: 6),
        LikeButton(song.id, liked: song.starred, size: 20),
      ],
    );
  }
}

class _Controls extends StatelessWidget {
  const _Controls();

  @override
  Widget build(BuildContext context) => const Column(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [PlayerControls(), SizedBox(height: 2), SeekBar()],
  );
}

/// Shuffle, previous, play, next and repeat.
class PlayerControls extends ConsumerWidget {
  const PlayerControls({super.key, this.large = false});

  final bool large;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final player = ref.watch(playerProvider);
    final enabled = player.current != null;
    final skip = ButtonStyle(
      iconSize: WidgetStatePropertyAll(large ? 38 : 28),
      foregroundColor: large
          ? const WidgetStatePropertyAll(AppColors.text)
          : null,
    );
    return Row(
      mainAxisAlignment: large
          ? MainAxisAlignment.spaceBetween
          : MainAxisAlignment.center,
      spacing: large ? 0 : 6,
      children: [
        IconButton(
          tooltip: player.shuffle ? 'Turn shuffle off' : 'Shuffle',
          isSelected: player.shuffle,
          onPressed: player.toggleShuffle,
          icon: const Icon(Icons.shuffle_rounded),
        ),
        IconButton(
          tooltip: 'Previous',
          style: skip,
          onPressed: enabled ? () => unawaited(player.previous()) : null,
          icon: const Icon(Icons.skip_previous_rounded),
        ),
        PlayCircle(
          size: large ? 64 : 38,
          color: AppColors.text,
          playing: player.isPlaying,
          autofocus: large && context.isTv,
          onPressed: enabled ? () => unawaited(player.togglePlay()) : null,
        ),
        IconButton(
          tooltip: 'Next',
          style: skip,
          onPressed: enabled ? () => unawaited(player.next()) : null,
          icon: const Icon(Icons.skip_next_rounded),
        ),
        IconButton(
          tooltip: switch (player.repeat) {
            RepeatMode.off => 'Repeat all',
            RepeatMode.all => 'Repeat one',
            RepeatMode.one => 'Turn repeat off',
          },
          isSelected: player.repeat != RepeatMode.off,
          onPressed: player.cycleRepeat,
          icon: Icon(
            player.repeat == RepeatMode.one
                ? Icons.repeat_one_rounded
                : Icons.repeat_rounded,
          ),
        ),
      ],
    );
  }
}

/// How far the song is. Dragging the thumb goes elsewhere in it.
class SeekBar extends ConsumerStatefulWidget {
  const SeekBar({super.key});

  @override
  ConsumerState<SeekBar> createState() => _SeekBarState();
}

class _SeekBarState extends ConsumerState<SeekBar> {
  /// Where the thumb is while the user drags it, in seconds.
  double? _dragged;

  @override
  Widget build(BuildContext context) {
    ref.listen(playerProvider.select((player) => player.current?.id), (_, _) {
      _dragged = null;
    });
    final player = ref.read(playerProvider);
    final (song, waiting) = ref.watch(
      playerProvider.select((player) => (player.current, player.isWaiting)),
    );
    final length = song?.duration ?? Duration.zero;
    final max = length.inMilliseconds / 1000;
    final style = Theme.of(context).textTheme.bodySmall!.copyWith(
      fontSize: 11.5,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return RepaintBoundary(
      child: ValueListenableBuilder(
        valueListenable: player.position,
        builder: (context, position, _) {
          final seconds = (_dragged ?? position.inMilliseconds / 1000).clamp(
            0.0,
            max,
          );
          return Row(
            children: [
              SizedBox(
                width: 46,
                child: Text(
                  song == null
                      ? ''
                      : formatTime(Duration(seconds: seconds.floor())),
                  textAlign: TextAlign.right,
                  style: style,
                ),
              ),
              Expanded(
                child: waiting
                    ? const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 12),
                        child: LinearProgressIndicator(
                          minHeight: 4,
                          backgroundColor: Color(0x33FFFFFF),
                          semanticsLabel: 'Waiting for the network',
                        ),
                      )
                    : SizedBox(
                        height: context.isTouch ? 40 : 24,
                        child: Slider(
                          value: seconds,
                          max: max > 0 ? max : 1,
                          semanticFormatterCallback: (value) =>
                              formatTime(Duration(seconds: value.round())),
                          onChanged: max <= 0
                              ? null
                              : (value) => setState(() => _dragged = value),
                          onChangeEnd: (value) async {
                            await player.seek(
                              Duration(milliseconds: (value * 1000).round()),
                            );
                            if (mounted) setState(() => _dragged = null);
                          },
                        ),
                      ),
              ),
              SizedBox(
                width: 46,
                child: Text(
                  song == null ? '' : formatTime(length),
                  style: style,
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _Extras extends ConsumerWidget {
  const _Extras();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final player = ref.watch(playerProvider);
    final panel = ref.watch(settingsProvider.select((s) => s.panelOpen))
        ? ref.watch(sidePanelProvider)
        : null;
    final toggle = ref.read(sidePanelProvider.notifier).toggle;
    final silent = player.isMuted || player.volume == 0;
    void setVolume(double volume) {
      if (player.isMuted) unawaited(player.toggleMute());
      ref
          .read(settingsProvider.notifier)
          .change((settings) => settings.copyWith(volume: volume));
    }

    return Row(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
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
        IconButton(
          tooltip: silent ? 'Unmute' : 'Mute',
          onPressed: () => unawaited(player.toggleMute()),
          icon: Icon(
            silent
                ? Icons.volume_off_rounded
                : player.volume < 0.5
                ? Icons.volume_down_rounded
                : Icons.volume_up_rounded,
          ),
        ),
        Flexible(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 120),
            child: Listener(
              onPointerSignal: (event) {
                if (event is PointerScrollEvent) {
                  setVolume(
                    (player.volume - event.scrollDelta.dy / 500).clamp(0, 1),
                  );
                }
              },
              child: Slider(
                value: player.isMuted ? 0 : player.volume,
                semanticFormatterCallback: (value) =>
                    'Volume ${(value * 100).round()}%',
                onChanged: setVolume,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
