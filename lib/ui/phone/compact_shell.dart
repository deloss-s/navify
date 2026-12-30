import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../state/session.dart';
import '../../state/ui_state.dart';
import '../shell.dart';
import '../sidebar.dart';
import '../theme.dart';
import 'mini_player.dart';

/// The layout for a narrow window, such as the outer screen of a foldable
/// phone: one page, with the player and three tabs below.
class CompactShell extends ConsumerWidget {
  const CompactShell({super.key});

  static const _tabs = <AppPage>[HomePage(), SearchPage(), LibraryPage()];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final history = ref.watch(historyProvider);
    final navigate = ref.read(historyProvider.notifier);
    final offline = ref.watch(sessionProvider.select((s) => s.offline));
    final page = history.page;
    final library = page is LibraryPage;
    return Scaffold(
      backgroundColor: AppColors.surface,
      body: SafeArea(
        bottom: false,
        child: Stack(
          children: [
            // Kept while other pages are open, with its filter and scroll
            // position.
            Positioned.fill(
              child: Offstage(
                offstage: !library,
                child: TickerMode(
                  enabled: library,
                  child: Material(
                    color: AppColors.surface,
                    child: Sidebar(key: Shell.libraryKey, collapsed: false),
                  ),
                ),
              ),
            ),
            if (!library)
              const Positioned.fill(
                child: Material(color: AppColors.surface, child: CurrentPage()),
              ),
            if (!isTab(page))
              Positioned(
                top: 4,
                left: 4,
                child: IconButton(
                  tooltip: 'Back',
                  style: const ButtonStyle(
                    backgroundColor: WidgetStatePropertyAll(Color(0xB3000000)),
                    foregroundColor: WidgetStatePropertyAll(AppColors.text),
                  ),
                  onPressed: navigate.back,
                  icon: const Icon(Icons.arrow_back_rounded),
                ),
              ),
          ],
        ),
      ),
      bottomNavigationBar: ColoredBox(
        color: AppColors.background,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (offline) const _OfflineLine(),
            const MiniPlayer(),
            NavigationBar(
              height: 60,
              backgroundColor: AppColors.background,
              indicatorColor: Colors.transparent,
              labelTextStyle: WidgetStateProperty.resolveWith(
                (states) => TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: states.contains(WidgetState.selected)
                      ? AppColors.text
                      : AppColors.textMuted,
                ),
              ),
              selectedIndex: _tabs.indexWhere(
                (tab) => tab.runtimeType == _tabOf(history).runtimeType,
              ),
              onDestinationSelected: (index) => navigate.openTab(_tabs[index]),
              destinations: const [
                NavigationDestination(
                  icon: Icon(Icons.home_outlined),
                  selectedIcon: Icon(Icons.home_rounded, color: AppColors.text),
                  label: 'Home',
                ),
                NavigationDestination(
                  icon: Icon(Icons.search_rounded),
                  selectedIcon: Icon(
                    Icons.search_rounded,
                    color: AppColors.text,
                  ),
                  label: 'Search',
                ),
                NavigationDestination(
                  icon: Icon(Icons.library_music_outlined),
                  selectedIcon: Icon(
                    Icons.library_music_rounded,
                    color: AppColors.text,
                  ),
                  label: 'Library',
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  static bool isTab(AppPage page) =>
      _tabs.any((tab) => tab.runtimeType == page.runtimeType);

  /// The tab from which the user got to the current page.
  static AppPage _tabOf(History history) => history.entries
      .take(history.index + 1)
      .map((entry) => entry.$2)
      .lastWhere(isTab, orElse: () => const HomePage());
}

class _OfflineLine extends ConsumerWidget {
  const _OfflineLine();

  @override
  Widget build(BuildContext context, WidgetRef ref) => InkWell(
    onTap: ref.read(sessionProvider.notifier).refresh,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        spacing: 8,
        children: [
          const Icon(Icons.cloud_off_rounded, size: 16),
          Text(
            'Offline. Tap to try again',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    ),
  );
}
