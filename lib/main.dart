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
  });
  final PlatformServices platform = switch (Platform.operatingSystem) {
    'macos' => await MacosPlatform.create(),
    'android' => await AndroidPlatform.create(),
    _ => throw UnsupportedError('Only macOS and Android are supported so far'),
  };
  final engine = await MpvPlayerEngine.create(
    extraAuthorities: platform.extraAuthorities,
  );
  final services = AppServices.create(platform, engine);
  final saved = await services.credentials.load();
  runApp(
    ProviderScope(
      // Failures are shown with a button to try again.
      retry: (_, _) => null,
      overrides: [
        servicesProvider.overrideWithValue(services),
        savedConfigProvider.overrideWithValue(saved),
        // On macOS Dart asks the Keychain by itself.
        if (Platform.isAndroid)
          if (platform.extraAuthorities case final file?)
            httpClientProvider.overrideWithValue(() => _trusting(file)),
      ],
      child: const NavifyApp(),
    ),
  );
  return services;
}

/// Trusts the authorities in [file] on top of the public ones.
http.Client _trusting(String file) => IOClient(
  HttpClient(
    context: SecurityContext(withTrustedRoots: true)
      ..setTrustedCertificates(file),
  ),
);
