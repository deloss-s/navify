import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../api/models.dart';
import '../../data/downloads.dart';
import '../../state/ui_state.dart';
import '../theme.dart';
import 'common.dart';

/// Keeps an album or a playlist on this device, shows how far that is, and
/// removes it again.
class DownloadButton extends ConsumerWidget {
  const DownloadButton({
    super.key,
    required this.songs,
    required this.isKept,
    required this.onKeep,
    required this.onRemove,
  });

  final List<Song> songs;
  final bool Function(Downloads downloads) isKept;
  final void Function(Downloads downloads) onKeep;
  final void Function(Downloads downloads) onRemove;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (kept, ready, failed, _) = ref.watch(
      downloadsProvider.select((downloads) {
        if (!isKept(downloads)) return (false, 0, 0, false);
        return (
          true,
          songs.where((song) => downloads.isReady(song.id)).length,
          songs.where((song) => downloads.isFailed(song.id)).length,
          downloads.paused,
        );
      }),
    );
    final downloads = ref.read(downloadsProvider);
    final total = songs.length;
    if (!kept) {
      return _button(
        tooltip: 'Download',
        icon: const Icon(Icons.download_for_offline_outlined),
        onPressed: songs.isEmpty
            ? null
            : () {
                onKeep(downloads);
                if (downloads.paused) showMessage(downloadMessage(downloads));
              },
      );
    }
    if (ready + failed < total) {
      return _button(
        tooltip: downloads.paused
            ? 'Waiting for Wi-Fi, $ready of $total. Press to stop'
            : 'Downloading $ready of $total. Press to stop',
        icon: SizedBox.square(
          dimension: 22,
          child: CircularProgressIndicator(
            value: ready / total,
            strokeWidth: 3,
            color: context.accent,
            backgroundColor: AppColors.selected,
          ),
        ),
        onPressed: () => unawaited(_remove(context, downloads)),
      );
    }
    if (failed > 0) {
      return _button(
        tooltip: '$failed of $total could not be downloaded. Try again',
        icon: const Icon(Icons.error_outline_rounded, color: AppColors.error),
        onPressed: downloads.resume,
      );
    }
    return _button(
      tooltip: 'Downloaded. Press to remove',
      icon: Icon(Icons.download_for_offline_rounded, color: context.accent),
      onPressed: () => unawaited(_remove(context, downloads)),
    );
  }

  Widget _button({
    required String tooltip,
    required Widget icon,
    required VoidCallback? onPressed,
  }) => IconButton(
    tooltip: tooltip,
    style: const ButtonStyle(
      iconSize: WidgetStatePropertyAll(26),
      foregroundColor: WidgetStatePropertyAll(AppColors.text),
    ),
    onPressed: onPressed,
    icon: icon,
  );

  Future<void> _remove(BuildContext context, Downloads downloads) async {
    if (await confirmRemoval(context)) onRemove(downloads);
  }
}

/// What happens after songs were chosen for download.
String downloadMessage(Downloads downloads) =>
    downloads.paused ? 'The download will start on Wi-Fi' : 'Downloading';

Future<bool> confirmRemoval(BuildContext context) => confirm(
  context,
  title: 'Remove download?',
  text:
      'The songs will be deleted from this ${context.device}, except those that other '
      'downloads need. Nothing changes on the server.',
  action: 'Remove',
);

/// A small arrow next to what can be played without the server.
class DownloadedMark extends StatelessWidget {
  const DownloadedMark({super.key});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(right: 5),
    child: Icon(
      Icons.download_for_offline_rounded,
      size: 14,
      color: context.accent,
      semanticLabel: 'Downloaded',
    ),
  );
}
