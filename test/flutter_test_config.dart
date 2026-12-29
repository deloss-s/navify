import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

/// Loads the app's font: the one of the tests is much wider.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  final bytes = File('assets/fonts/Inter.ttf').readAsBytesSync();
  final loader = FontLoader('Inter')
    ..addFont(Future.value(ByteData.sublistView(bytes)));
  await loader.load();
  await testMain();
}
