import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navify/data/settings.dart';
import 'package:navify/player/play_queue.dart' as queue;
import 'package:navify/state/ui_state.dart';
import 'package:navify/ui/login_screen.dart';
import 'package:navify/ui/player_bar.dart';
import 'package:navify/ui/shell.dart';
import 'package:navify/ui/side_panel.dart';
import 'package:navify/ui/sidebar.dart';
import 'package:navify/ui/widgets/track_table.dart';

import '../support/fake_app.dart';

void main() {
  late FakeApp app;

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> start(
    WidgetTester tester, {
    Size size = const Size(1280, 800),
    bool signedIn = true,
    void Function(FakeApp app)? prepare,
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    app = FakeApp(signedIn: signedIn);
    addTearDown(app.deleteFiles);
    prepare?.call(app);
    await tester.pumpWidget(app.widget);
    await settle(tester);
  }

  /// Timers left by providers must run out before a test ends.
  Future<void> stop(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 6));
  }

  Future<void> shortcut(
    WidgetTester tester,
    LogicalKeyboardKey key, {
    LogicalKeyboardKey modifier = LogicalKeyboardKey.controlLeft,
  }) async {
    await tester.sendKeyDownEvent(modifier);
    await tester.sendKeyEvent(key);
    await tester.sendKeyUpEvent(modifier);
    await settle(tester);
  }

  Finder inTable(String text) =>
      find.descendant(of: find.byType(TrackRow), matching: find.text(text));

  Future<void> doubleTap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(finder);
    await settle(tester);
  }

  Future<void> openPlaylist(WidgetTester tester, String name) async {
    await tester.tap(
      find.descendant(of: find.byType(Sidebar), matching: find.text(name)),
    );
    await settle(tester);
  }

  testWidgets('shows library, page, queue and player side by side', (
    tester,
  ) async {
    await start(tester);
    final sidebar = tester.getRect(find.byType(Sidebar));
    final panel = tester.getRect(find.byType(SidePanelView));
    final bar = tester.getRect(find.byType(PlayerBar));
    expect(sidebar.width, 280);
    expect(panel.width, 320);
    expect(sidebar.right, lessThan(panel.left));
    expect(bar.top, greaterThanOrEqualTo(sidebar.bottom));
    expect(find.text('Recently added'), findsOneWidget);
    expect(find.text('Your playlists'), findsOneWidget);
    await stop(tester);
  });

  testWidgets('fits the smallest window, with the panel over the page', (
    tester,
  ) async {
    await start(tester, size: const Size(900, 600));
    await openPlaylist(tester, 'Mine');
    final page = tester.getRect(find.byType(TrackRow).first);
    final panel = tester.getRect(find.byType(SidePanelView));
    expect(page.right, greaterThan(panel.left));
    await tester.tap(find.byTooltip('Close'));
    await settle(tester);
    expect(find.byType(SidePanelView), findsNothing);
    expect(tester.takeException(), isNull);
    await stop(tester);
  });

  testWidgets('resizes and collapses the library, and remembers it', (
    tester,
  ) async {
    await start(tester);
    final edge = tester.getRect(find.byType(Sidebar)).centerRight;
    await tester.dragFrom(
      edge + const Offset(4, 0),
      const Offset(60, 0),
      kind: PointerDeviceKind.mouse,
    );
    await settle(tester);
    final width = tester.getSize(find.byType(Sidebar)).width;
    expect(width, greaterThan(320));
    await tester.tap(find.byTooltip('Collapse library'));
    await settle(tester);
    expect(tester.getSize(find.byType(Sidebar)).width, lessThan(80));
    await stop(tester);
  });

  testWidgets('the user sets the number of covers in a row', (tester) async {
    await start(tester);
    Future<void> view(String name) async {
      await tester.tap(find.byTooltip('View'));
      await settle(tester);
      await tester.tap(find.text(name));
      await settle(tester);
    }

    Future<void> widen(double by) async {
      await tester.dragFrom(
        tester.getRect(find.byType(Sidebar)).centerRight + const Offset(4, 0),
        Offset(by, 0),
        kind: PointerDeviceKind.mouse,
      );
      await settle(tester);
      expect(tester.takeException(), isNull);
    }

    int columns() =>
        (tester
                    .widget<GridView>(
                      find.descendant(
                        of: find.byType(Sidebar),
                        matching: find.byType(GridView),
                      ),
                    )
                    .gridDelegate
                as SliverGridDelegateWithFixedCrossAxisCount)
            .crossAxisCount;
    Settings saved() => Settings.fromJson(
      ProviderScope.containerOf(tester.element(find.byType(Shell)))
          .read(settingsProvider)
          .toJson(),
      defaultCacheMegabytes: 500,
    );

    await view('2 covers in a row');
    expect(columns(), 2);
    await widen(400);
    expect(tester.getSize(find.byType(Sidebar)).width, 420);
    expect(columns(), 2);
    await view('4 covers in a row');
    expect(columns(), 4);
    await widen(-400);
    expect(tester.getSize(find.byType(Sidebar)).width, 220);
    expect(columns(), 4);
    await view('List');
    expect(find.byType(GridView), findsNothing);
    await tester.pump(const Duration(seconds: 2));
    expect(saved().libraryGrid, isFalse);
    expect(saved().libraryColumns, 4);
    // Earlier versions kept no number.
    expect(
      Settings.fromJson({
        'libraryGrid': true,
      }, defaultCacheMegabytes: 500).libraryColumns,
      isNull,
    );
    await stop(tester);
  });

  testWidgets('a double click plays the list from that song', (tester) async {
    await start(tester);
    await openPlaylist(tester, 'Mine');
    await doubleTap(tester, inTable('Song 1'));
    final player = app.services.player;
    expect(player.current!.id, 's1');
    expect(player.upcoming.single.song.id, 's2');
    expect(player.source, 'Mine');
    expect(find.text('Next from: Mine'), findsOneWidget);
    await stop(tester);
  });

  testWidgets('selects with Shift and queues the selection', (tester) async {
    await start(tester);
    await openPlaylist(tester, 'Mine');
    await tester.tap(inTable('Song 0'));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.tap(inTable('Song 2'));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await settle(tester);
    await tester.tap(inTable('Song 1'), buttons: kSecondaryButton);
    await settle(tester);
    // Only makes sense for one song.
    expect(find.text('Go to album'), findsNothing);
    expect(find.text('Remove from this playlist'), findsOneWidget);
    await tester.tap(find.text('Add to queue'));
    await settle(tester);
    expect(
      [
        app.services.player.current!.id,
        ...app.services.player.manual.map((item) => item.song.id),
        ...app.services.player.upcoming.map((item) => item.song.id),
      ],
      ['s0', 's1', 's2'],
    );
    await stop(tester);
  });

  testWidgets('offers no changes to a smart playlist', (tester) async {
    await start(tester);
    expect(find.text('Smart · 3 songs'), findsOneWidget);
    await openPlaylist(tester, 'Clever');
    expect(find.text('Smart playlist'), findsWidgets);
    // The one of the playlist only offers another cover.
    await tester.tap(find.byTooltip('More').first);
    await settle(tester);
    expect(find.text('Edit cover'), findsOneWidget);
    expect(find.text('Rename'), findsNothing);
    expect(find.text('Delete'), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(tester);
    await tester.tap(inTable('Song 0'), buttons: kSecondaryButton);
    await settle(tester);
    expect(find.text('Add to playlist'), findsOneWidget);
    expect(find.text('Remove from this playlist'), findsNothing);
    await stop(tester);
  });

  testWidgets('does not touch a playlist that changed elsewhere', (
    tester,
  ) async {
    await start(tester);
    await openPlaylist(tester, 'Mine');
    (app.server.playlists.first['entry']! as List).removeAt(0);
    await tester.tap(inTable('Song 2'), buttons: kSecondaryButton);
    await settle(tester);
    await tester.tap(find.text('Remove from this playlist'));
    await settle(tester);
    expect(app.server.methods, isNot(contains('updatePlaylist')));
    expect(find.textContaining('changed on another device'), findsOneWidget);
    expect(inTable('Song 0'), findsNothing);
    await stop(tester);
  });

  testWidgets('dragging a song moves it in its playlist', (tester) async {
    await start(tester);
    await openPlaylist(tester, 'Mine');
    app.server.calls.clear();
    final drag = await tester.startGesture(
      tester.getCenter(inTable('Song 0')),
      kind: PointerDeviceKind.mouse,
    );
    await drag.moveBy(const Offset(0, 20));
    await tester.pump();
    await drag.moveTo(tester.getCenter(inTable('Song 2')));
    await tester.pump();
    await drag.up();
    await settle(tester);
    final change = app.server.calls.firstWhere((c) => c.$1 == 'createPlaylist');
    expect(change.$2['playlistId'], ['mine']);
    expect(change.$2['songId'], ['s1', 's2', 's0']);
    await stop(tester);
  });

  testWidgets('a song can be dropped on a playlist, but not a smart one', (
    tester,
  ) async {
    await start(tester);
    await openPlaylist(tester, 'Clever');
    Future<void> dropOn(String name) async {
      final target = find.descendant(
        of: find.byType(Sidebar),
        matching: find.text(name),
      );
      final drag = await tester.startGesture(
        tester.getCenter(inTable('Song 1')),
        kind: PointerDeviceKind.mouse,
      );
      await drag.moveBy(const Offset(0, 20));
      await tester.pump();
      await drag.moveTo(tester.getCenter(target));
      await tester.pump();
      await drag.up();
      await settle(tester);
    }

    await dropOn('Clever');
    expect(app.server.methods, isNot(contains('updatePlaylist')));
    await dropOn('Mine');
    final change = app.server.calls.firstWhere((c) => c.$1 == 'updatePlaylist');
    expect(change.$2['songIdToAdd'], ['s1']);
    await stop(tester);
  });

  testWidgets('the menu opens on press, without an animation', (tester) async {
    await start(tester);
    await openPlaylist(tester, 'Mine');
    final press = await tester.startGesture(
      tester.getCenter(inTable('Song 1')),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryButton,
    );
    await tester.pump();
    await tester.pump();
    expect(find.text('Play next').hitTestable(), findsOneWidget);
    await press.up();
    await settle(tester);
    expect(find.text('Play next'), findsOneWidget);
    await stop(tester);
  });

  testWidgets('playlists can be hidden and moved, and stay so', (tester) async {
    await start(tester);
    Finder row(String text) =>
        find.descendant(of: find.byType(Sidebar), matching: find.text(text));
    double top(String text) => tester.getTopLeft(row(text)).dy;
    expect(top('Liked Songs'), lessThan(top('Clever')));
    expect(top('Clever'), lessThan(top('Mine')));

    await tester.tap(find.byTooltip('Arrange playlists'));
    await settle(tester);
    await tester.tap(find.byTooltip('Hide "Liked Songs"'));
    await settle(tester);
    final drag = await tester.startGesture(
      tester.getCenter(row('Mine')),
      kind: PointerDeviceKind.mouse,
    );
    for (var i = 0; i < 10; i++) {
      await drag.moveBy(const Offset(0, -6));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await drag.up();
    await settle(tester);
    await tester.tap(find.byTooltip('Done'));
    await settle(tester);

    expect(row('Liked Songs'), findsNothing);
    expect(top('Mine'), lessThan(top('Clever')));
    final container = ProviderScope.containerOf(
      tester.element(find.byType(Shell)),
    );
    final json = container.read(settingsProvider).toJson();
    final again = Settings.fromJson(json, defaultCacheMegabytes: 500);
    expect(again.hiddenPlaylists, {'liked'});
    expect(again.playlistOrder, ['liked', 'mine', 'smart']);
    await stop(tester);
  });

  testWidgets('with a tray, closing the window can keep the app', (
    tester,
  ) async {
    await start(tester);
    await shortcut(tester, LogicalKeyboardKey.comma);
    expect(find.text('When the window is closed'), findsNothing);
    app.platform.hasTray = true;
    await shortcut(tester, LogicalKeyboardKey.keyK);
    await shortcut(tester, LogicalKeyboardKey.comma);
    expect(app.platform.closeToTray, isFalse);
    await tester.tap(find.text('Quit'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Keep in the tray').last);
    await tester.pumpAndSettle();
    expect(app.platform.closeToTray, isTrue);
    await stop(tester);
  });

  testWidgets('a playlist is downloaded and plays without the server', (
    tester,
  ) async {
    // Files need real time.
    Future<void> work() async {
      for (var i = 0; i < 15; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump(const Duration(milliseconds: 20));
      }
    }

    await start(tester);
    await openPlaylist(tester, 'Mine');
    await tester.tap(find.byTooltip('Download'));
    await work();
    expect(app.services.downloads.readyCount, 3);
    expect(find.byTooltip('Downloaded. Press to remove'), findsOneWidget);
    expect(find.text('Downloaded'), findsOneWidget);

    app.server.down = true;
    await shortcut(tester, LogicalKeyboardKey.keyR);
    await work();
    expect(find.text('Offline'), findsOneWidget);
    expect(inTable('Song 1'), findsOneWidget);
    // Only what is here. The other playlist is not.
    expect(find.text('Clever'), findsNothing);
    await tester.tap(find.byTooltip('Play').first);
    await settle(tester);
    expect(app.engine.track.url.scheme, 'file');

    app.server.down = false;
    await tester.pump(const Duration(seconds: 5));
    await work();
    expect(find.text('Offline'), findsNothing);
    expect(find.text('Clever'), findsOneWidget);

    await tester.tap(find.byTooltip('Downloaded. Press to remove'));
    await settle(tester);
    await tester.tap(find.text('Remove'));
    await work();
    expect(app.services.downloads.totalCount, 0);
    expect(find.text('Downloaded'), findsNothing);
    await stop(tester);
  });

  testWidgets('the accent can be changed', (tester) async {
    await start(tester);
    await shortcut(tester, LogicalKeyboardKey.comma);
    Color accent() =>
        Theme.of(tester.element(find.byType(Shell))).colorScheme.primary;
    expect(accent(), const Color(0xFFFF8F6B));
    await tester.tap(find.byTooltip('Sky'));
    await settle(tester);
    expect(accent(), const Color(0xFF7CC4FF));
    await stop(tester);
  });

  testWidgets('a cover is made and sent to the server', (tester) async {
    await start(tester);
    await tester.tap(
      find.descendant(of: find.byType(Sidebar), matching: find.text('Mine')),
      buttons: kSecondaryButton,
    );
    await settle(tester);
    await tester.tap(find.text('Edit cover'));
    await settle(tester);
    expect(find.widgetWithText(TextField, 'Mine'), findsOneWidget);
    await tester.tap(find.text('Waves'));
    await tester.tap(find.text('Surprise me'));
    await tester.pump();
    // Drawing the picture takes real time.
    await tester.tap(find.text('Save'));
    for (var i = 0; i < 40 && app.server.native.isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
    }
    await settle(tester);
    final request = app.server.native.single;
    expect(request.url.path, '/api/playlist/mine/image');
    expect(request.bodyBytes.length, greaterThan(5000));
    expect(find.text('Edit cover'), findsNothing);
    await stop(tester);
  });

  testWidgets('asks before deleting a playlist', (tester) async {
    await start(tester);
    await tester.tap(
      find.descendant(of: find.byType(Sidebar), matching: find.text('Mine')),
      buttons: kSecondaryButton,
    );
    await settle(tester);
    await tester.tap(find.text('Delete'));
    await settle(tester);
    expect(find.text('Delete playlist?'), findsOneWidget);
    expect(app.server.methods, isNot(contains('deletePlaylist')));
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await settle(tester);
    expect(app.server.methods, contains('deletePlaylist'));
    await stop(tester);
  });

  testWidgets('searches once the user stops typing', (tester) async {
    await start(tester);
    await shortcut(tester, LogicalKeyboardKey.keyK);
    expect(app.platform.typing, isTrue);
    final field = find.byType(TextField);
    await tester.enterText(field, 's');
    await settle(tester);
    expect(app.server.methods, isNot(contains('search3')));
    await tester.enterText(field, 'so');
    await tester.pump(const Duration(milliseconds: 100));
    await tester.enterText(field, 'son');
    await settle(tester);
    expect(app.server.methods.where((m) => m == 'search3'), hasLength(1));
    expect(find.text('Top result'), findsOneWidget);
    expect(inTable('Song 0'), findsOneWidget);
    await stop(tester);
  });

  testWidgets('a click puts the cursor into the search field', (tester) async {
    await start(tester);
    await tester.tap(find.byType(TextField), kind: PointerDeviceKind.mouse);
    await settle(tester);
    expect(app.platform.typing, isTrue);
    await stop(tester);
  });

  testWidgets('Space plays and pauses, but not while typing', (tester) async {
    await start(tester);
    await openPlaylist(tester, 'Mine');
    await doubleTap(tester, inTable('Song 0'));
    final player = app.services.player;
    app.engine.playingSink.add(true);
    await settle(tester);
    expect(player.isPlaying, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    app.engine.playingSink.add(false);
    await settle(tester);
    expect(player.isPlaying, isFalse);

    await shortcut(tester, LogicalKeyboardKey.keyK);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await settle(tester);
    expect(player.isPlaying, isFalse);
    // Neither do the arrows skip songs there.
    await shortcut(tester, LogicalKeyboardKey.arrowRight);
    expect(player.current!.id, 's0');
    await stop(tester);
  });

  testWidgets('shortcuts change songs, volume and likes', (tester) async {
    await start(tester);
    await openPlaylist(tester, 'Mine');
    await doubleTap(tester, inTable('Song 0'));
    await shortcut(tester, LogicalKeyboardKey.arrowRight);
    final player = app.services.player;
    expect(player.current!.id, 's1');
    await shortcut(tester, LogicalKeyboardKey.arrowDown);
    expect(player.volume, closeTo(0.95, 0.001));
    await shortcut(tester, LogicalKeyboardKey.keyL);
    expect(app.server.methods, contains('star'));
    expect(find.byTooltip('Unlike'), findsWidgets);
    await stop(tester);
  });

  testWidgets('a like is taken back when the server cannot be reached', (
    tester,
  ) async {
    await start(tester);
    await openPlaylist(tester, 'Mine');
    await doubleTap(tester, inTable('Song 0'));
    app.server.down = true;
    await shortcut(tester, LogicalKeyboardKey.keyL);
    expect(find.byTooltip('Unlike'), findsNothing);
    expect(find.text('Offline'), findsOneWidget);
    // It finds the way back by itself.
    app.server.down = false;
    await tester.pump(const Duration(seconds: 2));
    await settle(tester);
    expect(find.text('Offline'), findsNothing);
    await stop(tester);
  });

  testWidgets('goes back and forward', (tester) async {
    await start(tester);
    await openPlaylist(tester, 'Mine');
    await openPlaylist(tester, 'Liked Songs');
    expect(find.text('Songs you like will appear here'), findsOneWidget);
    await tester.tap(find.byTooltip('Back'));
    await settle(tester);
    expect(inTable('Song 0'), findsOneWidget);
    await tester.tap(find.byTooltip('Forward'));
    await settle(tester);
    expect(find.text('Songs you like will appear here'), findsOneWidget);
    await stop(tester);
  });

  testWidgets('repeat and shuffle buttons say what they do', (tester) async {
    await start(tester);
    final player = app.services.player;
    await tester.tap(find.byTooltip('Repeat all'));
    await settle(tester);
    expect(player.repeat, queue.RepeatMode.all);
    await tester.tap(find.byTooltip('Repeat one'));
    await settle(tester);
    expect(find.byTooltip('Turn repeat off'), findsOneWidget);
    await stop(tester);
  });

  group('signing in', () {
    Future<void> fill(WidgetTester tester, String url, String password) async {
      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), url);
      await tester.enterText(fields.at(1), 'me');
      await tester.enterText(fields.at(2), password);
      await tester.pump();
    }

    testWidgets('warns about http and remembers the user', (tester) async {
      await start(tester, signedIn: false);
      await fill(tester, 'http://music.example.com', 'secret');
      expect(find.textContaining('not encrypted'), findsOneWidget);
      await tester.tap(find.text('Connect'));
      await settle(tester);
      expect(find.byType(Shell), findsOneWidget);
      expect(app.platform.values, hasLength(1));
      await stop(tester);
    });

    testWidgets('tells a wrong password from a lost network', (tester) async {
      await start(tester, signedIn: false);
      await fill(tester, 'music.example.com', 'wrong');
      expect(find.textContaining('not encrypted'), findsNothing);
      await tester.tap(find.text('Connect'));
      await settle(tester);
      expect(find.text('Wrong username or password.'), findsOneWidget);
      expect(find.text('Connect'), findsOneWidget);
      app.server.down = true;
      await tester.tap(find.text('Connect'));
      await settle(tester);
      expect(find.textContaining('Cannot reach the server'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
      expect(app.platform.values, isEmpty);
      await stop(tester);
    });

    testWidgets('says when the password cannot be saved', (tester) async {
      await start(
        tester,
        signedIn: false,
        prepare: (app) => app.platform.locked = true,
      );
      await fill(tester, 'https://music.example.com', 'secret');
      await tester.tap(find.text('Connect'));
      await settle(tester);
      expect(find.byType(Shell), findsOneWidget);
      expect(find.textContaining('sign in again next time'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('a changed password leads back, after one try', (tester) async {
      await start(tester, prepare: (app) => app.server.password = 'new');
      expect(find.byType(LoginScreen), findsOneWidget);
      expect(find.text('Wrong username or password.'), findsOneWidget);
      expect(app.server.calls.length, lessThanOrEqualTo(2));
      await stop(tester);
    });
  });
}
