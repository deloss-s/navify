import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Saved logins and updates are tied to the App ID, so it must never change.
void main() {
  const appId = 'net.delosss.home.navify';
  const places = {
    'macos/Runner/Configs/AppInfo.xcconfig':
        'PRODUCT_BUNDLE_IDENTIFIER = $appId\n',
    'android/app/build.gradle.kts': 'applicationId = "$appId"\n',
    'windows/runner/main.cpp': 'AppUserModelID(L"$appId")',
  };
  places.forEach((path, text) {
    test('$path keeps the App ID', () {
      final content = File(path).readAsStringSync().replaceAll('\r\n', '\n');
      expect(content, contains(text));
    });
  });
}
