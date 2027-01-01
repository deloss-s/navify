import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../api/api_error.dart';
import '../../state/library.dart';
import '../../state/session.dart';
import '../theme.dart';

final messengerKey = GlobalKey<ScaffoldMessengerState>();

void showMessage(String text) {
  messengerKey.currentState
    ?..clearSnackBars()
    ..showSnackBar(
      SnackBar(content: Text(text), duration: const Duration(seconds: 4)),
    );
}

/// Runs [action] and tells the user when it fails.
Future<bool> attempt(Future<void> Function() action, [String? success]) async {
  try {
    await action();
    if (success != null) showMessage(success);
    return true;
  } on ApiError catch (error) {
    if (error.kind != ApiErrorKind.cancelled) showMessage(error.message);
  } on PlaylistChangedException {
    showMessage(
      'This playlist was changed on another device. It has been reloaded, '
      'please try again.',
    );
  }
  return false;
}

/// A grey block where something is about to appear.
class Skeleton extends StatelessWidget {
  const Skeleton({super.key, this.width, this.height, this.radius = 4});

  final double? width;
  final double? height;
  final double radius;

  @override
  Widget build(BuildContext context) => Container(
    width: width,
    height: height,
    decoration: BoxDecoration(
      color: AppColors.raised.withValues(alpha: 0.6),
      borderRadius: BorderRadius.circular(radius),
    ),
  );
}

/// Rows of grey blocks in place of a list.
class SkeletonRows extends StatelessWidget {
  const SkeletonRows({super.key, this.count = 8});

  final int count;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Loading',
    child: SingleChildScrollView(
      physics: const NeverScrollableScrollPhysics(),
      child: Column(
        children: [
          for (var i = 0; i < count; i++)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Row(
                children: [
                  const Skeleton(width: 44, height: 44),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        FractionallySizedBox(
                          widthFactor: 0.75 - (i % 3) * 0.12,
                          child: const Skeleton(height: 12),
                        ),
                        const SizedBox(height: 8),
                        const FractionallySizedBox(
                          widthFactor: 0.4,
                          child: Skeleton(height: 10),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    ),
  );
}

/// An icon, a sentence and maybe a button.
class Notice extends StatelessWidget {
  const Notice({
    super.key,
    required this.icon,
    required this.text,
    this.detail,
    this.action,
  });

  final IconData icon;
  final String text;
  final String? detail;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 40),
          const SizedBox(height: 12),
          Text(
            text,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleSmall,
          ),
          if (detail != null) ...[
            const SizedBox(height: 6),
            Text(
              detail!,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
          if (action != null) ...[const SizedBox(height: 16), action!],
        ],
      ),
    ),
  );
}

class ErrorNotice extends ConsumerWidget {
  const ErrorNotice(this.error, {super.key, required this.onRetry});

  final Object error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final error = this.error;
    final network = error is ApiError && error.isNetwork;
    return Notice(
      icon: network ? Icons.cloud_off_rounded : Icons.error_outline_rounded,
      text: error is ApiError ? error.message : 'Something went wrong.',
      action: FilledButton(
        onPressed: () {
          if (ref.read(sessionProvider).offline) {
            ref.read(sessionProvider.notifier).refresh();
          } else {
            onRetry();
          }
        },
        child: const Text('Retry'),
      ),
    );
  }
}

/// Shows a skeleton, an error or the data. Keeps old data while it reloads.
class AsyncView<T> extends StatelessWidget {
  const AsyncView(
    this.value, {
    super.key,
    required this.builder,
    required this.onRetry,
    this.loading = const SkeletonRows(),
  });

  final AsyncValue<T> value;
  final Widget Function(T data) builder;
  final VoidCallback onRetry;
  final Widget loading;

  @override
  Widget build(BuildContext context) {
    if (value.hasValue) return builder(value.requireValue);
    if (value.hasError) return ErrorNotice(value.error!, onRetry: onRetry);
    return loading;
  }
}

/// Text that is a link when [onTap] is given.
class LinkText extends StatefulWidget {
  const LinkText(this.text, {super.key, this.onTap, this.style});

  final String text;
  final VoidCallback? onTap;
  final TextStyle? style;

  @override
  State<LinkText> createState() => _LinkTextState();
}

class _LinkTextState extends State<LinkText> {
  bool _active = false;

  @override
  Widget build(BuildContext context) {
    final style = widget.style ?? DefaultTextStyle.of(context).style;
    final text = Text(
      widget.text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: _active
          ? style.copyWith(
              color: AppColors.text,
              decoration: TextDecoration.underline,
              decorationColor: AppColors.text,
            )
          : style,
    );
    if (widget.onTap == null) return text;
    return Semantics(
      link: true,
      child: FocusableActionDetector(
        mouseCursor: SystemMouseCursors.click,
        onShowHoverHighlight: (value) => setState(() => _active = value),
        onShowFocusHighlight: (value) => setState(() => _active = value),
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) => widget.onTap!(),
          ),
        },
        child: GestureDetector(onTap: widget.onTap, child: text),
      ),
    );
  }
}

/// The round accent button that starts music.
class PlayCircle extends StatelessWidget {
  const PlayCircle({
    super.key,
    required this.onPressed,
    this.size = 48,
    this.playing = false,
    this.color,
    this.label = 'Play',
    this.autofocus = false,
  });

  final VoidCallback? onPressed;
  final double size;
  final bool playing;

  /// The accent when null.
  final Color? color;
  final String label;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final color = this.color ?? context.accent;
    return _button(
      color,
      context.isTv
          // With a gap, to be seen around a button of any color.
          ? const BorderSide(color: AppColors.text, width: 3, strokeAlign: 3)
          : BorderSide(
              color: color == AppColors.text ? context.accent : AppColors.text,
              width: 2,
            ),
    );
  }

  Widget _button(Color color, BorderSide ring) => IconButton(
    tooltip: playing ? 'Pause' : label,
    autofocus: autofocus,
    onPressed: onPressed,
    style: ButtonStyle(
      fixedSize: WidgetStatePropertyAll(Size.square(size)),
      minimumSize: WidgetStatePropertyAll(Size.square(size)),
      padding: const WidgetStatePropertyAll(EdgeInsets.zero),
      iconSize: WidgetStatePropertyAll(size * 0.6),
      backgroundColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.disabled)
            ? color.withValues(alpha: 0.35)
            : states.contains(WidgetState.hovered)
            ? Color.lerp(color, Colors.white, 0.18)
            : color,
      ),
      foregroundColor: WidgetStatePropertyAll(onColor(color)),
      side: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.focused) ? ring : null,
      ),
    ),
    icon: Icon(playing ? Icons.pause_rounded : Icons.play_arrow_rounded),
  );
}

/// The heart. [liked] is what the list said when it was loaded.
class LikeButton extends ConsumerWidget {
  const LikeButton(
    this.id, {
    super.key,
    required this.liked,
    this.kind = Likeable.song,
    this.size = 18,
    this.quiet = false,
  });

  final String id;
  final bool liked;
  final Likeable kind;
  final double size;

  /// Shows nothing until it is liked, focused or hovered around.
  final bool quiet;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(likesProvider.select((likes) => likes[id])) ?? liked;
    return Opacity(
      opacity: quiet && !now ? 0 : 1,
      child: IconButton(
        tooltip: now ? 'Unlike' : 'Like',
        isSelected: now,
        iconSize: size,
        style: ButtonStyle(iconSize: WidgetStatePropertyAll(size)),
        onPressed: () => unawaited(
          attempt(
            () => ref
                .read(likesProvider.notifier)
                .set(id, liked: !now, kind: kind),
          ),
        ),
        icon: Icon(
          now ? Icons.favorite_rounded : Icons.favorite_border_rounded,
        ),
      ),
    );
  }
}

/// Asks for a name. Returns null when cancelled.
Future<String?> askName(
  BuildContext context, {
  required String title,
  required String action,
  String initial = '',
}) => showDialog<String>(
  context: context,
  builder: (context) =>
      _NameDialog(title: title, action: action, initial: initial),
);

class _NameDialog extends StatefulWidget {
  const _NameDialog({
    required this.title,
    required this.action,
    required this.initial,
  });

  final String title;
  final String action;
  final String initial;

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final _name = TextEditingController(text: widget.initial)
    ..selection = TextSelection(
      baseOffset: 0,
      extentOffset: widget.initial.length,
    );

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _name.text.trim();
    if (name.isNotEmpty) Navigator.pop(context, name);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title, style: Theme.of(context).textTheme.headlineSmall),
    content: SizedBox(
      width: 340,
      child: TextField(
        controller: _name,
        autofocus: true,
        decoration: const InputDecoration(hintText: 'Name'),
        onSubmitted: (_) => _submit(),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      ValueListenableBuilder(
        valueListenable: _name,
        builder: (context, value, _) => FilledButton(
          onPressed: value.text.trim().isEmpty ? null : _submit,
          child: Text(widget.action),
        ),
      ),
    ],
  );
}

Future<bool> confirm(
  BuildContext context, {
  required String title,
  required String text,
  required String action,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title, style: Theme.of(context).textTheme.headlineSmall),
        content: SizedBox(width: 340, child: Text(text)),
        actions: [
          TextButton(
            autofocus: true,
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(action),
          ),
        ],
      ),
    ) ??
    false;

/// Starts dragging a row of a reorderable list at once. The rest of the row
/// scrolls.
class DragHandle extends StatelessWidget {
  const DragHandle(this.index, {super.key});

  final int index;

  @override
  Widget build(BuildContext context) => ReorderableDragStartListener(
    index: index,
    child: const SizedBox(
      width: 48,
      height: 48,
      child: Icon(Icons.drag_handle_rounded, semanticLabel: 'Drag to move'),
    ),
  );
}
