import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../api/subsonic_client.dart';
import '../../app_info.dart';
import '../../data/settings.dart';
import '../../state/session.dart';
import '../../state/ui_state.dart';
import '../format.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/cover_editor.dart';

class SettingsView extends ConsumerStatefulWidget {
  const SettingsView({super.key});

  @override
  ConsumerState<SettingsView> createState() => _SettingsViewState();
}

class _SettingsViewState extends ConsumerState<SettingsView> {
  static const _cacheSizes = [100, 250, 500, 1000, 2000, 5000];

  late Future<int> _cacheSize = ref.read(servicesProvider).covers.size();

  late Future<int> _downloadSize = ref.read(downloadsProvider).size();

  Future<void> _removeDownloads() async {
    final downloads = ref.read(downloadsProvider);
    final sure = await confirm(
      context,
      title: 'Remove all downloads?',
      text:
          'Downloaded music will be deleted from this ${context.device}. '
          'Nothing changes on the server.',
      action: 'Remove all',
    );
    if (sure) downloads.removeAll();
  }

  Future<void> _clearCovers() async {
    final covers = ref.read(servicesProvider).covers;
    await covers.clear();
    PaintingBinding.instance.imageCache.clear();
    if (mounted) setState(() => _cacheSize = covers.size());
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    final settings = ref.watch(settingsProvider);
    final change = ref.read(settingsProvider.notifier).change;
    final downloaded = ref.watch(
      downloadsProvider.select((downloads) => downloads.readyCount),
    );
    ref.listen(downloadsProvider.select((d) => d.readyCount), (_, _) {
      setState(() => _downloadSize = ref.read(downloadsProvider).size());
    });
    return Align(
      alignment: Alignment.topCenter,
      child: SingleChildScrollView(
        // Below the button that leads back.
        padding: context.isCompact
            ? const EdgeInsets.fromLTRB(16, 56, 16, 32)
            : const EdgeInsets.fromLTRB(24, 32, 24, 32),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Settings',
                style: Theme.of(context).textTheme.displaySmall!
                    .copyWith(fontSize: 32),
              ),
              _Section('Account', [
                _Line(
                  'Server',
                  large: true,
                  child: Text('${session.config?.url ?? ''}'),
                ),
                _Line('User', child: Text(session.username)),
                _Line(
                  'Sign out',
                  detail:
                      'Deletes the password, the queue, the covers and the '
                      'downloads from this ${context.device}.',
                  child: OutlinedButton(
                    onPressed: () => unawaited(signOut(context, ref)),
                    child: const Text('Sign out'),
                  ),
                ),
              ]),
              _Section('Appearance', [
                _Line(
                  'Accent color',
                  large: true,
                  child: Wrap(
                    children: [
                      for (final MapEntry(key: name, value: color)
                          in accentPresets.entries)
                        Swatch(
                          tooltip: name,
                          colors: [color],
                          selected: settings.accent == color.toARGB32(),
                          onSelected: () => change(
                            (s) => s.copyWith(accent: color.toARGB32()),
                          ),
                        ),
                    ],
                  ),
                ),
                _Line(
                  'Any other color',
                  large: true,
                  child: _HueSlider(
                    color: Color(settings.accent),
                    onChanged: (color) =>
                        change((s) => s.copyWith(accent: color.toARGB32())),
                  ),
                ),
              ]),
              if (ref.read(servicesProvider).platform.hasTray)
                _Section('Window', [
                  _Line(
                    'When the window is closed',
                    detail:
                        'In the tray the music goes on. Click the icon next to '
                        'the clock to open the window again.',
                    child: _Choice(
                      value: settings.closeToTray,
                      values: const [false, true],
                      label: (tray) => tray ? 'Keep in the tray' : 'Quit',
                      onChanged: (tray) =>
                          change((s) => s.copyWith(closeToTray: tray)),
                    ),
                  ),
                ]),
              _Section('Playback', [
                _Line(
                  context.isTouch ? 'Quality on Wi-Fi' : 'Quality',
                  detail:
                      'Anything but Original asks the server to convert songs '
                      'that are larger. Applies from the next song.',
                  child: _Choice(
                    value: settings.quality,
                    values: Quality.values,
                    label: (quality) => quality.label,
                    onChanged: (quality) =>
                        change((s) => s.copyWith(quality: quality)),
                  ),
                ),
                if (context.isTouch)
                  _Line(
                    'Quality on mobile data',
                    child: _Choice(
                      value: settings.mobileQuality,
                      values: Quality.values,
                      label: (quality) => quality.label,
                      onChanged: (quality) =>
                          change((s) => s.copyWith(mobileQuality: quality)),
                    ),
                  ),
                _Line(
                  'Even out loudness',
                  detail:
                      'Uses the ReplayGain tags in your files. Songs without '
                      'them play as they are.',
                  child: _Choice(
                    value: settings.replayGain,
                    values: ReplayGainMode.values,
                    label: (mode) => mode.label,
                    onChanged: (mode) =>
                        change((s) => s.copyWith(replayGain: mode)),
                  ),
                ),
              ]),
              _Section('Downloads', [
                _Line(
                  'Quality',
                  detail:
                      'Lower quality takes less space. Applies to songs '
                      'downloaded from now on.',
                  child: _Choice(
                    value: settings.downloadQuality,
                    values: Quality.values,
                    label: (quality) => quality.label,
                    onChanged: (quality) =>
                        change((s) => s.copyWith(downloadQuality: quality)),
                  ),
                ),
                if (context.isTouch)
                  _Line(
                    'Download over mobile data',
                    detail: 'When off, downloads wait for Wi-Fi.',
                    child: Switch(
                      value: settings.downloadOnMobile,
                      onChanged: (on) =>
                          change((s) => s.copyWith(downloadOnMobile: on)),
                    ),
                  ),
                _Line(
                  'In use',
                  detail: count(downloaded, 'song'),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 14,
                    children: [
                      FutureBuilder(
                        future: _downloadSize,
                        builder: (_, size) => Text(formatBytes(size.data ?? 0)),
                      ),
                      OutlinedButton(
                        onPressed: downloaded == 0
                            ? null
                            : () => unawaited(_removeDownloads()),
                        child: const Text('Remove all'),
                      ),
                    ],
                  ),
                ),
              ]),
              _Section('Covers on this ${context.device}', [
                _Line(
                  'Limit',
                  detail: 'Covers not shown for the longest are deleted first.',
                  child: _Choice(
                    value: settings.coverCacheMegabytes,
                    values: {
                      ..._cacheSizes,
                      settings.coverCacheMegabytes,
                    }.toList()..sort(),
                    label: (size) =>
                        size < 1000 ? '$size MB' : '${size / 1000} GB',
                    onChanged: (size) =>
                        change((s) => s.copyWith(coverCacheMegabytes: size)),
                  ),
                ),
                _Line(
                  'In use',
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 14,
                    children: [
                      FutureBuilder(
                        future: _cacheSize,
                        builder: (_, size) => Text(formatBytes(size.data ?? 0)),
                      ),
                      OutlinedButton(
                        onPressed: () => unawaited(_clearCovers()),
                        child: const Text('Clear'),
                      ),
                    ],
                  ),
                ),
              ]),
              _Section('About', [
                _Line(
                  'Version',
                  child: Text(
                    '$appName ${ref.read(servicesProvider).platform.version}',
                  ),
                ),
                _Line(
                  'Open source licenses',
                  detail:
                      'Sound is played by libmpv, which is licensed under the '
                      'LGPL.',
                  child: OutlinedButton(
                    onPressed: () => showDialog<void>(
                      context: context,
                      builder: (_) => Dialog(
                        clipBehavior: Clip.antiAlias,
                        child: SizedBox(
                          width: 720,
                          height: 560,
                          child: LicensePage(
                            applicationName: appName,
                            applicationVersion: ref
                                .read(servicesProvider)
                                .platform
                                .version,
                          ),
                        ),
                      ),
                    ),
                    child: const Text('Show'),
                  ),
                ),
              ]),
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> signOut(BuildContext context, WidgetRef ref) async {
  final session = ref.read(sessionProvider.notifier);
  final sure = await confirm(
    context,
    title: 'Sign out?',
    text:
        'The password, the queue, the covers and the downloads will be deleted '
        'from this ${context.device}. Nothing changes on the server.',
    action: 'Sign out',
  );
  if (sure) await session.signOut();
}

class _Section extends StatelessWidget {
  const _Section(this.title, this.lines);

  final String title;
  final List<Widget> lines;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 28),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height: 10),
        Material(
          color: AppColors.background,
          borderRadius: BorderRadius.circular(10),
          child: Column(
            children: [
              for (final (i, line) in lines.indexed) ...[
                if (i > 0) const Divider(),
                line,
              ],
            ],
          ),
        ),
      ],
    ),
  );
}

class _Line extends StatelessWidget {
  const _Line(
    this.title, {
    required this.child,
    this.detail,
    this.large = false,
  });

  final String title;
  final String? detail;
  final Widget child;

  /// Whether the child needs a line of its own on a narrow page.
  final bool large;

  @override
  Widget build(BuildContext context) {
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: Theme.of(context).textTheme.titleSmall),
        if (detail != null) ...[
          const SizedBox(height: 4),
          Text(detail!, style: Theme.of(context).textTheme.bodySmall),
        ],
      ],
    );
    return LayoutBuilder(
      builder: (context, constraints) => Padding(
        padding: EdgeInsets.symmetric(
          horizontal: context.isCompact ? 14 : 18,
          vertical: 14,
        ),
        child: large && constraints.maxWidth < 480
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  text,
                  const SizedBox(height: 10),
                  SizedBox(width: double.infinity, child: child),
                ],
              )
            : Row(
                children: [
                  Expanded(child: text),
                  SizedBox(width: context.isCompact ? 12 : 24),
                  child,
                ],
              ),
      ),
    );
  }
}

class _Choice<T> extends StatelessWidget {
  const _Choice({
    required this.value,
    required this.values,
    required this.label,
    required this.onChanged,
  });

  final T value;
  final List<T> values;
  final String Function(T value) label;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) => DropdownButton<T>(
    value: value,
    underline: const SizedBox(),
    borderRadius: BorderRadius.circular(8),
    dropdownColor: AppColors.raised,
    style: Theme.of(context).textTheme.bodyMedium,
    items: [
      for (final value in values)
        DropdownMenuItem(value: value, child: Text(label(value))),
    ],
    onChanged: (value) {
      if (value is T) onChanged(value);
    },
  );
}

/// Picks a hue on a rainbow.
class _HueSlider extends StatelessWidget {
  const _HueSlider({required this.color, required this.onChanged});

  final Color color;
  final ValueChanged<Color> onChanged;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 272,
    height: 34,
    child: Stack(
      alignment: Alignment.center,
      children: [
        Container(
          height: 10,
          margin: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(5),
            gradient: LinearGradient(
              colors: [
                for (var hue = 0; hue <= 360; hue += 20)
                  accentOfHue(hue.toDouble()),
              ],
            ),
          ),
        ),
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            activeTrackColor: Colors.transparent,
            inactiveTrackColor: Colors.transparent,
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 9),
          ),
          child: Slider(
            max: 360,
            value: HSLColor.fromColor(color).hue.clamp(0, 360),
            semanticFormatterCallback: (hue) => 'Hue ${hue.round()}',
            onChanged: (hue) => onChanged(accentOfHue(hue.clamp(0, 359.9))),
          ),
        ),
      ],
    ),
  );
}
