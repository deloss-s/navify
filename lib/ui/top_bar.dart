import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../state/session.dart';
import '../state/ui_state.dart';
import 'pages/settings_page.dart';
import 'theme.dart';
import 'widgets/song_menu.dart';

/// Empty space that moves the window, as a title bar does.
class WindowDragArea extends ConsumerWidget {
  const WindowDragArea({super.key, this.child});

  final Widget? child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final platform = ref.read(servicesProvider).platform;
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onPanStart: (_) => platform.startWindowDrag(),
      onDoubleTap: platform.titleBarDoubleClick,
      child: child ?? const SizedBox.expand(),
    );
  }
}

class TopBar extends ConsumerWidget {
  const TopBar({super.key});

  static const height = 52.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final history = ref.watch(historyProvider);
    final navigate = ref.read(historyProvider.notifier);
    final platform = ref.read(servicesProvider).platform;
    final offline = ref.watch(sessionProvider.select((s) => s.offline));
    return SizedBox(
      height: height,
      child: Stack(
        children: [
          const Positioned.fill(child: WindowDragArea()),
          Row(
            children: [
              SizedBox(width: platform.windowButtonsWidth),
              // Phones have a gesture for it.
              if (!context.isTouch) ...[
                IconButton(
                  tooltip: 'Back',
                  onPressed: history.canGoBack ? navigate.back : null,
                  icon: const Icon(Icons.chevron_left_rounded, size: 26),
                ),
                IconButton(
                  tooltip: 'Forward',
                  onPressed: history.canGoForward ? navigate.forward : null,
                  icon: const Icon(Icons.chevron_right_rounded, size: 26),
                ),
              ] else
                const SizedBox(width: 48),
              Expanded(
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    IconButton(
                      tooltip: 'Home',
                      isSelected:
                          history.page is HomePage ||
                          history.page is LibraryPage,
                      onPressed: () => navigate.open(const HomePage()),
                      icon: const Icon(Icons.home_outlined, size: 24),
                      selectedIcon: const Icon(Icons.home_rounded, size: 24),
                    ),
                    const SizedBox(width: 8),
                    const Flexible(child: SearchField()),
                  ],
                ),
              ),
              if (offline)
                Tooltip(
                  message: 'No connection to the server. Press to try again.',
                  child: TextButton.icon(
                    onPressed: ref.read(sessionProvider.notifier).refresh,
                    icon: const Icon(Icons.cloud_off_rounded, size: 18),
                    label: const Text('Offline'),
                  ),
                ),
              const UserButton(),
              const SizedBox(width: 12),
            ],
          ),
        ],
      ),
    );
  }
}

/// Opens the search page and searches as the user types.
class SearchField extends ConsumerStatefulWidget {
  const SearchField({super.key, this.onSubmitted});

  final VoidCallback? onSubmitted;

  @override
  ConsumerState<SearchField> createState() => _SearchFieldState();
}

class _SearchFieldState extends ConsumerState<SearchField> {
  late final _text = TextEditingController(text: ref.read(searchQueryProvider));
  late final _focus = ref.read(searchFocusProvider);

  @override
  void initState() {
    super.initState();
    _focus.addListener(_open);
  }

  @override
  void dispose() {
    _focus.removeListener(_open);
    _text.dispose();
    super.dispose();
  }

  void _open() {
    if (_focus.hasFocus) {
      ref.read(historyProvider.notifier).open(const SearchPage());
    }
  }

  void _search(String text) {
    ref.read(searchQueryProvider.notifier).set(text);
    ref.read(historyProvider.notifier).open(const SearchPage());
  }

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: 440),
    child: SizedBox(
      height: context.isTouch ? 46 : 36,
      child: TextField(
        controller: _text,
        focusNode: _focus,
        onChanged: _search,
        textInputAction: TextInputAction.search,
        onSubmitted: (_) => widget.onSubmitted?.call(),
        style: Theme.of(context).textTheme.bodyMedium,
        textAlignVertical: TextAlignVertical.center,
        decoration: InputDecoration(
          hintText: 'Search songs, artists and albums',
          contentPadding: EdgeInsets.zero,
          prefixIcon: const Icon(Icons.search_rounded, size: 20),
          suffixIcon: ValueListenableBuilder(
            valueListenable: _text,
            builder: (context, value, _) => value.text.isEmpty || context.isTv
                ? const SizedBox()
                : IconButton(
                    tooltip: 'Clear',
                    onPressed: () {
                      _text.clear();
                      _search('');
                      _focus.requestFocus();
                    },
                    icon: const Icon(Icons.close_rounded, size: 18),
                  ),
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(23),
            borderSide: BorderSide.none,
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(23),
            borderSide: BorderSide(color: context.accent, width: 1.5),
          ),
        ),
      ),
    ),
  );
}

/// The user's initial, with the settings behind it.
class UserButton extends ConsumerWidget {
  const UserButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(sessionProvider.select((s) => s.username));
    return IconButton(
      tooltip: user,
      onPressed: () {
        final box = context.findRenderObject()! as RenderBox;
        unawaited(
          showActions(
            context,
            box.localToGlobal(box.size.bottomLeft(Offset.zero)),
            [
              menuItem(
                Icons.settings_outlined,
                'Settings',
                () => ref
                    .read(historyProvider.notifier)
                    .open(const SettingsPage()),
              ),
              menuItem(
                Icons.logout_rounded,
                'Sign out',
                () => unawaited(signOut(context, ref)),
              ),
            ],
          ),
        );
      },
      icon: CircleAvatar(
        radius: 14,
        backgroundColor: AppColors.raised,
        child: Text(
          user.isEmpty ? '?' : user.characters.first.toUpperCase(),
          style: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: AppColors.text,
          ),
        ),
      ),
    );
  }
}
