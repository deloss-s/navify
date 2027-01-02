import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navify/data/settings.dart';
import 'package:navify/state/ui_state.dart';
import 'package:navify/ui/app.dart';
import 'package:navify/ui/pages/home_page.dart';
import 'package:navify/ui/pages/search_page.dart';
import 'package:navify/ui/pages/settings_page.dart';
import 'package:navify/ui/player_bar.dart';
import 'package:navify/ui/tv/tv_arrange.dart';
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

  bool inMenu() => primaryFocus?.nearestScope?.debugLabel == 'Menu';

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

  testWidgets('the menu at the top leads to every page', (tester) async {
    await start(tester);
    // Open from the start.
    expect(find.text('Your Library'), findsOneWidget);
    final row = tester.getTopLeft(find.text('Your Library')).dy;
    expect(tester.getTopLeft(find.text('Settings')).dy, row);
    await press(tester, up);
    // It starts at the page that is open.
    await press(tester, right);
    await press(tester, ok);
    expect(find.byType(TvLibraryView), findsOneWidget);
    expect(focused<TvLibraryView>(), isNotNull);

    await press(tester, up);
    await press(tester, right);
    await press(tester, ok);
    expect(find.byType(SettingsView), findsOneWidget);
    expect(focused<SettingsView>(), isNotNull);

    await press(tester, up);
    await press(tester, left, 5);
    await press(tester, ok);
    expect(find.byType(SearchView), findsOneWidget);

    expect(await back(tester), isTrue);
    expect(find.byType(HomeView), findsOneWidget);
    expect(await back(tester), isFalse);
    await stop(tester);
  });

  testWidgets('down leaves the menu for the same place', (tester) async {
    await start(tester);
    final place = primaryFocus;
    await press(tester, up);
    expect(primaryFocus, isNot(place));
    await press(tester, down);
    expect(primaryFocus, place);
    // At the left edge there is nothing.
    await press(tester, left);
    expect(primaryFocus, place);
    await stop(tester);
  });

  testWidgets('playlists are moved and hidden with the arrows', (tester) async {
    await start(tester);
    await open(tester, const LibraryPage());
    List<String> cards() => [
      for (final card in tester.widgetList<MediaCard>(find.byType(MediaCard)))
        card.title,
    ];
    expect(cards(), ['Liked Songs', 'Clever', 'Mine']);
    await tester.tap(find.byTooltip('Arrange playlists'));
    await settle(tester);

    // Hide the first one.
    await press(tester, right);
    await press(tester, ok);
    expect(find.byTooltip('Show "Liked Songs"'), findsOneWidget);
    await press(tester, left);

    // Carry the last one up, past the top.
    await press(tester, down, 2);
    await press(tester, ok);
    await press(tester, up, 4);
    Settings settings() => container(tester).read(settingsProvider);
    expect(settings().playlistOrder, ['mine', 'liked', 'smart']);
    // Back puts it down, and only then leaves.
    await back(tester);
    expect(find.byType(TvArrange), findsOneWidget);
    await press(tester, down);
    expect(settings().playlistOrder, ['mine', 'liked', 'smart']);
    await back(tester);
    expect(find.byType(TvArrange), findsNothing);
    expect(cards(), ['Mine', 'Clever']);
    expect(settings().hiddenPlaylists, {'liked'});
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
    // The last one in its row. The buttons above are not meant.
    await press(tester, right);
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

  testWidgets('the queue is next to the player', (tester) async {
    await start(tester);
    await hold(tester, ok);
    expect(find.byType(TvSongRow), findsNWidgets(3));
    expect(
      tester.getTopLeft(find.byType(TvSongRow).first).dx,
      greaterThan(tester.getTopRight(find.byType(TvSeekBar)).dx),
    );
    // Next, repeat, and over to the song that plays.
    await press(tester, right, 3);
    expect(focused<TvSongRow>()?.song.title, 'Song 0');
    await press(tester, down);
    await hold(tester, ok);
    await tester.tap(find.text('Remove from queue'));
    await settle(tester);
    expect(app.services.player.upcoming.single.song.title, 'Song 2');
    expect(focused<TvSongRow>(), isNotNull);

    // The song that was chosen is the first one now, and in focus.
    await press(tester, up, 2);
    await press(tester, down);
    await press(tester, ok);
    expect(app.services.player.current?.title, 'Song 2');
    expect(focused<TvSongRow>()?.song.title, 'Song 2');
    // Left leads to where the focus was.
    await press(tester, left);
    expect(focused<PlayerControls>(), isNotNull);

    await back(tester);
    expect(find.byType(TvPlayer), findsNothing);
    await stop(tester);
  });

  testWidgets('the queue can be hidden for good', (tester) async {
    await start(tester);
    await hold(tester, ok);
    Settings settings() => container(tester).read(settingsProvider);
    Future<void> toQueueButton() async {
      await press(tester, right, 6);
      if (focused<TvSongRow>() != null) {
        // From the right half back, and down to the lowest line.
        await press(tester, left);
        await press(tester, down);
      }
    }

    bool framed(String tooltip) {
      final material = tester.widget<Material>(
        find
            .descendant(
              of: find.ancestor(
                of: find.byTooltip(tooltip),
                matching: find.byType(IconButton),
              ),
              matching: find.byType(Material),
            )
            .first,
      );
      return (material.shape! as OutlinedBorder).side != BorderSide.none;
    }

    await toQueueButton();
    expect(framed('Hide the queue'), isTrue);
    expect(focused<IconButton>()?.tooltip, 'Hide the queue');
    await press(tester, ok);
    expect(find.byType(TvSongRow), findsNothing);
    // The focus stays, so that another press brings it back.
    expect(focused<IconButton>()?.tooltip, 'Show the queue');
    expect(framed('Show the queue'), isTrue);
    expect(
      Settings.fromJson(
        settings().toJson(),
        defaultCacheMegabytes: 500,
      ).tvQueue,
      isFalse,
    );
    // Right leads nowhere now.
    await press(tester, right);
    expect(focused<IconButton>()?.tooltip, 'Show the queue');

    await back(tester);
    await hold(tester, ok);
    expect(find.byType(TvPlayer), findsOneWidget);
    expect(find.byType(TvSongRow), findsNothing);
    expect(focused<PlayCircle>(), isNotNull);

    // Lyrics do not change the choice.
    app.server.lyrics = ['Line 0'];
    await tester.tap(find.byTooltip('Lyrics'));
    await settle(tester);
    expect(find.text('Line 0'), findsOneWidget);
    await tester.tap(find.byTooltip('Lyrics'));
    await settle(tester);
    expect(find.byType(TvSongRow), findsNothing);

    await tester.tap(find.byTooltip('Show the queue'));
    await settle(tester);
    expect(find.byType(TvSongRow), findsNWidgets(3));
    expect(settings().tvQueue, isTrue);
    await stop(tester);
  });

  testWidgets('the focus stays in the queue when the next song starts', (
    tester,
  ) async {
    await start(tester);
    await hold(tester, ok);
    await press(tester, right, 3);
    await press(tester, down);
    expect(focused<TvSongRow>()?.song.title, 'Song 1');
    await press(tester, LogicalKeyboardKey.mediaTrackNext);
    expect(focused<TvSongRow>(), isNotNull);
    await stop(tester);
  });

  testWidgets('lyrics without times scroll with the arrows', (tester) async {
    await start(tester);
    app.server.lyrics = [for (var i = 0; i < 40; i++) 'Line $i'];
    await hold(tester, ok);
    await press(tester, down);
    await press(tester, left, 2);
    expect(focused<IconButton>()?.tooltip, 'Lyrics');
    await press(tester, ok);
    final top = tester.getTopLeft(find.text('Line 0')).dy;
    await press(tester, down, 2);
    expect(tester.getTopLeft(find.text('Line 0')).dy, lessThan(top - 200));
    // Left, and past the end, the buttons are in reach again.
    await press(tester, left);
    expect(focused<IconButton>()?.tooltip, 'Lyrics');
    await press(tester, ok);
    expect(find.text('Line 0'), findsNothing);
    expect(find.byType(TvSongRow), findsWidgets);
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
    await press(tester, up, 5);
    expect(inMenu(), isTrue);
    await press(tester, down);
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
    await press(tester, up);
    expect(inMenu(), isTrue);
    await stop(tester);
  });

  testWidgets('a TV has its own words and no settings of phones', (
    tester,
  ) async {
    await start(tester);
    await open(tester, const SettingsPage());
    expect(find.text('Covers on this TV'), findsOneWidget);
    expect(find.text('Quality on mobile data'), findsNothing);
    // From the lowest button the way left is not to the colors above.
    await press(tester, down, 12);
    await press(tester, left, 2);
    expect(focused<OutlinedButton>(), isNotNull);
    await open(tester, const LikedPage());
    expect(find.text('Hold OK on a song and choose Like.'), findsOneWidget);
    await stop(tester);
  });
}
