import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../api/models.dart';
import '../../state/library.dart';
import '../../state/session.dart';
import '../../state/ui_state.dart';
import '../format.dart';
import '../theme.dart';
import '../widgets/cover.dart';
import '../widgets/download_button.dart';
import 'remote.dart';

/// One song in a table or in the queue. It is a single stop for the remote
/// control: OK plays it, and holding OK opens its menu.
class TvSongRow extends ConsumerWidget {
  const TvSongRow({
    super.key,
    required this.song,
    required this.onPress,
    required this.onHold,
    this.number,
    this.showCover = true,
    this.showAlbum = false,
    this.focusNode,
  });

  static const height = 56.0;

  final Song song;
  final int? number;
  final bool showCover;
  final bool showAlbum;
  final VoidCallback onPress;
  final VoidCallback onHold;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (current, playing) = ref.watch(
      playerProvider.select((player) {
        final current = player.current?.id == song.id;
        return (current, current && player.isPlaying);
      }),
    );
    final liked =
        ref.watch(likesProvider.select((likes) => likes[song.id])) ??
        song.starred;
    final downloaded = ref.watch(
      downloadsProvider.select((downloads) => downloads.isReady(song.id)),
    );
    final playable =
        downloaded || !ref.watch(sessionProvider.select((s) => s.offline));
    final small = Theme.of(context).textTheme.bodySmall!;
    final numbers = small.copyWith(
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Pressable(
      focusNode: focusNode,
      onPress: onPress,
      onHold: onHold,
      builder: (context, {required focused}) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: focused ? AppColors.selected : null,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: focused ? AppColors.text : Colors.transparent,
            width: 2,
          ),
        ),
        child: Row(
          children: [
            if (number != null)
              SizedBox(
                width: 40,
                child: playing
                    ? Align(
                        alignment: Alignment.centerLeft,
                        child: Icon(
                          Icons.graphic_eq_rounded,
                          size: 18,
                          color: context.accent,
                          semanticLabel: 'Playing',
                        ),
                      )
                    : Text(
                        '$number',
                        style: numbers.copyWith(
                          color: current ? context.accent : null,
                        ),
                      ),
              ),
            if (showCover) ...[
              Cover(song.coverArt, size: 40),
              const SizedBox(width: 14),
            ],
            Expanded(
              flex: 5,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    song.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14.5,
                      letterSpacing: 0,
                      fontWeight: FontWeight.w500,
                      color: current
                          ? context.accent
                          : playable
                          ? AppColors.text
                          : AppColors.textMuted,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      if (downloaded) const DownloadedMark(),
                      Flexible(
                        child: Text(
                          song.artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: small,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            if (showAlbum) ...[
              const SizedBox(width: 16),
              Expanded(
                flex: 4,
                child: Text(
                  song.album,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: small,
                ),
              ),
            ],
            const SizedBox(width: 12),
            if (liked)
              Icon(
                Icons.favorite_rounded,
                size: 16,
                color: context.accent,
                semanticLabel: 'Liked',
              ),
            SizedBox(
              width: 56,
              child: Text(
                formatTime(song.duration),
                textAlign: TextAlign.right,
                style: numbers,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
