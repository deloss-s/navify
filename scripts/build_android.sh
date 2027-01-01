#!/bin/sh
# Builds installers/Navify-<version>-Android.apk for phones and TVs.
# Phones are arm64. Many TVs, those with a 64-bit processor too, run 32-bit
# Android, so both are in the one APK.
#
# With TARGET=tool/dev_main.dart it builds a separate app for the emulator,
# which leaves the real one alone, into build/android_dev/.
set -eu
cd "$(dirname "$0")/.."

export JAVA_HOME="${JAVA_HOME:-/opt/homebrew/opt/openjdk@17}"
export ANDROID_HOME="${ANDROID_HOME:-/opt/homebrew/share/android-commandlinetools}"
export LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8 CI=true

name=Navify
abis=android-arm,android-arm64
full_version=$(sed -n 's/^version: *//p' pubspec.yaml)
version=${full_version%+*}
built=build/app/outputs/flutter-apk/app-release.apk

if [ -n "${TARGET:-}" ]; then
  NAVIFY_ID_SUFFIX=.dev fvm flutter build apk --release \
    --target-platform "${ABIS:-$abis}" --target "$TARGET"
  mkdir -p build/android_dev
  cp "$built" "build/android_dev/$name.apk"
  echo "build/android_dev/$name.apk"
  exit
fi

# The key makes an update an update: Android refuses a version signed with
# another one. It is made once and must be kept.
if [ ! -f android/keystore.properties ]; then
  if [ "${1:-}" != --new-key ]; then
    cat >&2 <<'TEXT'
There is no signing key. Copy yours to android/release.jks and
android/keystore.properties. If there has never been one, make it with

  scripts/build_android.sh --new-key

A phone with Navify signed with another key will not take the update.
TEXT
    exit 1
  fi
  if [ -e android/release.jks ]; then
    echo "android/release.jks is there, but keystore.properties is missing" >&2
    exit 1
  fi
  umask 077
  KEY_PASSWORD=$(openssl rand -hex 24)
  export KEY_PASSWORD
  "$JAVA_HOME/bin/keytool" -genkeypair -keystore android/release.jks -storetype PKCS12 \
    -storepass:env KEY_PASSWORD -alias navify -keyalg RSA -keysize 4096 \
    -validity 36500 -dname "CN=$name" 2> /dev/null
  printf 'storeFile=release.jks\nkeyAlias=navify\npassword=%s\n' "$KEY_PASSWORD" \
    > android/keystore.properties
  unset KEY_PASSWORD
  umask 022
  echo "Made a new key: android/release.jks and android/keystore.properties."
  echo "Keep a copy of both outside this folder."
fi

fvm flutter build apk --release --target-platform "$abis"

signer=$(ls -d "$ANDROID_HOME"/build-tools/* | sort -V | tail -1)/apksigner
"$signer" verify --print-certs "$built" | grep -q "CN=$name" || {
  echo "The APK is not signed with the release key" >&2
  exit 1
}
mkdir -p installers
apk="installers/$name-$version-Android.apk"
cp "$built" "$apk.new"
rm -f installers/"$name"-*-Android.apk
mv "$apk.new" "$apk"
echo "$apk"
