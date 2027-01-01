import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../api/models.dart';
import '../../state/ui_state.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/cover.dart';

/// A scrolling page whose top is tinted with the color of its cover.
class TintedPage extends ConsumerWidget {
  const TintedPage({
    super.key,
    required this.storageKey,
    required this.slivers,
    this.cover,
    this.color,
  });

  /// Tells apart pages in the history, each with its own scroll position.
  final int storageKey;
  final String? cover;

  /// Used when there is no cover.
  final Color? color;

  /// The first one is the header.
  final List<Widget> slivers;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cover = this.cover;
    final tint =
        (cover == null ? null : ref.watch(coverColorProvider(cover)).value) ??
        color ??
        AppColors.raised;
    return CustomScrollView(
      key: PageStorageKey(storageKey),
      slivers: [
        SliverToBoxAdapter(
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 250),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [tint, AppColors.surface],
              ),
            ),
            child: (slivers.first as SliverToBoxAdapter).child,
          ),
        ),
        ...slivers.skip(1),
        const SliverPadding(padding: EdgeInsets.only(bottom: 32)),
      ],
    );
  }
}

/// The cover, name and facts at the top of an album, playlist or artist.
class PageHeader extends StatelessWidget {
  const PageHeader({
    super.key,
    required this.kind,
    required this.title,
    required this.art,
    this.facts = const [],
    this.note = '',
    this.actions = const [],
  });

  /// "Album", "Playlist" and so on.
  final String kind;
  final String title;
  final Widget art;
  final List<Widget> facts;
  final String note;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final theme = Theme.of(context).textTheme;
      final wide = constraints.maxWidth > 700;
      final narrow = constraints.maxWidth < 440;
      final cover = DecoratedBox(
        decoration: const BoxDecoration(
          boxShadow: [BoxShadow(blurRadius: 30, color: Color(0x66000000))],
        ),
        child: SizedBox.square(
          dimension: wide
              ? 208
              : narrow
              ? constraints.maxWidth * 0.42
              : 140,
          child: art,
        ),
      );
      final text = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            kind,
            style: theme.bodyMedium!.copyWith(fontWeight: FontWeight.w600),
          ),
          SizedBox(height: narrow ? 4 : 8),
          Semantics(
            header: true,
            child: Text(
              title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.displaySmall!.copyWith(
                fontSize: wide && title.length < 28
                    ? 48
                    : narrow
                    ? 26
                    : 30,
              ),
            ),
          ),
          if (note.isNotEmpty) ...[
            SizedBox(height: narrow ? 6 : 10),
            Text(
              note,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.bodyMedium,
            ),
          ],
          SizedBox(height: narrow ? 8 : 12),
          DefaultTextStyle(
            style: theme.bodyMedium!,
            child: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                for (final (i, fact) in facts.indexed) ...[
                  if (i > 0) const Text('  ·  '),
                  fact,
                ],
              ],
            ),
          ),
        ],
      );
      return Padding(
        padding: narrow
            ? const EdgeInsets.fromLTRB(16, 16, 16, 8)
            : EdgeInsets.fromLTRB(context.gutter, 32, context.gutter, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (narrow) ...[
              Center(child: cover),
              const SizedBox(height: 16),
              text,
            ] else
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  cover,
                  const SizedBox(width: 24),
                  Expanded(child: text),
                ],
              ),
            if (actions.isNotEmpty) ...[
              SizedBox(height: narrow ? 10 : 22),
              Row(spacing: narrow ? 4 : 10, children: actions),
            ],
          ],
        ),
      );
    },
  );
}

/// Play and shuffle for a list of songs.
List<Widget> playActions(WidgetRef ref, List<Song> songs, String source) => [
  PlayCircle(
    size: 52,
    autofocus: ref.context.isTv,
    onPressed: songs.isEmpty
        ? null
        : () => unawaited(
            ref.read(playerProvider).playSongs(songs, source: source),
          ),
  ),
  IconButton(
    tooltip: 'Shuffle',
    style: const ButtonStyle(
      iconSize: WidgetStatePropertyAll(26),
      foregroundColor: WidgetStatePropertyAll(AppColors.text),
    ),
    onPressed: songs.isEmpty
        ? null
        : () => unawaited(
            ref.read(playerProvider).playShuffled(songs, source: source),
          ),
    icon: const Icon(Icons.shuffle_rounded),
  ),
];

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(context.gutter, 24, context.gutter, 10),
    child: Semantics(
      header: true,
      child: Text(text, style: Theme.of(context).textTheme.headlineSmall),
    ),
  );
}

/// The space around tables of songs.
EdgeInsets tablePadding(BuildContext context) =>
    EdgeInsets.symmetric(horizontal: context.isTv ? context.gutter - 12 : 12);

/// A page that is still loading.
class PageSkeleton extends StatelessWidget {
  const PageSkeleton({super.key});

  @override
  Widget build(BuildContext context) => const SingleChildScrollView(
    physics: NeverScrollableScrollPhysics(),
    child: Column(
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(24, 32, 24, 24),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Skeleton(width: 140, height: 140, radius: 6),
              SizedBox(width: 24),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Skeleton(width: 70, height: 12),
                    SizedBox(height: 14),
                    Skeleton(height: 36),
                    SizedBox(height: 16),
                    Skeleton(width: 100, height: 12),
                  ],
                ),
              ),
            ],
          ),
        ),
        SkeletonRows(),
      ],
    ),
  );
}
