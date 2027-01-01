import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../api/models.dart';
import '../../state/library.dart';
import '../theme.dart';
import 'common.dart';
import 'cover_art.dart';

/// Lets the user generate a cover and saves it on the server.
Future<void> editCover(BuildContext context, Playlist playlist) =>
    showDialog<void>(
      context: context,
      builder: (_) => CoverEditor(playlist: playlist),
    );

class CoverEditor extends ConsumerStatefulWidget {
  const CoverEditor({super.key, required this.playlist});

  final Playlist playlist;

  @override
  ConsumerState<CoverEditor> createState() => _CoverEditorState();
}

class _CoverEditorState extends ConsumerState<CoverEditor> {
  static final _random = Random();

  late final _title = TextEditingController(text: widget.playlist.name);
  CoverStyle _style = _any(CoverStyle.values);
  int _palette = _random.nextInt(coverPalettes.length);
  int _seed = _random.nextInt(1 << 31);
  bool _saving = false;

  static T _any<T>(List<T> values) => values[_random.nextInt(values.length)];

  CoverDesign get _design => CoverDesign(
    title: _title.text,
    style: _style,
    palette: _palette,
    seed: _seed,
  );

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() change, String done) async {
    setState(() => _saving = true);
    final saved = await attempt(change, done);
    if (!mounted) return;
    if (saved) {
      Navigator.pop(context);
    } else {
      setState(() => _saving = false);
    }
  }

  Future<void> _save() {
    final editor = ref.read(playlistEditorProvider);
    return _run(
      () async => editor.setCover(widget.playlist.id, await _design.toPng()),
      'Cover saved on the server',
    );
  }

  Future<void> _remove() => _run(
    () => ref.read(playlistEditorProvider).removeCover(widget.playlist.id),
    'Cover removed',
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    Widget label(String text) => Padding(
      padding: const EdgeInsets.only(top: 16, bottom: 8),
      child: Text(text, style: theme.bodySmall),
    );
    final preview = Column(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: Semantics(
            image: true,
            label: 'Preview of the cover',
            child: CustomPaint(
              size: Size.square(context.isCompact ? 200 : 280),
              painter: CoverPainter(_design),
            ),
          ),
        ),
        const SizedBox(height: 12),
        TextButton.icon(
          autofocus: context.isTv,
          onPressed: () => setState(() {
            _style = _any(CoverStyle.values);
            _palette = _random.nextInt(coverPalettes.length);
            _seed = _random.nextInt(1 << 31);
          }),
          icon: const Icon(Icons.casino_outlined, size: 18),
          label: const Text('Surprise me'),
        ),
      ],
    );
    final options = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: _title,
          maxLength: 80,
          decoration: const InputDecoration(
            hintText: 'Text on the cover',
            counterText: '',
          ),
          onChanged: (_) => setState(() {}),
        ),
        label('Shapes'),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final style in CoverStyle.values)
              PillButton(
                label: style.label,
                selected: style == _style,
                onSelected: () => setState(() => _style = style),
              ),
          ],
        ),
        label('Colors'),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (i, colors) in coverPalettes.indexed)
              Swatch(
                tooltip: 'Colors ${i + 1}',
                colors: colors,
                selected: i == _palette,
                onSelected: () => setState(() => _palette = i),
              ),
          ],
        ),
        const SizedBox(height: 16),
        TextButton.icon(
          onPressed: () => setState(() => _seed = _random.nextInt(1 << 31)),
          icon: const Icon(Icons.shuffle_rounded, size: 18),
          label: const Text('Move shapes'),
        ),
      ],
    );
    final compact = context.isCompact;
    return AlertDialog(
      insetPadding: compact ? const EdgeInsets.all(16) : null,
      title: Text('Edit cover', style: theme.headlineSmall),
      content: SizedBox(
        width: 620,
        child: SingleChildScrollView(
          child: compact
              ? Column(children: [preview, const SizedBox(height: 8), options])
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    preview,
                    const SizedBox(width: 24),
                    Expanded(child: options),
                  ],
                ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : _remove,
          child: const Text('Remove cover'),
        ),
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: Text(_saving ? 'Saving…' : 'Save'),
        ),
      ],
    );
  }
}

/// A choice among a few, as a rounded chip.
class PillButton extends StatelessWidget {
  const PillButton({
    super.key,
    required this.label,
    required this.selected,
    required this.onSelected,
  });

  final String label;
  final bool selected;
  final VoidCallback onSelected;

  @override
  Widget build(BuildContext context) => ChoiceChip(
    label: Text(label),
    selected: selected,
    showCheckmark: false,
    labelStyle: TextStyle(
      fontFamily: 'Inter',
      fontSize: 12.5,
      fontWeight: FontWeight.w500,
      color: selected ? context.onAccent : AppColors.text,
    ),
    backgroundColor: AppColors.raised,
    selectedColor: context.accent,
    side: WidgetStateBorderSide.resolveWith(
      (states) => states.contains(WidgetState.focused)
          ? const BorderSide(color: AppColors.text, width: 2)
          : BorderSide.none,
    ),
    shape: const StadiumBorder(),
    onSelected: (_) => onSelected(),
  );
}

/// A round sample of one or several colors.
class Swatch extends StatefulWidget {
  const Swatch({
    super.key,
    required this.tooltip,
    required this.colors,
    required this.selected,
    required this.onSelected,
  });

  final String tooltip;
  final List<Color> colors;
  final bool selected;
  final VoidCallback onSelected;

  @override
  State<Swatch> createState() => _SwatchState();
}

class _SwatchState extends State<Swatch> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: widget.tooltip,
    child: Semantics(
      button: true,
      selected: widget.selected,
      label: widget.tooltip,
      child: InkWell(
        onTap: widget.onSelected,
        customBorder: const CircleBorder(),
        focusColor: AppColors.selected,
        onFocusChange: (focused) => setState(() => _focused = focused),
        child: Container(
          width: 34,
          height: 34,
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
              width: 2,
              color: _focused
                  ? context.accent
                  : widget.selected
                  ? AppColors.text
                  : Colors.transparent,
            ),
          ),
          child: ClipOval(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final color in widget.colors)
                  Expanded(child: ColoredBox(color: color)),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
