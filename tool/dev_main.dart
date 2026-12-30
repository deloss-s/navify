// The app, already signed in to the test server and printing timings. It is
// built with its own ID, apart from the installed app:
//
//   TARGET=tool/dev_main.dart scripts/build_macos.sh
//   NAVIFY_STARTED=<ms since epoch> build/macos_dev/Navify.app/Contents/MacOS/Navify
//
// On the emulator, where the test server is reached through a tunnel:
//
//   TARGET=tool/dev_main.dart scripts/build_android.sh
//   adb reverse tcp:14533 tcp:14533
//   adb install build/android_dev/Navify.apk
//
// For Windows, scripts/build_windows.sh takes the same TARGET. Wine runs it.
//
// With NAVIFY_SCROLL=1 it also scrolls through the longest playlist, with
// NAVIFY_PLAY=1 it plays it over and over. NAVIFY_LOG names a file for the
// timings. NAVIFY_SHOTS names a folder for pictures of the main pages.
import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' hide RepeatMode;
import 'package:navify/api/models.dart';
import 'package:navify/api/server_config.dart';
import 'package:navify/data/credentials.dart';
import 'package:navify/main.dart';
import 'package:navify/platform/android_platform.dart';
import 'package:navify/platform/macos_platform.dart';
import 'package:navify/platform/windows_platform.dart';
import 'package:navify/player/play_queue.dart';
import 'package:navify/state/app_services.dart';
import 'package:navify/state/library.dart';
import 'package:navify/state/ui_state.dart';
import 'package:navify/ui/app.dart';
import 'package:navify/ui/pages/page_parts.dart';
import 'package:navify/ui/widgets/track_table.dart';

// Android drops the standard output.
void _log(String text) {
  // ignore: avoid_print
  print('[dev] $text');
  // Windows drops it too.
  if (Platform.environment['NAVIFY_LOG'] case final file?) {
    File(file).writeAsStringSync('$text\n', mode: FileMode.append);
  }
}

Future<void> main() async {
  final watch = Stopwatch()..start();
  WidgetsFlutterBinding.ensureInitialized();
  final environment = Platform.environment;
  final platform = switch (Platform.operatingSystem) {
    'android' => await AndroidPlatform.create(),
    'windows' => await WindowsPlatform.create(),
    _ => await MacosPlatform.create(),
  };
  final store = CredentialStore(platform.secrets);
  if (await store.load() == null) {
    // The defaults of scripts/test_server.sh.
    await store.save(
      ServerConfig(
        url: Uri.parse('http://localhost:14533'),
        username: 'admin',
        password: 'navify-test',
      ),
    );
    _log('saved the test sign-in in the password store');
  }
  final services = await startApp();
  await WidgetsBinding.instance.waitUntilFirstFrameRasterized;
  final started = int.tryParse(environment['NAVIFY_STARTED'] ?? '');
  _log(
    'first frame ${watch.elapsedMilliseconds} ms after main'
    '${started == null ? '' : ', ${DateTime.now().millisecondsSinceEpoch - started} ms after launch'}',
  );
  services.player.errors.listen((error) => _log('player: $error'));
  String? song;
  final change = Stopwatch();
  services.player.addListener(() {
    if (services.player.current?.id != song) {
      song = services.player.current?.id;
      change
        ..reset()
        ..start();
    }
  });
  services.player.position.addListener(() {
    if (change.isRunning && services.player.position.value > Duration.zero) {
      change.stop();
      _log('sound ${change.elapsedMilliseconds} ms after the song changed');
    }
  });
  if (environment['NAVIFY_PLAY'] != null) await _play(services);
  if (environment['NAVIFY_SCROLL'] != null) await _measureScrolling();
  if (environment['NAVIFY_SHOTS'] case final folder?) await _shots(folder);
}

Future<void> _shots(String folder) async {
  final container = ProviderScope.containerOf(
    _find((element) => element.widget is NavifyApp)!,
    listen: false,
  );
  final history = container.read(historyProvider.notifier);
  Future<void> shot(String name) async {
    await Future<void>.delayed(const Duration(seconds: 2));
    final view = WidgetsBinding.instance.renderViews.first;
    final ratio = view.flutterView.devicePixelRatio;
    // ignore: invalid_use_of_protected_member
    final image = await (view.layer! as OffsetLayer).toImage(
      Offset.zero & view.flutterView.physicalSize,
    );
    final bytes = await image.toByteData(format: ImageByteFormat.png);
    File('$folder/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
    _log('$name: ${image.width}x${image.height} at $ratio');
  }

  await shot('playing');
  history.open(const HomePage());
  await shot('home');
  history.open(const SettingsPage());
  await shot('settings');
}

Future<Playlist> _openLongestPlaylist() async {
  final container = ProviderScope.containerOf(
    _find((element) => element.widget is NavifyApp)!,
    listen: false,
  );
  final playlists = [...await container.read(playlistsProvider.future)]
    ..sort((a, b) => b.songCount.compareTo(a.songCount));
  container
      .read(historyProvider.notifier)
      .open(PlaylistPage(playlists.first.id));
  return container.read(playlistProvider(playlists.first.id).future);
}

Future<void> _play(AppServices services) async {
  await Future<void>.delayed(const Duration(seconds: 1));
  final playlist = await _openLongestPlaylist();
  final player = services.player;
  while (player.repeat != RepeatMode.all) {
    player.cycleRepeat();
  }
  await player.playSongs(playlist.songs, source: playlist.name);
}

/// Opens the longest playlist and scrolls through all of it.
Future<void> _measureScrolling() async {
  await Future<void>.delayed(const Duration(seconds: 2));
  final playlist = await _openLongestPlaylist();
  await Future<void>.delayed(const Duration(seconds: 3));
  final view = _find(
    (element) =>
        element is StatefulElement &&
        element.widget is Scrollable &&
        element.findAncestorWidgetOfExactType<TrackTable>() == null &&
        element.findAncestorWidgetOfExactType<TintedPage>() != null,
  )!;
  final position =
      ((view as StatefulElement).state as ScrollableState).position;
  final frames = <FrameTiming>[];
  void collect(List<FrameTiming> timings) => frames.addAll(timings);
  WidgetsBinding.instance.addTimingsCallback(collect);
  await position.animateTo(
    position.maxScrollExtent,
    duration: const Duration(seconds: 15),
    curve: Curves.linear,
  );
  await Future<void>.delayed(const Duration(seconds: 1));
  WidgetsBinding.instance.removeTimingsCallback(collect);
  final spans = [
    for (final frame in frames)
      frame.buildDuration.inMicroseconds + frame.rasterDuration.inMicroseconds,
  ]..sort();
  _log(
    '${playlist.songCount} rows, ${frames.length} frames in 15 s, '
    'build and raster: median ${spans[spans.length ~/ 2] / 1000} ms, '
    '99% ${spans[spans.length * 99 ~/ 100] / 1000} ms, '
    'worst ${spans.last / 1000} ms',
  );
}

Element? _find(bool Function(Element element) test) {
  Element? found;
  void visit(Element element) {
    if (found != null) return;
    if (test(element)) {
      found = element;
    } else {
      element.visitChildren(visit);
    }
  }

  visit(WidgetsBinding.instance.rootElement!);
  return found;
}
