<p align="center"><img src="docs/icon.png" width="128" alt=""></p>
<h1 align="center">Navify</h1>
<p align="center">A music player for your own <a href="https://www.navidrome.org">Navidrome</a> server.<br>It talks to that server and to nothing else.</p>

<p align="center"><img src="docs/screenshots/desktop.png" width="800" alt="The home page on a computer, with the library and the queue at the sides"></p>
<p align="center">
  <img src="docs/screenshots/phone-library.png" width="260" alt="The library on a phone">
  <img src="docs/screenshots/phone-player.png" width="260" alt="The player on a phone">
</p>
<p align="center">
  <img src="docs/screenshots/tv-home.png" width="395" alt="The home page on a TV">
  <img src="docs/screenshots/tv-player.png" width="395" alt="The player next to the queue on a TV">
</p>

It plays your albums, playlists and genres without gaps, keeps a queue you can rearrange, shows synced lyrics and reports listens back to Navidrome. It runs on macOS, Windows, Android phones, including foldable ones, and Android TV.

## Install on macOS

You need macOS 12 or newer on Apple Silicon.

1. Open `installers/Navify-<version>-arm64.dmg` and drag Navify to Applications. If there is no such file yet, see [Build for macOS](#build-for-macos).
2. Open Navify. A copy you downloaded is blocked at first, because the app is not signed with a paid certificate. Go to System Settings → Privacy & Security, scroll down and click **Open Anyway**. This is needed once per version.

## Install on Windows

You need Windows 10 or 11 on a 64-bit (x64) computer.

1. Open `Navify-<version>-Windows-setup.exe`. It installs for your account only and does not need an administrator.
2. SmartScreen warns about an unknown publisher, because the app is not signed with a paid certificate. Click **More info**, then **Run anyway**.

A newer version installs over the old one and keeps your sign-in, settings and downloads. If Navify is running, the installer closes it. When you remove the app, it asks whether to delete them too.

Closing the window quits Navify. To let the music go on, choose **Keep in the tray** in Settings.

## Install on Android

You need a phone with Android 8 or newer.

1. Copy `installers/Navify-<version>-Android.apk` to the phone and open it.
2. Android asks whether the app that opened the file may install unknown apps. Allow it, go back and install. Play Protect may warn that it does not know the developer: choose to install anyway.
3. On a Samsung phone, go to Settings → Battery → Background usage limits → **Never sleeping apps** and add Navify. Without it the system may stop music after a while with the screen off. The names differ a little between versions.

Updates install over the old version and keep everything, as long as they are signed with the same key. See [Build for Android](#build-for-android).

## Install on Android TV

You need Android TV or Google TV with Android 8 or newer. The file is the same as for phones, `Navify-<version>-Android.apk`, and works on 32-bit TVs too.

1. Copy the file to a USB stick and open it on the TV with a file manager.
2. The TV asks whether the file manager may install unknown apps. Allow it in the settings it opens, go back and install.
3. Navify is among the apps on the home screen. If it is not there, look in Settings → Apps.

From a computer in the same network it also works with `adb`, once USB or wireless debugging is on in the developer options of the TV:

```sh
adb connect <address of the TV>
adb install -r installers/Navify-<version>-Android.apk
```

## On a phone

- A tap plays a song. Hold it for the menu.
- A tap on the small player, or a swipe up, opens the large one. Back closes it.
- The outer screen of a foldable phone has tabs at the bottom. The inner one shows the library next to the page, and the queue next to the player when held sideways. Folding keeps the page and the music. Half folded on a table, the player moves its buttons to the lower half.
- **Arrange songs** in the menu of your playlist changes their order.
- Mobile data has its own quality in Settings. Downloads wait for Wi-Fi unless you allow them there.

## On a TV

Everything works with the arrows, OK and Back.

- The menu is at the top: search, home, library, settings and what is playing now. Up from the top of a page leads to it.
- OK on a song plays it and opens the player, with the queue next to it. Right leads into the queue, left back to the buttons. The queue button at the bottom hides it, and the song gets the whole screen. Navify remembers the choice. Hold OK for the menu of the song. On an album or a playlist, holding OK plays it at once.
- In the player, go up to the progress bar and press left or right to move by 10 seconds. Hold to go faster.
- Back closes the player and the music goes on. It also goes on behind other apps, where the play, pause and skip buttons of the remote keep working.
- The pencil in the library arranges playlists. Press OK on one, move it up or down, and press OK again. The eye on the right hides it.
- When typing, Back closes the keyboard, and then the arrows lead to the next field.

## Connect

Enter the address of your server, for example `https://music.example.com`, and your Navidrome username and password. The password is kept in the macOS Keychain, in the Windows Credential Manager, or on Android encrypted with a key from the Android Keystore.

- An `http://` address works, but then others in the same network can listen in. Navify warns about it. Type `http://` yourself: without it Navify uses HTTPS.
- After an update macOS may ask whether Navify can use its Keychain item. Choose **Always Allow**.
- A certificate from your own authority works once you add the authority to the Keychain and mark it as trusted, then restart Navify. On Windows, install it into **Trusted Root Certification Authorities**. On Android, install it as a CA certificate in the security settings.

## Shortcuts

On Windows, use Ctrl in place of ⌘.

| Keys | Action |
|---|---|
| Space or ⌘P | Play or pause |
| ⌘→ / ⌘← | Next / previous song |
| ⌘↑ / ⌘↓ | Volume |
| ⌘K | Search |
| ⌘L | Like the current song |
| ⌘R | Load everything again |
| ⌘, | Settings |

In lists, a double click plays from that song on, ⇧ and ⌘ select several, and a right click opens the menu. Songs can be dragged onto a playlist, or inside one to reorder it.

## Playlists

- The pencil above your playlists turns on arranging: drag them into your own order and hide those you do not need. Hidden ones can still be found with the search there. The server has no place for either, so both stay on this device.
- **Edit cover** in the menu of your playlist makes a cover from its name and simple shapes, and saves it on the server. **Remove cover** returns the one the server makes itself. This works with Navidrome 0.64.2; an older server may not support it.

The accent color is in Settings.

## Listen offline

The arrow on the page of a playlist, an album or Liked Songs downloads it to this device. Single songs and playlists have **Download** in their menus. Without the server Navify shows what is downloaded and plays it, and reports the listens once the server is back.

- Downloaded playlists and Liked Songs follow changes on the server while Navify is connected.
- The **View** button in the library switches between a list and a grid with 2, 3 or 4 covers in a row. Dragging the edge of the library changes their size, not their number.
- **Downloaded** in the library lists all songs on this device. Their quality and the space they take are in Settings.
- Signing out deletes the downloads.
- Lyrics and changes of playlists and likes need the server.

## Develop on macOS

You need a Mac with Apple Silicon and:

1. **Command Line Tools**. The full Xcode is not needed:

   ```sh
   xcode-select --install
   ```

2. **FVM**, which installs the Flutter version pinned in `.fvmrc`:

   ```sh
   brew install leoafarias/fvm/fvm
   ```

Then, in the project folder:

```sh
fvm install
fvm flutter pub get
scripts/build_macos.sh
open build/macos_clt/Navify.app
```

With the full Xcode installed, `fvm flutter run -d macos` should work too and adds hot reload. This has not been tried yet.

## Test

```sh
fvm flutter analyze
fvm flutter test
```

The tests play generated sound through the real audio engine, but silently, and need no server. Those in `test/integration` do, and are skipped unless you start the [test server](#test-server) and ask for them:

```sh
fvm flutter test --run-skipped test/integration
```

## Test server

Anything that changes data is tested here, never on your own server.

```sh
scripts/test_server.sh up
scripts/test_server.sh down
```

The first `up` downloads the official Navidrome (23 MB) into `test_server/`. Nothing is installed in the system. Each `up` starts from an empty database: it generates a few short tracks and a smart playlist, starts Navidrome at `http://localhost:14533` and waits until it has scanned them. Sign in as `admin` with the password `navify-test`. `down` stops the server and erases its database.

To measure start-up, the time to first sound and scrolling, build `tool/dev_main.dart` as described at its top.

## Build for macOS

```sh
scripts/build_macos.sh
```

The result is `installers/Navify-<version>-arm64.dmg`. It replaces installers of earlier versions.

The icon is drawn by `swift tool/make_icon.swift`.

## Build for Windows

This runs on the same Mac. Install the tools once:

```sh
brew install mingw-w64 makensis
```

Then build:

```sh
scripts/build_windows.sh
```

The result is `installers/Navify-<version>-Windows-setup.exe`.

`flutter build windows` itself runs on Windows only, so the script does its steps one by one. MinGW compiles the C++ part. Flutter's compiler of Dart code for Windows exists only as an `.exe`, and [Wine](https://github.com/Gcenx/macOS_Wine_builds) runs it. The first build downloads Wine and Flutter's files for Windows, about 330 MB, checks their SHA-256 and keeps them in `build/windows_tools/`. Nothing is installed in the system. Later builds take about 15 seconds.

After a change of the Flutter version, the script stops at a file it does not expect. Put the new SHA-256 sums into it.

## Build for Android

Android Studio is not needed. Install the tools once:

```sh
brew install openjdk@17
brew install --cask android-commandlinetools
```

Then build:

```sh
scripts/build_android.sh
```

The result is `installers/Navify-<version>-Android.apk`, one file for phones and TVs. It holds the 64-bit and the 32-bit version.

It is signed with `android/release.jks`, and `android/keystore.properties` holds the password. Neither is in git. The very first time there is no key, and this makes one:

```sh
scripts/build_android.sh --new-key
```

**Keep a copy of both files in a safe place.** Without them no update can be installed over the old version: Navify would have to be removed first, together with its downloads and settings.

## Release

1. Raise `version` in `pubspec.yaml`, including the number after `+`. Android refuses an update without that.
2. Run the tests and commit.
3. `ci-cd-exec/build.sh` builds all three files into `installers/` (or one: `ci-cd-exec/build.sh windows`). It installs the tools that are missing, **deletes the old build first**, builds a new one from `main` and cleans up after itself. Downloaded packages and compiled libraries stay for the next build.
4. `ci-cd-exec/push.sh`, or `ci-cd-exec/push.sh "Notes"`, pushes `main` and publishes the files as release `v<version>` on both git servers, `origin` (Forgejo) and `origin-gh` (GitHub). If there is no build of this commit, it builds first. It needs `jq` and a signed-in `gh`.

Forgejo and this Mac keep only the latest release, GitHub keeps all of them.

## Known limitations

- The Android version has been tested on an emulator of a foldable phone with Android 16, not on a real phone. An hour of music with the screen off, Bluetooth headphones and Android 17 have not been tried.
- The Windows version has been tested in Wine on a Mac, not on a real PC with Windows 10 or 11. Installing, updating, signing in, playing, the tray and removing worked there. The media panel of Windows, media keys and drawing with a real graphics card could not be tried.
- The TV version has been tested on an emulator of Google TV with Android 14, not on a real TV. The emulator is 64-bit, so **the 32-bit version that many TVs need has been built but never run**.
- On a TV, the songs of a playlist cannot be put into another order. Do that on a computer or a phone.
- After a cold start, headphone buttons work once something has been played in Navify.
- Android 15 and newer allow about six hours of downloading a day in the background. The rest continues when Navify is open.
- On a phone, songs are chosen one at a time.
- Tested with Navidrome 0.64.2 only.

## Troubleshooting

| Problem | Solution |
|---|---|
| `Cannot reach the server` | Check the address, and whether it opens in a browser on this Mac |
| `The server's certificate is not valid` | See [Connect](#connect) about your own authority. Navify never skips this check |
| `This server does not use HTTPS` | If your server really has none, type the address with `http://` |
| `There is no Navidrome server at this address` | The address leads to another site. If Navidrome runs under a path, include it |
| `This version of Navidrome cannot do that` | Covers of playlists need a newer server. Update it |
| `Offline` in the top bar | Navify keeps trying by itself. Click it to try at once |
| A song does not play in a lower quality | The server needs ffmpeg to convert it. Choose Original in Settings |
| `Windows protected your PC` | See [Install on Windows](#install-on-windows) |
| `App not installed` on the phone or TV | The installed version is signed with another key. Remove it first; its downloads and settings go with it |
| Music stops with the screen off | See step 3 of [Install on Android](#install-on-android) |
| `There is no signing key` | See [Build for Android](#build-for-android) |
| `Xcode not installed` | `flutter build macos` and `flutter run` need the full Xcode. Use `scripts/build_macos.sh` |
| `Port 14533 is taken by another program` | Find it with `lsof -i :14533` and stop it |
| `The test server is not ready` | Look at `test_server/navidrome.log` |
| The first build fails to download libmpv | The audio engine is fetched from GitHub once. Check the connection and build again |

Design decisions are in [docs/decisions.md](docs/decisions.md) (in Russian).
