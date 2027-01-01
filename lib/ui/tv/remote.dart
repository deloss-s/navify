import 'dart:async';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Whether [key] is the OK button of a remote control, or its like.
bool isOk(LogicalKeyboardKey key) =>
    key == LogicalKeyboardKey.select ||
    key == LogicalKeyboardKey.enter ||
    key == LogicalKeyboardKey.numpadEnter ||
    key == LogicalKeyboardKey.gameButtonA;

/// Something to press with OK. Holding OK, or the menu button, does [onHold].
class Pressable extends StatefulWidget {
  const Pressable({
    super.key,
    required this.onPress,
    required this.builder,
    this.onHold,
    this.autofocus = false,
    this.focusNode,
  });

  final VoidCallback onPress;
  final VoidCallback? onHold;
  final bool autofocus;
  final FocusNode? focusNode;
  final Widget Function(BuildContext context, {required bool focused}) builder;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _focused = false;

  /// Whether OK went down here. It may have gone down on a page that is gone.
  bool _down = false;

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event.logicalKey == LogicalKeyboardKey.contextMenu &&
        widget.onHold != null) {
      if (event is KeyDownEvent) widget.onHold!();
      return KeyEventResult.handled;
    }
    if (!isOk(event.logicalKey)) return KeyEventResult.ignored;
    switch (event) {
      case KeyDownEvent():
        _down = true;
      case KeyRepeatEvent():
        if (_down && widget.onHold != null) {
          _down = false;
          widget.onHold!();
        }
      case KeyUpEvent():
        if (_down) {
          _down = false;
          widget.onPress();
        }
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    child: Focus(
      focusNode: widget.focusNode,
      autofocus: widget.autofocus,
      onKeyEvent: _onKey,
      onFocusChange: (focused) => setState(() {
        _focused = focused;
        _down = false;
      }),
      // Some remotes move a pointer.
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onPress,
        onLongPress: widget.onHold,
        child: widget.builder(context, focused: _focused),
      ),
    ),
  );
}

/// Makes everything below work with the arrows of a remote control.
class RemoteControl extends StatelessWidget {
  const RemoteControl({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => MediaQuery(
    data: MediaQuery.of(context).copyWith(
      // Keeps disabled buttons in reach, and lets sliders go up and down.
      navigationMode: NavigationMode.directional,
    ),
    child: FocusTraversalGroup(
      policy: ReadingOrderTraversalPolicy(requestFocusCallback: _focus),
      child: RemoteEdges(onEdge: (_) => false, child: child),
    ),
  );

  /// What an arrow brought into focus last.
  static FocusNode? _reached;

  /// Keeps what is in focus in the middle, so that the next thing is seen.
  static void _focus(
    FocusNode node, {
    ScrollPositionAlignmentPolicy? alignmentPolicy,
    double? alignment,
    Duration? duration,
    Curve? curve,
  }) {
    _reached = node;
    node.requestFocus();
    final typing =
        node.context!.findAncestorStateOfType<EditableTextState>() != null;
    unawaited(
      Scrollable.ensureVisible(
        node.context!,
        // The keyboard covers the lower half.
        alignment: typing ? 0.25 : 0.5,
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOut,
      ),
    );
  }
}

/// Says what an arrow does when there is nothing more in its direction.
class RemoteEdges extends StatelessWidget {
  const RemoteEdges({super.key, required this.onEdge, required this.child});

  /// Returns whether it did something. Otherwise the page scrolls.
  final bool Function(TraversalDirection direction) onEdge;
  final Widget child;

  @override
  Widget build(BuildContext context) => Actions(
    actions: {
      DirectionalFocusIntent: CallbackAction<DirectionalFocusIntent>(
        onInvoke: (intent) {
          _move(intent.direction);
          return null;
        },
      ),
    },
    child: child,
  );

  void _move(TraversalDirection direction) {
    final node = FocusManager.instance.primaryFocus;
    final context = node?.context;
    if (node == null || context == null) return;
    // Flutter goes back the way the arrows came. When the focus got here in
    // another way, that would lead nowhere.
    if (node != RemoteControl._reached) {
      if (node.nearestScope case final scope?) {
        FocusTraversalGroup.maybeOf(context)?.invalidateScopeData(scope);
      }
    }
    // To the sides Flutter also takes what is above or below, which is a
    // surprise when the menu was meant.
    final beside = switch (direction) {
      TraversalDirection.left => _beside(node, -1),
      TraversalDirection.right => _beside(node, 1),
      _ => null,
    };
    if (beside != null) return RemoteControl._focus(beside);
    final sideways =
        direction == TraversalDirection.left ||
        direction == TraversalDirection.right;
    if (sideways && onEdge(direction)) return;
    if (node.focusInDirection(direction)) return;
    if (!sideways && onEdge(direction)) return;
    // Text has nothing to focus on, but can be read.
    final step = switch (direction) {
      TraversalDirection.up => -120.0,
      TraversalDirection.down => 120.0,
      _ => 0.0,
    };
    final position =
        Scrollable.maybeOf(context, axis: Axis.vertical)?.position ??
        switch (PrimaryScrollController.maybeOf(context)) {
          final controller? when controller.hasClients => controller.position,
          _ => null,
        };
    if (step == 0 || position == null || !position.hasContentDimensions) return;
    unawaited(
      position.animateTo(
        (position.pixels + step).clamp(
          position.minScrollExtent,
          position.maxScrollExtent,
        ),
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOut,
      ),
    );
  }
}

/// The nearest thing in the same line, to the left (-1) or to the right (1).
FocusNode? _beside(FocusNode from, int side) {
  final rect = from.rect;
  double distance(FocusNode node) =>
      (node.rect.center.dx - rect.center.dx) * side;
  FocusNode? best;
  for (final node in from.nearestScope!.traversalDescendants) {
    final other = node.rect;
    final shared = min(rect.bottom, other.bottom) - max(rect.top, other.top);
    if (node == from ||
        distance(node) <= 0 ||
        shared < min(rect.height, other.height) * 0.3) {
      continue;
    }
    if (best == null || distance(node) < distance(best)) best = node;
  }
  return best;
}

/// Lets a text field go. Its own shortcuts would keep the arrows for the
/// cursor, and nothing would open the keyboard again after the back button has
/// closed it. While the keyboard is open, it gets the keys first.
KeyEventResult onKeyInTextField(KeyEvent event) {
  final context = FocusManager.instance.primaryFocus?.context;
  if (context == null || event is KeyUpEvent) return KeyEventResult.ignored;
  final direction = switch (event.logicalKey) {
    LogicalKeyboardKey.arrowUp => TraversalDirection.up,
    LogicalKeyboardKey.arrowDown => TraversalDirection.down,
    LogicalKeyboardKey.arrowLeft => TraversalDirection.left,
    LogicalKeyboardKey.arrowRight => TraversalDirection.right,
    _ => null,
  };
  if (direction != null) {
    final field = context.findAncestorStateOfType<EditableTextState>();
    if (field == null) return KeyEventResult.ignored;
    Actions.maybeInvoke(field.context, DirectionalFocusIntent(direction));
    return KeyEventResult.handled;
  }
  if (event.logicalKey == LogicalKeyboardKey.select) {
    unawaited(SystemChannels.textInput.invokeMethod<void>('TextInput.show'));
    return KeyEventResult.handled;
  }
  return KeyEventResult.ignored;
}
