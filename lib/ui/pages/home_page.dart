import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../state/library.dart';
import '../../state/session.dart';
import '../format.dart';
import '../theme.dart';
import '../top_bar.dart';
import '../widgets/common.dart';
import '../widgets/media_card.dart';

class HomeView extends ConsumerStatefulWidget {
  const HomeView({super.key, required this.storageKey});

  final int storageKey;

  @override
  ConsumerState<HomeView> createState() => _HomeViewState();
}

class _HomeViewState extends ConsumerState<HomeView> {
  static const _rows = {
    'recent': 'Recently played',
    'newest': 'Recently added',
    'frequent': 'Most played',
    'random': 'Random albums',
  };

  @override
  void initState() {
    super.initState();
    // These two change as the user listens.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      for (final type in ['recent', 'frequent']) {
        final provider = homeAlbumsProvider(type);
        if (!ref.read(provider).isLoading) ref.invalidate(provider);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final rows = {
      for (final type in _rows.keys) type: ref.watch(homeAlbumsProvider(type)),
    };
    final playlists = ref.watch(playlistsProvider);
    final user = ref.watch(sessionProvider.select((s) => s.username));
    final offline = ref.watch(sessionProvider.select((s) => s.offline));
    final all = [...rows.values, playlists];

    final failed = all.where((value) => value.hasError && !value.hasValue);
    if (failed.length == all.length) {
      return ErrorNotice(
        failed.first.error!,
        onRetry: ref.read(sessionProvider.notifier).refresh,
      );
    }
    if (all.every((value) => value.value?.isEmpty ?? false)) {
      return const Notice(
        icon: Icons.library_music_outlined,
        text: 'There is no music on the server yet',
        detail: 'Add some to the music folder of Navidrome and scan it.',
      );
    }
    return SingleChildScrollView(
      key: PageStorageKey(widget.storageKey),
      padding: EdgeInsets.only(top: context.isCompact ? 12 : 28, bottom: 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.only(
              left: context.gutter,
              right: context.isCompact ? 8 : context.gutter,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    greeting(DateTime.now()),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.displaySmall!
                        .copyWith(fontSize: context.isCompact ? 26 : 32),
                  ),
                ),
                // There is no top bar for it.
                if (context.isCompact) const UserButton(),
              ],
            ),
          ),
          for (final MapEntry(key: type, :value) in rows.entries)
            if (value.isLoading || (value.value?.isNotEmpty ?? false))
              CardRow(
                key: PageStorageKey(type),
                title:
                    offline &&
                        type == 'newest' &&
                        rows['recent']!.value?.isEmpty == true
                    ? 'Downloaded albums'
                    : _rows[type]!,
                cards: [
                  for (final album in value.value ?? const [])
                    albumCard(ref, album),
                ].orLoading(value),
              ),
          if (playlists.value?.isNotEmpty ?? false)
            CardRow(
              key: const PageStorageKey('playlists'),
              title: 'Your playlists',
              cards: [
                for (final playlist in playlists.requireValue)
                  playlistCard(ref, playlist, user),
              ],
            ),
        ],
      ),
    );
  }
}

extension on List<Widget> {
  /// Null, which shows grey blocks, until there is something to show.
  List<Widget>? orLoading(AsyncValue<Object?> value) =>
      value.hasValue ? this : null;
}
