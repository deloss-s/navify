# Navify

A music player for your own [Navidrome](https://www.navidrome.org) server. It talks to that server and to nothing else.

It plays your albums, playlists and genres without gaps, keeps a queue you can rearrange, shows synced lyrics and reports listens back to Navidrome. The macOS version is ready to use. Windows and Android follow.

## Install on macOS

You need macOS 12 or newer on Apple Silicon.

1. Open `installers/Navify-<version>-arm64.dmg` and drag Navify to Applications. If there is no such file yet, see [Build for macOS](#build-for-macos).
2. Open Navify. A copy you downloaded is blocked at first, because the app is not signed with a paid certificate. Go to System Settings → Privacy & Security, scroll down and click **Open Anyway**. This is needed once per version.

## Connect

Enter the address of your server, for example `https://music.example.com`, and your Navidrome username and password. The password is kept in the macOS Keychain.

- An `http://` address works, but then others in the same network can listen in. Navify warns about it.
- After an update macOS may ask whether Navify can use its Keychain item. Choose **Always Allow**.
- A certificate from your own authority works once you add the authority to the Keychain and mark it as trusted, then restart Navify.

## Shortcuts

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

## Troubleshooting

| Problem | Solution |
|---|---|
| `Cannot reach the server` | Check the address, and whether it opens in a browser on this Mac |
| `The server's certificate is not valid` | See [Connect](#connect) about your own authority. Navify never skips this check |
| `There is no Navidrome server at this address` | The address leads to another site. If Navidrome runs under a path, include it |
| `Offline` in the top bar | Navify keeps trying by itself. Click it to try at once |
| A song does not play in a lower quality | The server needs ffmpeg to convert it. Choose Original in Settings |
| `Xcode not installed` | `flutter build macos` and `flutter run` need the full Xcode. Use `scripts/build_macos.sh` |
| `Port 14533 is taken by another program` | Find it with `lsof -i :14533` and stop it |
| `The test server is not ready` | Look at `test_server/navidrome.log` |
| The first build fails to download libmpv | The audio engine is fetched from GitHub once. Check the connection and build again |

Design decisions are in [docs/decisions.md](docs/decisions.md) (in Russian).
