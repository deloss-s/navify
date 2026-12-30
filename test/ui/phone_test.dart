import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navify/ui/phone/compact_shell.dart';
import 'package:navify/ui/phone/mini_player.dart';
import 'package:navify/ui/phone/player_page.dart';
import 'package:navify/ui/side_panel.dart';
import 'package:navify/ui/sidebar.dart';
import 'package:navify/ui/top_bar.dart';
import 'package:navify/ui/widgets/cover.dart';
import 'package:navify/ui/widgets/track_table.dart';

import '../support/fake_app.dart';

/// The screens of a foldable phone: a short outer one of 10:16 and an inner
/// one of 4:3.
const outer = Size(413, 662);
const inner = Size(864, 648);
const innerUpright = Size(648, 864);

void main() {
  late FakeApp app;

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> resize(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    await settle(tester);
    expect(tester.takeException(), isNull);
  }

  Future<void> start(
    WidgetTester tester,
    Size size, {
    bool signedIn = true,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    app = FakeApp(signedIn: signedIn, touch: true);
    addTearDown(() => app.root.deleteSync(recursive: true));
    await tester.pumpWidget(app.widget);
    await settle(tester);
    expect(tester.takeException(), isNull);
  }

  /// Timers left by providers must run out before a test ends.
  Future<void> stop(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 6));
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await settle(tester);
    expect(tester.takeException(), isNull);
  }

  /// The gesture or the button of the system. Returns whether the app had
  /// something to go back to.
  Future<bool> back(WidgetTester tester) async {
    final left = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        left.add(call.method);
        return null;
      },
    );
    await tester.binding.handlePopRoute();
    await settle(tester);
    return !left.contains('SystemNavigator.pop');
  }

  Finder song(String title) =>
      find.descendant(of: find.byType(TrackRow), matching: find.text(title));

  Future<void> openMine(WidgetTester tester) async {
    if (find.byType(CompactShell).evaluate().isNotEmpty) {
      await tap(tester, find.text('Library'));
    }
    await tap(
      tester,
      find.descendant(of: find.byType(Sidebar), matching: find.text('Mine')),
    );
  }

  testWidgets('the outer screen has tabs, the inner one has panes', (
    tester,
  ) async {
    await start(tester, outer);
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byType(TopBar), findsNothing);
    await openMine(tester);

    await resize(tester, inner);
    expect(find.byType(NavigationBar), findsNothing);
    expect(find.byType(TopBar), findsOneWidget);
    expect(find.byType(Sidebar), findsOneWidget);
    // The same page is still there, without a queue over it.
    expect(song('Song 0'), findsOneWidget);
    expect(find.byType(SidePanelView), findsNothing);

    await resize(tester, innerUpright);
    expect(song('Song 0'), findsOneWidget);
    await resize(tester, outer);
    expect(song('Song 0'), findsOneWidget);
    await stop(tester);
  });

  testWidgets('one tap plays, and the player survives folding', (tester) async {
    await start(tester, outer);
    expect(find.text('Next'), findsNothing);
    await openMine(tester);
    await tap(tester, song('Song 1'));
    expect(app.services.player.current?.title, 'Song 1');
    expect(app.services.player.isPlaying, isTrue);

    await tap(
      tester,
      find.descendant(
        of: find.byType(MiniPlayer),
        matching: find.text('Song 1'),
      ),
    );
    expect(find.byType(PlayerPage), findsOneWidget);
    expect(find.byType(QueueView), findsNothing);
    await tap(tester, find.byTooltip('Queue'));
    expect(find.byType(QueueView), findsOneWidget);
    await tap(tester, find.byTooltip('Queue'));

    // There is room for both now.
    await resize(tester, inner);
    expect(find.byType(PlayerPage), findsOneWidget);
    expect(find.byType(QueueView), findsOneWidget);
    await resize(tester, innerUpright);
    await resize(tester, Size(outer.height, outer.width));
    await resize(tester, outer);

    // Back closes the player, then the page, then goes home, then leaves.
    expect(await back(tester), isTrue);
    expect(find.byType(PlayerPage), findsNothing);
    expect(song('Song 0'), findsOneWidget);
    expect(await back(tester), isTrue);
    expect(song('Song 0'), findsNothing);
    expect(await back(tester), isTrue);
    expect(find.text('Your playlists'), findsOneWidget);
    expect(await back(tester), isFalse);
    await stop(tester);
  });

  testWidgets('half folded on a table, the controls are on the lower half', (
    tester,
  ) async {
    await start(tester, innerUpright);
    await openMine(tester);
    await tap(tester, song('Song 0'));
    await tap(tester, find.byType(MiniPlayer));
    tester.view.displayFeatures = const [
      DisplayFeature(
        bounds: Rect.fromLTWH(0, 432, 648, 0),
        type: DisplayFeatureType.fold,
        state: DisplayFeatureState.postureHalfOpened,
      ),
    ];
    await settle(tester);
    expect(tester.takeException(), isNull);
    final page = find.byType(PlayerPage);
    Finder within(Finder finder) => find.descendant(of: page, matching: finder);
    expect(
      tester.getRect(within(find.byType(Cover))).bottom,
      lessThanOrEqualTo(432),
    );
    expect(
      tester.getRect(within(find.text('Song 0'))).top,
      greaterThanOrEqualTo(432),
    );
    await stop(tester);
  });

  testWidgets('holding a song opens its menu from below', (tester) async {
    await start(tester, outer);
    await openMine(tester);
    await tester.longPress(song('Song 2'));
    await settle(tester);
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(app.services.player.current, isNull);
    await tap(tester, find.text('Go to album'));
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.text('Album'), findsWidgets);
    expect(find.byTooltip('Back'), findsOneWidget);
    await stop(tester);
  });

  testWidgets('a menu in the player leads to the page under it', (
    tester,
  ) async {
    await start(tester, outer);
    await openMine(tester);
    await tap(tester, song('Song 0'));
    await tap(tester, find.byType(MiniPlayer));
    await tap(
      tester,
      find.descendant(
        of: find.byType(PlayerPage),
        matching: find.byTooltip('More'),
      ),
    );
    await tap(tester, find.text('Go to album'));
    expect(find.byType(PlayerPage), findsNothing);
    expect(find.text('1999'), findsOneWidget);
    await stop(tester);
  });

  testWidgets('songs of a playlist are moved by their handles', (tester) async {
    await start(tester, outer);
    await openMine(tester);
    await tap(tester, find.byTooltip('More').first);
    await tap(tester, find.text('Arrange songs'));
    app.server.calls.clear();
    final drag = await tester.startGesture(
      tester.getCenter(find.byIcon(Icons.drag_handle_rounded).first),
    );
    await tester.pump(const Duration(milliseconds: 50));
    for (var i = 0; i < 8; i++) {
      await drag.moveBy(const Offset(0, 10));
      await tester.pump(const Duration(milliseconds: 20));
    }
    await drag.up();
    await settle(tester);
    expect(tester.takeException(), isNull);
    final saved = app.server.calls.firstWhere(
      (call) => call.$1 == 'createPlaylist',
    );
    expect(saved.$2['songId'], ['s1', 's0', 's2']);
    await stop(tester);
  });

  testWidgets('every screen fits a small phone with large text', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    const small = Size(330, 580);
    await start(tester, small);
    await openMine(tester);
    await tap(tester, song('Song 0'));
    await tap(tester, find.byType(MiniPlayer));
    await tap(tester, find.byTooltip('Close the player'));
    await tap(tester, find.byTooltip('More').first);
    await tap(tester, find.text('Edit cover'));
    await tap(tester, find.text('Cancel'));
    await tap(tester, find.text('Search'));
    await tester.enterText(find.byType(TextField), 'song');
    await settle(tester);
    expect(song('Song 1'), findsOneWidget);
    await tap(tester, find.text('Home'));
    await tap(tester, find.byType(UserButton));
    await tap(tester, find.text('Settings'));
    expect(find.text('Quality on mobile data'), findsOneWidget);
    await tester.drag(
      find.byType(SingleChildScrollView).last,
      const Offset(0, -900),
    );
    await settle(tester);
    expect(tester.takeException(), isNull);
    await stop(tester);
  });

  testWidgets('signing in fits above the keyboard', (tester) async {
    await start(tester, outer, signedIn: false);
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await settle(tester);
    expect(tester.takeException(), isNull);
    expect(find.text('Connect'), findsOneWidget);
    await stop(tester);
  });

  testWidgets('mobile data has its own quality and stops downloads', (
    tester,
  ) async {
    await start(tester, outer);
    app.platform.mobileData.value = true;
    await openMine(tester);
    await tap(tester, find.byTooltip('Download'));
    expect(find.text('The download will start on Wi-Fi'), findsOneWidget);
    expect(app.server.methods, isNot(contains('download')));
    expect(app.services.downloads.readyCount, 0);

    app.platform.mobileData.value = false;
    for (var i = 0; i < 15; i++) {
      // Files need real time.
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(app.services.downloads.readyCount, 3);
    await stop(tester);
  });

  testWidgets('the system knows when music plays', (tester) async {
    await start(tester, outer);
    await openMine(tester);
    await tap(tester, song('Song 0'));
    expect(app.platform.work.last, (true, null));
    await tap(tester, find.byTooltip('Pause'));
    expect(app.platform.work.last, (false, null));
    await stop(tester);
  });
}
