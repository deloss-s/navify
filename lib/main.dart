import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'platform/macos_platform.dart';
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
  if (!Platform.isMacOS) {
    throw UnsupportedError('Only macOS is supported so far');
  }
  final platform = await MacosPlatform.create();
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
      ],
      child: const NavifyApp(),
    ),
  );
  return services;
}
