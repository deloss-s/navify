import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../state/ui_state.dart';
import '../theme.dart';
import '../top_bar.dart';
import 'remote.dart';

/// The search field. The keyboard covers half of a TV, so it opens with OK and
/// not as soon as the field is in focus.
class TvSearchField extends ConsumerStatefulWidget {
  const TvSearchField({super.key});

  @override
  ConsumerState<TvSearchField> createState() => _TvSearchFieldState();
}

class _TvSearchFieldState extends ConsumerState<TvSearchField> {
  final _frame = FocusNode(debugLabel: 'Search field');
  late final _text = ref.read(searchFocusProvider);

  @override
  void initState() {
    super.initState();
    _text.skipTraversal = true;
  }

  @override
  void dispose() {
    _frame.dispose();
    super.dispose();
  }

  void _type() => _text.hasFocus
      ? unawaited(SystemChannels.textInput.invokeMethod<void>('TextInput.show'))
      : _text.requestFocus();

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(context.gutter, 24, context.gutter, 4),
    child: Align(
      alignment: Alignment.centerLeft,
      child: Pressable(
        focusNode: _frame,
        autofocus: true,
        onPress: _type,
        builder: (context, {required focused}) => DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(23),
            border: Border.all(
              color: focused ? AppColors.text : Colors.transparent,
              width: 2,
            ),
          ),
          child: SearchField(onSubmitted: _frame.requestFocus),
        ),
      ),
    ),
  );
}
