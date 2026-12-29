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

class SettingsView extends ConsumerStatefulWidget {
  const SettingsView({super.key});

  @override
  ConsumerState<SettingsView> createState() => _SettingsViewState();
}

class _SettingsViewState extends ConsumerState<SettingsView> {
  static const _cacheSizes = [100, 250, 500, 1000, 2000, 5000];

  late Future<int> _cacheSize = ref.read(servicesProvider).covers.size();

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
    return Align(
      alignment: Alignment.topCenter,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 32, 24, 32),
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
                _Line('Server', child: Text('${session.config?.url ?? ''}')),
                _Line('User', child: Text(session.username)),
                _Line(
                  'Sign out',
                  detail:
                      'Deletes the password, the queue and the covers from '
                      'this computer.',
                  child: OutlinedButton(
                    onPressed: () => unawaited(signOut(context, ref)),
                    child: const Text('Sign out'),
                  ),
                ),
              ]),
              _Section('Playback', [
                _Line(
                  'Quality',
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
              _Section('Covers on this computer', [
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
        'The password, the queue and the covers will be deleted from this '
        'computer. Nothing changes on the server.',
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
  const _Line(this.title, {required this.child, this.detail});

  final String title;
  final String? detail;
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: Theme.of(context).textTheme.titleSmall),
              if (detail != null) ...[
                const SizedBox(height: 4),
                Text(detail!, style: Theme.of(context).textTheme.bodySmall),
              ],
            ],
          ),
        ),
        const SizedBox(width: 24),
        child,
      ],
    ),
  );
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
