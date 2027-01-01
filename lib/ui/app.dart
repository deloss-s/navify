import 'dart:async';
import 'dart:ui' show AppExitResponse;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../app_info.dart';
import '../platform/platform_services.dart';
import '../state/library.dart';
import '../state/session.dart';
import '../state/ui_state.dart';
import 'format.dart';
import 'login_screen.dart';
import 'shell.dart';
import 'theme.dart';
import 'tv/remote.dart';
import 'widgets/common.dart';

/// The root widget. Also the one place that handles shortcuts and the menu.
class NavifyApp extends ConsumerStatefulWidget {
  const NavifyApp({super.key});

  @override
  ConsumerState<NavifyApp> createState() => _NavifyAppState();
}

class _NavifyAppState extends ConsumerState<NavifyApp> {
  static final _shortcuts = {
    LogicalKeyboardKey.comma: MenuCommand.settings,
    LogicalKeyboardKey.keyK: MenuCommand.search,
    LogicalKeyboardKey.keyL: MenuCommand.like,
    LogicalKeyboardKey.keyR: MenuCommand.refresh,
    LogicalKeyboardKey.keyP: MenuCommand.playPause,
    LogicalKeyboardKey.arrowRight: MenuCommand.next,
    LogicalKeyboardKey.arrowLeft: MenuCommand.previous,
    LogicalKeyboardKey.arrowUp: MenuCommand.volumeUp,
    LogicalKeyboardKey.arrowDown: MenuCommand.volumeDown,
  };

  late final _services = ref.read(servicesProvider);
  late final StreamSubscription<MenuCommand> _commands;
  late final StreamSubscription<String> _errors;
  late final StreamSubscription<String> _problems;
  late final AppLifecycleListener _lifecycle;
  bool _typing = false;
  Timer? _work;

  @override
  void initState() {
    super.initState();
    _services.player.addListener(_onWork);
    _services.downloads.addListener(_onWork);
    _commands = _services.platform.menuCommands.listen(_run);
    _errors = _services.player.errors.listen(showMessage);
    _problems = _services.downloads.problems.listen(showMessage);
    _lifecycle = AppLifecycleListener(
      onExitRequested: () async {
        await _save();
        return AppExitResponse.exit;
      },
      // Android ends apps in the background without a word.
      onPause: () => unawaited(_save()),
    );
    FocusManager.instance.addListener(_onFocus);
    if (_services.platform.isTv) {
      // What is in focus is visible before the first press too.
      FocusManager.instance.highlightStrategy =
          FocusHighlightStrategy.alwaysTraditional;
    }
    _updateMenu();
    ref.listenManual(
      settingsProvider.select((s) => s.closeToTray),
      (_, on) => _services.platform.setCloseToTray(on),
      fireImmediately: true,
    );
  }

  @override
  void dispose() {
    _work?.cancel();
    _services.player.removeListener(_onWork);
    _services.downloads.removeListener(_onWork);
    unawaited(_commands.cancel());
    unawaited(_errors.cancel());
    unawaited(_problems.cancel());
    _lifecycle.dispose();
    FocusManager.instance.removeListener(_onFocus);
    super.dispose();
  }

  Future<void> _save() async {
    await _services.player.savePosition();
    await ref.read(settingsProvider.notifier).save();
  }

  /// Tells the system what goes on, a moment later: between two songs there
  /// is nothing for an instant.
  void _onWork() => _work ??= Timer(const Duration(milliseconds: 500), () {
    _work = null;
    final downloads = _services.downloads;
    _services.platform.updateWork(
      playing: _services.player.isPlaying,
      downloading: downloads.isRunning
          ? '${downloads.readyCount} of ${count(downloads.totalCount, 'song')}'
          : null,
    );
  });

  void _onFocus() {
    final context = FocusManager.instance.primaryFocus?.context;
    final typing =
        context != null &&
        (context.widget is EditableText ||
            context.findAncestorWidgetOfExactType<EditableText>() != null);
    if (typing == _typing) return;
    _typing = typing;
    _updateMenu();
  }

  void _updateMenu() => _services.platform.updateMenu(
    signedIn: ref.read(sessionProvider).signedIn,
    typing: _typing,
  );

  void _run(MenuCommand command) {
    if (!ref.read(sessionProvider).signedIn) return;
    final player = _services.player;
    void changeVolume(double step) => ref
        .read(settingsProvider.notifier)
        .change((s) => s.copyWith(volume: (s.volume + step).clamp(0.0, 1.0)));
    switch (command) {
      case MenuCommand.refresh:
        ref.read(sessionProvider.notifier).refresh();
      case MenuCommand.settings:
        ref.read(historyProvider.notifier).open(const SettingsPage());
      case MenuCommand.search:
        ref.read(historyProvider.notifier).open(const SearchPage());
        ref.read(searchFocusProvider).requestFocus();
      case MenuCommand.playPause:
        if (player.current != null) unawaited(player.togglePlay());
      case MenuCommand.next:
        if (player.current != null) unawaited(player.next());
      case MenuCommand.previous:
        if (player.current != null) unawaited(player.previous());
      case MenuCommand.volumeUp:
        changeVolume(0.05);
      case MenuCommand.volumeDown:
        changeVolume(-0.05);
      case MenuCommand.like:
        final song = player.current;
        if (song == null) return;
        final liked = ref.read(likesProvider)[song.id] ?? song.starred;
        unawaited(
          attempt(
            () => ref.read(likesProvider.notifier).set(song.id, liked: !liked),
            liked ? 'Removed from Liked Songs' : 'Added to Liked Songs',
          ),
        );
    }
  }

  /// The buttons of a remote control.
  KeyEventResult _onRemote(KeyEvent event) {
    // A button that is held was meant for what was there when it went down.
    if (event is KeyRepeatEvent && isOk(event.logicalKey)) {
      return KeyEventResult.handled;
    }
    if (_typing && onKeyInTextField(event) == KeyEventResult.handled) {
      return KeyEventResult.handled;
    }
    final player = _services.player;
    final action = switch (event.logicalKey) {
      LogicalKeyboardKey.mediaPlayPause => player.togglePlay,
      LogicalKeyboardKey.mediaPlay => player.play,
      LogicalKeyboardKey.mediaPause ||
      LogicalKeyboardKey.mediaStop => player.pause,
      LogicalKeyboardKey.mediaTrackNext => player.next,
      LogicalKeyboardKey.mediaTrackPrevious => player.previous,
      LogicalKeyboardKey.mediaFastForward => () => _skip(_skipStep),
      LogicalKeyboardKey.mediaRewind => () => _skip(-_skipStep),
      _ => null,
    };
    if (action == null || player.current == null) return KeyEventResult.ignored;
    if (event is KeyDownEvent) unawaited(action());
    return KeyEventResult.handled;
  }

  static const _skipStep = Duration(seconds: 10);

  Future<void> _skip(Duration step) =>
      _services.player.seek(_services.player.position.value + step);

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (_services.platform.isTv) {
      final result = _onRemote(event);
      if (result == KeyEventResult.handled) return result;
    }
    if (event is! KeyDownEvent || !ref.read(sessionProvider).signedIn) {
      return KeyEventResult.ignored;
    }
    final keys = HardwareKeyboard.instance;
    MenuCommand? command;
    if (event.logicalKey == LogicalKeyboardKey.space) {
      final plain =
          !keys.isControlPressed && !keys.isMetaPressed && !keys.isAltPressed;
      if (plain && !_typing) command = MenuCommand.playPause;
    } else if (!_services.platform.menuHandlesShortcuts &&
        keys.isControlPressed &&
        // AltGr, which types letters, is reported as both.
        !keys.isAltPressed) {
      final arrow = const {
        MenuCommand.next,
        MenuCommand.previous,
        MenuCommand.volumeUp,
        MenuCommand.volumeDown,
      }.contains(_shortcuts[event.logicalKey]);
      if (!arrow || !_typing) command = _shortcuts[event.logicalKey];
    }
    if (command == null) return KeyEventResult.ignored;
    _run(command);
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(sessionProvider.select((s) => s.signedIn), (_, signedIn) {
      _updateMenu();
    });
    final signedIn = ref.watch(sessionProvider.select((s) => s.signedIn));
    return MaterialApp(
      title: appName,
      debugShowCheckedModeBanner: false,
      theme: buildTheme(
        Color(ref.watch(settingsProvider.select((s) => s.accent))),
        touch: _services.platform.isTouch,
        tv: _services.platform.isTv,
      ),
      scaffoldMessengerKey: messengerKey,
      builder: (context, child) => Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onKeyEvent: _onKey,
        child: _services.platform.isTv
            ? RemoteControl(child: child!)
            : _services.platform.isTouch
            ? _onPhone(child!)
            : child!,
      ),
      home: signedIn ? const Shell() : const LoginScreen(),
    );
  }

  /// Light icons in the bars of the system, which the app draws behind. Rows
  /// have a fixed height, with room for text a third larger than usual.
  static Widget _onPhone(Widget child) => AnnotatedRegion(
    value: const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarIconBrightness: Brightness.light,
      systemNavigationBarContrastEnforced: false,
    ),
    child: MediaQuery.withClampedTextScaling(maxScaleFactor: 1.3, child: child),
  );
}
