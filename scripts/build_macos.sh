#!/bin/sh
# Builds installers/Navify-<version>-arm64.dmg, signed ad hoc.
#
# `flutter build macos` needs the full Xcode. This runs the same Flutter build
# step directly and compiles the small Swift part with swiftc, so the Command
# Line Tools are enough.
set -eu
cd "$(dirname "$0")/.."

min_macos=12.0
target="arm64-apple-macos$min_macos"
setting() { sed -n "s/^$1 = //p" macos/Runner/Configs/AppInfo.xcconfig; }
name=$(setting PRODUCT_NAME)
full_version=$(sed -n 's/^version: *//p' pubspec.yaml)
version=${full_version%+*}
build_number=${full_version#*+}

out=build/macos_clt
bundle_id=$(setting PRODUCT_BUNDLE_IDENTIFIER)
# A build of another entry point is a separate app for the system. It must not
# touch the settings and the sign-in of the real one.
if [ -n "${TARGET:-}" ]; then
  out=build/macos_dev
  bundle_id=$bundle_id.dev
fi
app="$out/$name.app"
dmg="installers/$name-$version-arm64.dmg"
rm -rf "$out"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Frameworks" "$app/Contents/Resources" "$out/lib" installers

fvm flutter pub get
# Plugins with macOS code, one "name<TAB>source folder" per line.
python3 - > "$out/plugins" <<'PY'
import json, os
for p in json.load(open('.flutter-plugins-dependencies'))['plugins']['macos']:
    if not p.get('native_build', True):
        continue
    root = os.path.join(p['path'], 'darwin' if p.get('shared_darwin_source') else 'macos')
    name = p['name']
    for folder in (f'{root}/{name}/Sources/{name}', f'{root}/Classes'):
        if os.path.isdir(folder):
            break
    else:
        raise SystemExit(f'{name}: no macOS sources found')
    for _, _, files in os.walk(folder):
        if any(f.endswith(('.m', '.mm', '.c', '.cc', '.cpp')) for f in files):
            raise SystemExit(f'{name}: only Swift plugins are supported here')
    print(name, folder, sep='\t')
PY

flutter_root=$(python3 -c "
import json, urllib.parse as u
print(u.unquote(u.urlparse(json.load(open('.dart_tool/package_config.json'))['flutterRoot']).path))")
sdk=$(ls -d "$flutter_root"/bin/cache/artifacts/engine/darwin-x64-release/FlutterMacOS.xcframework/macos-*)

build_swift() {
  tab=$(printf '\t')
  libs=
  while IFS="$tab" read -r plugin folder; do
    find "$folder" -name '*.swift' -exec \
      swiftc -O -target "$target" -F "$sdk" -module-name "$plugin" \
      -parse-as-library -static -emit-library -emit-module \
      -emit-module-path "$out/lib/$plugin.swiftmodule" -o "$out/lib/lib$plugin.a" {} +
    libs="$libs -l$plugin"
  done < "$out/plugins"

  # shellcheck disable=SC2086
  swiftc -O -target "$target" -module-name Runner -parse-as-library \
    -F "$sdk" -framework FlutterMacOS -I "$out/lib" -L "$out/lib" $libs \
    -Xlinker -rpath -Xlinker @executable_path/../Frameworks \
    macos/Runner/*.swift macos/Flutter/GeneratedPluginRegistrant.swift \
    -o "$app/Contents/MacOS/$name"
}

# Independent of each other, so they run together.
build_swift &
swift_job=$!
fvm flutter assemble --no-version-check --output="$out/flutter" \
  -dTargetPlatform=darwin -dTargetFile="${TARGET:-lib/main.dart}" -dBuildMode=release \
  -dDarwinArchs=arm64 -dTreeShakeIcons=true -dSdkRoot="$(xcrun --show-sdk-path)" \
  release_macos_bundle_flutter_assets
wait "$swift_job"

for framework in "$out"/flutter/*.framework "$out"/flutter/native_assets/*.framework; do
  [ ! -d "$framework" ] || cp -R "$framework" "$app/Contents/Frameworks/"
done

iconset="$out/AppIcon.iconset"
mkdir "$iconset"
icons=macos/Runner/Assets.xcassets/AppIcon.appiconset
for size in 16 32 128 256 512; do
  cp "$icons/app_icon_$size.png" "$iconset/icon_${size}x$size.png"
  cp "$icons/app_icon_$((size * 2)).png" "$iconset/icon_${size}x$size@2x.png"
done
iconutil -c icns "$iconset" -o "$app/Contents/Resources/AppIcon.icns"

plist="$app/Contents/Info.plist"
sed -e "s/\$(EXECUTABLE_NAME)/$name/" -e "s/\$(PRODUCT_NAME)/$name/" \
  -e "s/\$(PRODUCT_BUNDLE_IDENTIFIER)/$bundle_id/" \
  -e "s/\$(PRODUCT_COPYRIGHT)/$(setting PRODUCT_COPYRIGHT)/" \
  -e "s/\$(FLUTTER_BUILD_NAME)/$version/" -e "s/\$(FLUTTER_BUILD_NUMBER)/$build_number/" \
  -e "s/\$(MACOSX_DEPLOYMENT_TARGET)/$min_macos/" -e "s/\$(DEVELOPMENT_LANGUAGE)/en/" \
  macos/Runner/Info.plist > "$plist"
plutil -replace CFBundleIconFile -string AppIcon "$plist"
if grep -q '\$(' "$plist"; then
  echo "Info.plist has a setting this script does not fill in" >&2
  exit 1
fi

for framework in "$app"/Contents/Frameworks/*.framework; do
  codesign --force --sign - "$framework"
done
codesign --force --sign - --entitlements macos/Runner/Release.entitlements "$app"
codesign --verify --deep --strict "$app"

# A build of another entry point is for this computer only.
if [ -n "${TARGET:-}" ]; then
  echo "$app"
  exit
fi

staging="$out/dmg"
mkdir "$staging"
cp -R "$app" "$staging/"
ln -s /Applications "$staging/Applications"
rm -f installers/"$name"-*-arm64.dmg
hdiutil create -quiet -ov -volname "$name" -srcfolder "$staging" -format UDZO "$dmg"
echo "$dmg"
