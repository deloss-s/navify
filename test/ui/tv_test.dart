import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navify/state/ui_state.dart';
import 'package:navify/ui/app.dart';
import 'package:navify/ui/pages/home_page.dart';
import 'package:navify/ui/pages/search_page.dart';
import 'package:navify/ui/pages/settings_page.dart';
import 'package:navify/ui/tv/tv_library.dart';
import 'package:navify/ui/tv/tv_player.dart';
import 'package:navify/ui/tv/tv_shell.dart';
import 'package:navify/ui/tv/tv_song_row.dart';
import 'package:navify/ui/widgets/common.dart';
import 'package:navify/ui/widgets/media_card.dart';

import '../support/fake_app.dart';

const up = LogicalKeyboardKey.arrowUp;
const down = LogicalKeyboardKey.arrowDown;
const left = LogicalKeyboardKey.arrowLeft;
const right = LogicalKeyboardKey.arrowRight;
const ok = LogicalKeyboardKey.select;

void main() {
  late FakeApp app;

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(tester.takeException(), isNull);
  }

  Future<void> start(WidgetTester tester, {bool signedIn = true}) async {
    tester.view.devicePixelRatio = 2;
    tester.view.physicalSize = const Size(1920, 1080);
    addTearDown(tester.view.reset);
    final strategy = FocusManager.instance.highlightStrategy;
    addTearDown(() => FocusManager.instance.highlightStrategy = strategy);
    app = FakeApp(signedIn: signedIn, tv: true);
    addTearDown(app.deleteFiles);
    await tester.pumpWidget(app.widget);
    await settle(tester);
  }

  /// Timers left by providers must run out before a test ends.
  Future<void> stop(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 6));
  }

  Future<void> press(
    WidgetTester tester,
    LogicalKeyboardKey key, [
    int times = 1,
  ]) async {
    for (var i = 0; i < times; i++) {
      await tester.sendKeyEvent(key);
      await settle(tester);
    }
  }

  Future<void> hold(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyDownEvent(key);
    for (var i = 0; i < 6; i++) {
      await tester.sendKeyRepeatEvent(key);
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.sendKeyUpEvent(key);
    await settle(tester);
  }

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

  T? focused<T extends Widget>() =>
      primaryFocus?.context?.findAncestorWidgetOfExactType<T>();

  ProviderContainer container(WidgetTester tester) =>
      ProviderScope.containerOf(tester.element(find.byType(NavifyApp)));

  Future<void> open(WidgetTester tester, AppPage page) async {
    container(tester).read(historyProvider.notifier).open(page);
    await settle(tester);
  }

  testWidgets('something is in focus from the start', (tester) async {
    await start(tester);
    expect(find.byType(TvShell), findsOneWidget);
    expect(find.byType(HomeView), findsOneWidget);
    expect(focused<MediaCard>()?.title, 'Album');
    await stop(tester);
  });

  testWidgets('the menu opens at the left edge and leads to every page', (
    tester,
  ) async {
    await start(tester);
    expect(find.text('Your Library'), findsNothing);
    await press(tester, left);
    expect(find.text('Your Library'), findsOneWidget);
    // It starts at the page that is open.
    await press(tester, down);
    await press(tester, ok);
    expect(find.byType(TvLibraryView), findsOneWidget);
    expect(focused<TvLibraryView>(), isNotNull);

    await press(tester, left);
    await press(tester, down);
    await press(tester, ok);
    expect(find.byType(SettingsView), findsOneWidget);
    expect(focused<SettingsView>(), isNotNull);

    await press(tester, left, 3);
    await press(tester, up, 3);
    await press(tester, ok);
    expect(find.byType(SearchView), findsOneWidget);

    expect(await back(tester), isTrue);
    expect(find.byType(HomeView), findsOneWidget);
    // The way down from Home earlier does not matter any more.
    await press(tester, left);
    await press(tester, up);
    await press(tester, ok);
    expect(find.byType(SearchView), findsOneWidget);
    expect(await back(tester), isTrue);
    expect(await back(tester), isFalse);
    await stop(tester);
  });

  testWidgets('right leaves the menu for the same place', (tester) async {
    await start(tester);
    await press(tester, down);
    final place = primaryFocus;
    await press(tester, left);
    expect(primaryFocus, isNot(place));
    await press(tester, right);
    expect(primaryFocus, place);
    await stop(tester);
  });

  testWidgets('OK plays a song and shows the player, back returns to it', (
    tester,
  ) async {
    await start(tester);
    await open(tester, const AlbumPage('al'));
    // The page starts at its play button.
    expect(focused<PlayCircle>(), isNotNull);
    await press(tester, down, 2);
    expect(focused<TvSongRow>()?.song.title, 'Song 1');
    await press(tester, ok);
    expect(app.services.player.current?.title, 'Song 1');
    expect(find.byType(TvPlayer), findsOneWidget);
    expect(focused<PlayCircle>(), isNotNull);

    expect(await back(tester), isTrue);
    expect(find.byType(TvPlayer), findsNothing);
    expect(focused<TvSongRow>()?.song.title, 'Song 1');
    await stop(tester);
  });

  testWidgets('holding OK opens the menu of a song without choosing from it', (
    tester,
  ) async {
    await start(tester);
    await open(tester, const AlbumPage('al'));
    await press(tester, down);
    await hold(tester, ok);
    expect(find.text('Play next'), findsOneWidget);
    expect(app.services.player.current, isNull);

    await press(tester, down);
    await press(tester, ok);
    expect(find.text('Play next'), findsNothing);
    expect(app.services.player.current?.title, 'Song 0');
    await stop(tester);
  });

  testWidgets('going back finds the card that was opened', (tester) async {
    await start(tester);
    await open(tester, const LibraryPage());
    await press(tester, down);
    await press(tester, right, 2);
    expect(focused<MediaCard>()?.title, 'Mine');
    await press(tester, ok);
    expect(find.byType(TvSongRow), findsWidgets);
    await back(tester);
    expect(focused<MediaCard>()?.title, 'Mine');
    await stop(tester);
  });

  testWidgets('holding OK on a card plays it', (tester) async {
    await start(tester);
    await hold(tester, ok);
    expect(app.services.player.current?.title, 'Song 0');
    expect(find.byType(TvPlayer), findsOneWidget);
    await stop(tester);
  });

  testWidgets('left and right on the bar seek once the user stops', (
    tester,
  ) async {
    await start(tester);
    await hold(tester, ok);
    await press(tester, up);
    expect(focused<TvSeekBar>(), isNotNull);
    await tester.sendKeyEvent(right);
    await tester.sendKeyEvent(right);
    await tester.sendKeyEvent(right);
    await tester.sendKeyEvent(left);
    await tester.pump();
    expect(find.text('0:20'), findsOneWidget);
    expect(app.services.player.position.value, Duration.zero);
    await settle(tester);
    expect(app.services.player.position.value, const Duration(seconds: 20));
    await stop(tester);
  });

  testWidgets('the queue opens in focus, and back closes it first', (
    tester,
  ) async {
    await start(tester);
    await hold(tester, ok);
    // Next, repeat, lyrics, queue.
    await press(tester, right, 4);
    await press(tester, ok);
    expect(focused<TvSongRow>()?.song.title, 'Song 0');
    await press(tester, down);
    await hold(tester, ok);
    await tester.tap(find.text('Remove from queue'));
    await settle(tester);
    expect(app.services.player.upcoming.single.song.title, 'Song 2');
    expect(focused<TvSongRow>(), isNotNull);

    await back(tester);
    expect(find.byType(TvSongRow), findsNothing);
    expect(find.byType(TvPlayer), findsOneWidget);
    await back(tester);
    expect(find.byType(TvPlayer), findsNothing);
    await stop(tester);
  });

  testWidgets('lyrics without times scroll with the arrows', (tester) async {
    await start(tester);
    app.server.lyrics = [for (var i = 0; i < 40; i++) 'Line $i'];
    await hold(tester, ok);
    await press(tester, right, 3);
    await press(tester, ok);
    final top = tester.getTopLeft(find.text('Line 0')).dy;
    await press(tester, down, 2);
    expect(tester.getTopLeft(find.text('Line 0')).dy, lessThan(top - 200));
    // Left, and past the end, the buttons are in reach again.
    await press(tester, left);
    expect(focused<IconButton>()?.tooltip, 'Lyrics');
    await press(tester, ok);
    expect(find.text('Line 0'), findsNothing);
    await stop(tester);
  });

  testWidgets('the buttons of the remote control work everywhere', (
    tester,
  ) async {
    await start(tester);
    await hold(tester, ok);
    await back(tester);
    final player = app.services.player;
    expect(player.isPlaying, isTrue);
    await press(tester, LogicalKeyboardKey.mediaPlayPause);
    expect(player.isPlaying, isFalse);
    await press(tester, LogicalKeyboardKey.mediaPlay);
    expect(player.isPlaying, isTrue);
    await press(tester, LogicalKeyboardKey.mediaTrackNext);
    expect(player.current?.title, 'Song 1');
    await press(tester, LogicalKeyboardKey.mediaFastForward);
    expect(player.position.value, const Duration(seconds: 10));
    await stop(tester);
  });

  testWidgets('the search field lets the focus go', (tester) async {
    await start(tester);
    await open(tester, const SearchPage());
    expect(tester.testTextInput.isVisible, isFalse);
    await press(tester, ok);
    expect(tester.testTextInput.isVisible, isTrue);
    await tester.enterText(find.byType(TextField), 'song');
    await settle(tester);
    expect(find.byType(TvSongRow), findsNWidgets(3));
    // Without the keyboard, as after the back button.
    await press(tester, down);
    expect(focused<TextField>(), isNull);
    await press(tester, up, 3);
    await press(tester, left);
    expect(find.text('Your Library'), findsOneWidget);
    await press(tester, right);
    // The best match has a play button inside.
    await press(tester, down);
    await press(tester, right);
    expect(focused<PlayCircle>(), isNotNull);
    await stop(tester);
  });

  testWidgets('the sign-in form can be walked through', (tester) async {
    await start(tester, signedIn: false);
    final fields = find.byType(TextField);
    bool inField(int index) => tester
        .widget<EditableText>(
          find.descendant(
            of: fields.at(index),
            matching: find.byType(EditableText),
          ),
        )
        .focusNode
        .hasFocus;
    expect(inField(0), isTrue);
    await press(tester, down);
    expect(inField(1), isTrue);
    await press(tester, down);
    expect(inField(2), isTrue);
    // The keyboard of a TV covers everything from 300 on.
    expect(tester.getRect(fields.at(2)).bottom, lessThan(290));
    await press(tester, down);
    expect(focused<FilledButton>(), isNotNull);
    await press(tester, up);
    expect(inField(2), isTrue);
    await press(tester, up);
    expect(inField(1), isTrue);
    expect(tester.getRect(fields.at(1)).bottom, lessThan(290));
    await stop(tester);
  });

  testWidgets('an empty page does not trap the focus', (tester) async {
    await start(tester);
    await open(tester, const GenrePage('None'));
    await press(tester, left);
    expect(find.text('Your Library'), findsOneWidget);
    await stop(tester);
  });

  testWidgets('a TV has its own words and no settings of phones', (
    tester,
  ) async {
    await start(tester);
    await open(tester, const SettingsPage());
    expect(find.text('Covers on this TV'), findsOneWidget);
    expect(find.text('Quality on mobile data'), findsNothing);
    // From the lowest button the way left is to the menu, not to the colors.
    await press(tester, down, 12);
    expect(focused<OutlinedButton>(), isNotNull);
    await press(tester, left, 2);
    expect(find.text('Your Library'), findsOneWidget);
    await press(tester, right);
    await open(tester, const LikedPage());
    expect(find.text('Hold OK on a song and choose Like.'), findsOneWidget);
    await stop(tester);
  });
}
