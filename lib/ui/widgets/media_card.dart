import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../api/models.dart';
import '../../state/library.dart';
import '../../state/ui_state.dart';
import '../theme.dart';
import '../tv/remote.dart';
import 'common.dart';
import 'cover.dart';

/// A cover with a title, as on the home page.
class MediaCard extends StatefulWidget {
  const MediaCard({
    super.key,
    required this.title,
    required this.subtitle,
    required this.cover,
    required this.onOpen,
    this.onPlay,
    this.round = false,
    this.icon = Icons.album_rounded,
    this.art,
  });

  static double width(BuildContext context) => context.isTv
      ? 164
      : context.isCompact
      ? 152
      : 172;

  /// The rest is for the text under the cover.
  static double height(BuildContext context) => width(context) + 64;

  final String title;
  final String subtitle;
  final String? cover;
  final VoidCallback onOpen;
  final VoidCallback? onPlay;
  final bool round;
  final IconData icon;

  /// In place of [cover].
  final Widget? art;

  @override
  State<MediaCard> createState() => _MediaCardState();
}

class _MediaCardState extends State<MediaCard> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) => context.isTv
      ? Pressable(
          onPress: widget.onOpen,
          onHold: widget.onPlay,
          builder: (context, {required focused}) => AnimatedScale(
            scale: focused ? 1.05 : 1,
            duration: const Duration(milliseconds: 120),
            child: _card(context, focused: focused),
          ),
        )
      : _withMouse(context);

  Widget _withMouse(BuildContext context) => Semantics(
    button: true,
    child: FocusableActionDetector(
      mouseCursor: SystemMouseCursors.click,
      onShowHoverHighlight: (value) => setState(() => _hovered = value),
      onShowFocusHighlight: (value) => setState(() => _focused = value),
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) => widget.onOpen(),
        ),
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onOpen,
        child: _card(context, focused: _focused),
      ),
    ),
  );

  Widget _card(BuildContext context, {required bool focused}) => Container(
    padding: const EdgeInsets.all(10),
    decoration: BoxDecoration(
      color: _hovered || focused ? AppColors.hover : null,
      borderRadius: BorderRadius.circular(8),
      border: Border.all(
        color: !focused
            ? Colors.transparent
            : context.isTv
            ? AppColors.text
            : context.accent,
        width: context.isTv ? 2 : 1,
      ),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Stack(
          children: [
            widget.art ??
                Cover(
                  widget.cover,
                  radius: 6,
                  round: widget.round,
                  icon: widget.icon,
                ),
            if (widget.onPlay != null && _hovered && !context.isTouch)
              Positioned(
                right: 8,
                bottom: 8,
                child: PlayCircle(size: 42, onPressed: widget.onPlay),
              ),
          ],
        ),
        const SizedBox(height: 10),
        Text(
          widget.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.titleSmall,
        ),
        const SizedBox(height: 3),
        Text(
          widget.subtitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    ),
  );
}

Widget albumCard(WidgetRef ref, Album album, {bool showYear = false}) =>
    MediaCard(
      title: album.name,
      subtitle: showYear ? '${album.year ?? ''}' : album.artist,
      cover: album.coverArt,
      onOpen: () =>
          ref.read(historyProvider.notifier).open(AlbumPage(album.id)),
      onPlay: () => unawaited(playAlbum(ref, album.id)),
    );

Widget artistCard(WidgetRef ref, Artist artist) => MediaCard(
  title: artist.name,
  subtitle: 'Artist',
  cover: artist.coverArt,
  round: true,
  icon: Icons.person_rounded,
  onOpen: () => ref.read(historyProvider.notifier).open(ArtistPage(artist.id)),
);

Widget playlistCard(WidgetRef ref, Playlist playlist, String user) => MediaCard(
  title: playlist.name,
  subtitle: playlist.isSmartFor(user) ? 'Smart playlist' : 'Playlist',
  cover: playlist.coverArt,
  icon: Icons.queue_music_rounded,
  onOpen: () =>
      ref.read(historyProvider.notifier).open(PlaylistPage(playlist.id)),
  onPlay: () => unawaited(playPlaylist(ref, playlist.id)),
);

Future<void> playAlbum(WidgetRef ref, String id) => attempt(() async {
  final player = ref.read(playerProvider);
  final album = await ref.read(fetchProvider).album(id);
  await player.playSongs(album.songs, source: album.name);
});

Future<void> playPlaylist(WidgetRef ref, String id) => attempt(() async {
  final player = ref.read(playerProvider);
  final playlist = await ref.read(fetchProvider).playlist(id);
  await player.playSongs(playlist.songs, source: playlist.name);
});

/// A titled row of cards that scrolls sideways.
class CardRow extends StatefulWidget {
  const CardRow({super.key, required this.title, required this.cards});

  final String title;

  /// Null while they load.
  final List<Widget>? cards;

  @override
  State<CardRow> createState() => _CardRowState();
}

class _CardRowState extends State<CardRow> {
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _move(int direction) {
    final position = _scroll.position;
    unawaited(
      _scroll.animateTo(
        (position.pixels + direction * position.viewportDimension * 0.8).clamp(
          0,
          position.maxScrollExtent,
        ),
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cards = widget.cards;
    return Padding(
      padding: const EdgeInsets.only(top: 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.only(
              left: context.gutter,
              right: 16,
              // Cards grow on a TV.
              bottom: context.isTv ? 10 : 4,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    widget.title,
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                ),
                if (cards != null &&
                    cards.length > 3 &&
                    !context.isTouch &&
                    !context.isTv) ...[
                  IconButton(
                    tooltip: 'Scroll left',
                    onPressed: () => _move(-1),
                    icon: const Icon(Icons.chevron_left_rounded),
                  ),
                  IconButton(
                    tooltip: 'Scroll right',
                    onPressed: () => _move(1),
                    icon: const Icon(Icons.chevron_right_rounded),
                  ),
                ],
              ],
            ),
          ),
          SizedBox(
            height: MediaCard.height(context),
            child: ListView.builder(
              controller: _scroll,
              scrollDirection: Axis.horizontal,
              // The frame of the focused card on a TV reaches past the row.
              clipBehavior: context.isTv ? Clip.none : Clip.hardEdge,
              // The cards have a border of 10 themselves.
              padding: EdgeInsets.symmetric(horizontal: context.gutter - 10),
              itemExtent: MediaCard.width(context),
              itemCount: cards?.length ?? 6,
              itemBuilder: (context, index) =>
                  cards?[index] ??
                  const Padding(
                    padding: EdgeInsets.all(10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        AspectRatio(aspectRatio: 1, child: Skeleton(radius: 6)),
                        SizedBox(height: 12),
                        Skeleton(width: 110, height: 12),
                        SizedBox(height: 8),
                        Skeleton(width: 70, height: 10),
                      ],
                    ),
                  ),
            ),
          ),
        ],
      ),
    );
  }
}
