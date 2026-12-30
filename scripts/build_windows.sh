#!/bin/sh
# Builds installers/Navify-<version>-Windows-setup.exe for x64, on a Mac.
#
# `flutter build windows` needs Windows and Visual Studio. This runs the same
# Flutter build step directly and compiles the C++ part with MinGW. One tool of
# Flutter, the compiler of Dart code for Windows, exists only as an .exe, so
# Wine runs it. Everything it downloads is checked and kept in
# build/windows_tools.
#
# With TARGET=tool/dev_main.dart it only builds that program, into
# build/windows_dev.
set -eu
export LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8
cd "$(dirname "$0")/.."

full_version=$(sed -n 's/^version: *//p' pubspec.yaml)
version=${full_version%+*}
build_number=${full_version#*+}
IFS=. read -r major minor patch <<END
$version
END

tools=build/windows_tools
out=build/windows
[ -z "${TARGET:-}" ] || out=build/windows_dev
bundle=$out/bundle
rm -rf "$out"
mkdir -p "$tools" "$out/obj" "$bundle/data" installers

# Prints the file, downloaded once and checked.
fetch() { # <url> <sha256>
  file=$tools/$2-$(basename "$1")
  if [ ! -f "$file" ]; then
    curl -fsSL "$1" -o "$file.part"
    if ! echo "$2  $file.part" | shasum -a 256 -c - > /dev/null; then
      rm "$file.part"
      echo "$1 is not the expected file" >&2
      return 1
    fi
    mv "$file.part" "$file"
  fi
  echo "$file"
}

fvm flutter pub get
flutter_root=$(python3 -c "
import json, urllib.parse as u
print(u.unquote(u.urlparse(json.load(open('.dart_tool/package_config.json'))['flutterRoot']).path))")
engine=$(cat "$flutter_root/bin/cache/engine.stamp")
# Of a new Flutter version these three change, and so do their sums.
storage=https://storage.googleapis.com/flutter_infra_release/flutter/$engine
library=$(fetch "$storage/windows-x64-release/windows-x64-flutter.zip" \
  e2fc1d421180d52dbe50a3e95a5f5f1d8304d95964b98b2190a80dbe70114902)
wrapper=$(fetch "$storage/windows-x64/flutter-cpp-client-wrapper.zip" \
  b11d0c72a365921dbfdd2cf1b01540b67852e9eaf2199609746b22923c4a03b7)
artifacts=$(fetch "$storage/windows-x64/artifacts.zip" \
  47029c3c27403386206ca7d3a79cfcc7bf7ea274efa28b6e986594681c893a08)
winrt=$(fetch https://repo.msys2.org/mingw/ucrt64/mingw-w64-ucrt-x86_64-cppwinrt-3.1.261204.4-1-any.pkg.tar.zst \
  4fc46f2a604a77be7c0a3a20b360db94e003ff714a00d1cb5e99e0633adda898)

# Wine for Mac has no version signed by Apple, so Homebrew does not install it.
# This one stays in the build folder. WINE=<program> takes another.
if [ -z "${WINE:-}" ]; then
  archive=$(fetch https://github.com/Gcenx/macOS_Wine_builds/releases/download/11.23/wine-devel-11.23-macos-x64.tar.xz \
    65b8b5c9a3efce2c9048e3f1210d2e16800266fd641b4ed608a74332fad23a40)
  if [ ! -d "$tools/wine-11.23" ]; then
    rm -rf "$tools/wine.part"
    mkdir "$tools/wine.part"
    tar -xf "$archive" -C "$tools/wine.part"
    mv "$tools/wine.part" "$tools/wine-11.23"
  fi
  WINE="$PWD/$tools/wine-11.23/Wine Devel.app/Contents/Resources/wine/bin/wine"
fi

# Where Flutter itself would keep them on Windows.
cache=$flutter_root/bin/cache/artifacts/engine
sdk=$cache/windows-x64-release
if [ "$(cat "$sdk/navify.stamp" 2> /dev/null)" != "$engine" ]; then
  mkdir -p "$cache/windows-x64" "$sdk"
  unzip -qo "$library" -d "$sdk"
  unzip -qo "$wrapper" -d "$cache/windows-x64"
  unzip -qo "$artifacts" icudtl.dat -d "$cache/windows-x64"
  printf '#!/bin/sh\nexec "$WINE" "$0.exe" "$@"\n' > "$sdk/gen_snapshot"
  chmod +x "$sdk/gen_snapshot"
  echo "$engine" > "$sdk/navify.stamp"
fi
if [ ! -d "$tools/winrt" ]; then
  mkdir "$tools/winrt.part"
  tar -xf "$winrt" -C "$tools/winrt.part"
  mv "$tools/winrt.part" "$tools/winrt"
fi

plugin=$(python3 - <<'PY'
import json
plugins = [p for p in json.load(open('.flutter-plugins-dependencies'))['plugins']['windows']
           if p.get('native_build', True)]
if [p['name'] for p in plugins] != ['mpv_audio_kit']:
    raise SystemExit(f"this script builds only mpv_audio_kit, not {[p['name'] for p in plugins]}")
print(plugins[0]['path'])
PY
)

build_native() (
  obj=$out/obj
  client=$cache/windows-x64/cpp_client_wrapper
  compile() { # <object> <source> <options>
    object=$obj/$1.o source=$2
    shift 2
    x86_64-w64-mingw32-g++ -c -O2 -std=c++17 -DUNICODE -D_UNICODE -DNOMINMAX \
      -DWINVER=0x0A00 -D_WIN32_WINNT=0x0A00 \
      -isystem "$sdk" -isystem "$client/include" -I "$plugin/windows/include" \
      "$@" "$source" -o "$object"
  }
  jobs=
  for name in core_implementations plugin_registrar standard_codec \
    flutter_engine flutter_view_controller; do
    compile "client_$name" "$client/$name.cc" & jobs="$jobs $!"
  done
  for name in main utils win32_window flutter_window platform_channel tray_icon; do
    compile "app_$name" "windows/runner/$name.cpp" -Wall -Werror \
      -I windows "-DFLUTTER_VERSION=\"$version\"" & jobs="$jobs $!"
  done
  compile app_plugins windows/flutter/generated_plugin_registrant.cc & jobs="$jobs $!"
  for file in "$plugin"/windows/*.cpp; do
    compile "plugin_$(basename "$file" .cpp)" "$file" -fcoroutines \
      -DFLUTTER_PLUGIN_IMPL -I windows/mingw -include compat.h \
      -I "$tools/winrt/ucrt64/include" -I "$plugin/native_common" & jobs="$jobs $!"
  done
  for job in $jobs; do wait "$job"; done

  { cat windows/runner/Runner.rc; echo '1 24 "runner.exe.manifest"'; } > "$obj/app.rc"
  x86_64-w64-mingw32-windres -I windows/mingw -I windows/runner \
    "-DFLUTTER_VERSION=\\\"$version\\\"" -DFLUTTER_VERSION_MAJOR="$major" \
    -DFLUTTER_VERSION_MINOR="$minor" -DFLUTTER_VERSION_PATCH="$patch" \
    -DFLUTTER_VERSION_BUILD="$build_number" "$obj/app.rc" "$obj/app_resources.o"

  link() { x86_64-w64-mingw32-g++ -static -s "$@"; }
  link -shared "$obj"/plugin_*.o "$obj"/client_core_implementations.o \
    "$obj"/client_plugin_registrar.o "$obj"/client_standard_codec.o \
    "$sdk/flutter_windows.dll.lib" -lruntimeobject -lole32 -loleaut32 \
    -lshell32 -lshlwapi -lshcore -Wl,--out-implib,"$obj/plugin.lib" \
    -o "$bundle/mpv_audio_kit_plugin.dll"
  link -mwindows -municode "$obj"/app_*.o "$obj"/client_*.o \
    "$sdk/flutter_windows.dll.lib" "$obj/plugin.lib" -ldwmapi -ladvapi32 \
    -lcrypt32 -lole32 -lshell32 -lgdi32 -luuid -o "$bundle/navify.exe"
)

# Independent of each other, so they run together.
build_native &
native_job=$!
# Flutter insists on a Visual Studio before it runs the build hooks. The only
# hook here downloads libmpv and compiles nothing, so an empty one will do.
studio="$PWD/$out/studio"
finder="$studio/Microsoft Visual Studio/Installer/vswhere.exe"
binaries=$studio/VC/Tools/MSVC/0/bin/Hostx64/x64
mkdir -p "$(dirname "$finder")" "$binaries" "$studio/VC/Auxiliary/Build"
touch "$binaries/cl.exe" "$binaries/lib.exe" "$binaries/link.exe" \
  "$studio/VC/Auxiliary/Build/vcvars64.bat"
cat > "$finder" <<END
#!/bin/sh
echo '[{"installationPath": "$studio", "installationVersion": "17.0", "isComplete": true, "isLaunchable": true, "isRebootRequired": false}]'
END
chmod +x "$finder"
env "PROGRAMFILES(X86)=$studio" WINE="$WINE" WINEDEBUG=-all \
  WINEPREFIX="$PWD/$tools/wine-files" \
  fvm flutter assemble --no-version-check --output="$out/flutter" \
  -dTargetPlatform=windows-x64 -dTargetFile="${TARGET:-lib/main.dart}" \
  -dBuildMode=release -dTreeShakeIcons=true release_bundle_windows-x64_assets
wait "$native_job"

cp -R "$out/flutter/flutter_assets" "$bundle/data/"
cp "$out/flutter/windows/app.so" "$cache/windows-x64/icudtl.dat" "$bundle/data/"
cp "$sdk/flutter_windows.dll" "$bundle/"
cp "$out"/flutter/native_assets/windows/*.dll "$bundle/"

if [ -n "${TARGET:-}" ]; then
  echo "$bundle/navify.exe"
  exit
fi

setup=installers/Navify-$version-Windows-setup.exe
makensis -V2 "-DVERSION=$version" "-DBUNDLE=$PWD/$bundle" "-DOUTPUT=$PWD/$out/Navify-setup.exe" windows/installer.nsi
rm -f installers/Navify-*-Windows-setup.exe
mv "$out/Navify-setup.exe" "$setup"
echo "$setup"
