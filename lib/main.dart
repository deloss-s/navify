import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:material_ui/material_ui.dart';

import 'platform/android_platform.dart';
import 'platform/macos_platform.dart';
import 'platform/platform_services.dart';
import 'platform/windows_platform.dart';
import 'player/mpv_player_engine.dart';
import 'state/app_services.dart';
import 'state/session.dart';
import 'ui/app.dart';

Future<void> main() => startApp();

/// Starts the app and returns its parts, for tools that measure it.
Future<AppServices> startApp() async {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks([
      'Inter',
    ], await rootBundle.loadString('assets/fonts/OFL.txt'));
    if (Platform.isWindows) {
      yield const LicenseEntryWithLineBreaks(
        ['Mozilla CA certificates'],
        'The list of certificate authorities is subject to the terms of the '
        'Mozilla Public License, v. 2.0: https://mozilla.org/MPL/2.0/',
      );
    }
  });
  final PlatformServices platform = switch (Platform.operatingSystem) {
    'macos' => await MacosPlatform.create(),
    'android' => await AndroidPlatform.create(),
    'windows' => await WindowsPlatform.create(),
    final other => throw UnsupportedError('$other is not supported'),
  };
  final engine = await MpvPlayerEngine.create(
    extraAuthorities: platform.extraAuthorities,
  );
  final authorities = await _authorities(platform);
  final services = AppServices.create(platform, engine);
  final saved = await services.credentials.load();
  runApp(
    ProviderScope(
      // Failures are shown with a button to try again.
      retry: (_, _) => null,
      overrides: [
        servicesProvider.overrideWithValue(services),
        savedConfigProvider.overrideWithValue(saved),
        if (authorities != null)
          httpClientProvider.overrideWithValue(() => _trusting(authorities)),
      ],
      child: const NavifyApp(),
    ),
  );
  return services;
}

/// Authorities that Dart does not find by itself, as PEM.
Future<List<int>?> _authorities(PlatformServices platform) async {
  if (Platform.isAndroid) {
    final file = platform.extraAuthorities;
    return file == null ? null : File(file).readAsBytes();
  }
  if (Platform.isWindows) {
    // Dart reads the store of Windows, which gets a public authority only when
    // some program first meets it. So the list of Mozilla comes with the app,
    // as it does with mpv.
    return Uint8List.sublistView(await rootBundle.load('assets/cacert.pem'));
  }
  return null; // On macOS Dart asks the Keychain.
}

/// Trusts the authorities in [pem] on top of those of the system.
http.Client _trusting(List<int> pem) => IOClient(
  HttpClient(
    context: SecurityContext(withTrustedRoots: true)
      ..setTrustedCertificatesBytes(pem),
  ),
);
