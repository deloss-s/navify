#!/usr/bin/env bash
# Builds the installers on this Mac and puts them into installers/. Nothing is pushed.
#   ci-cd-exec/build.sh            all of them
#   ci-cd-exec/build.sh windows    only one: macos, windows or android
# 1. Installs the tools that are missing.
# 2. Deletes the build that is there, whatever it is.
# 3. Builds a new one from main as it is in this folder.
# 4. Cleans up. What makes the next build fast stays: downloaded packages and compiled libraries.
#
# push.sh reads this file too, for the settings and the functions.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
export PATH="/opt/homebrew/bin:$PATH"
# Without a UTF-8 locale makensis crashes. With CI set, nothing asks Finder to arrange the window of
# the .dmg, which can keep a build waiting forever.
export LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8 CI=true

# ---- this project ----
platforms="macos windows android"
version_file=pubspec.yaml
version=$(sed -n 's/^version: \([^+]*\).*/\1/p' "$version_file")
installer() {
  case $1 in
    macos) echo "Navify-$version-arm64.dmg" ;;
    windows) echo "Navify-$version-Windows-setup.exe" ;;
    android) echo "Navify-$version-Android.apk" ;;
  esac
}
# Not in the app.
not_in_app=(':!*.md' ':!docs' ':!scripts' ':!test' ':!test_server' ':!tool')

tools() {
  brew_tools fvm fvm python3 python3
  # Given the version, fvm leaves the files of the project alone.
  fvm install "$(sed -n 's/.*"flutter": "\(.*\)".*/\1/p' .fvmrc)" --skip-pub-get >/dev/null
  case " $* " in *" windows "*)
    brew_tools makensis makensis x86_64-w64-mingw32-g++ mingw-w64
    # Wine, which the script below downloads, is a program for Intel.
    arch -x86_64 /usr/bin/true 2>/dev/null || fail "Install Rosetta first: softwareupdate --install-rosetta" ;;
  esac
  case " $* " in *" android "*)
    android_sdk "platforms;android-36" "build-tools;37.0.0"
    signing_key ;;
  esac
}

# build/windows_tools stays: 1.5 GB of downloads.
clean() { remove build/macos_clt build/windows build/app; }

# The steps are in scripts/, which can also build a version for development. They put the file
# into installers/ themselves.
build_macos() { scripts/build_macos.sh; built macos; }
build_windows() { scripts/build_windows.sh; built windows; }
build_android() { scripts/build_android.sh; built android; }
built() {
  mv "installers/$(installer "$1")" "$work/"
  publish "$work/$(installer "$1")" "$1"
}

# ---- the same in every project with installers ----
fail() { echo "$1" >&2; exit 1; }
say() { printf '\n== %s\n' "$1"; }

[ -n "$version" ] || fail "This project has no version"

# For every installer: the commit it was built from.
state="$(git rev-parse --absolute-git-dir)/ci-cd-exec"
mkdir -p "$state"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

# <program> <Homebrew package>, and so on: installs the packages whose program is not there.
brew_tools() {
  xcode-select -p >/dev/null 2>&1 || {
    xcode-select --install || true
    fail "Command Line Tools are missing: finish the installation that has just opened, then run this again"
  }
  command -v brew >/dev/null || fail "Install Homebrew first: https://brew.sh"
  local packages=""
  while [ $# -gt 0 ]; do
    command -v "$1" >/dev/null 2>&1 || packages="$packages $2"
    shift 2
  done
  [ -n "$packages" ] || return 0
  say "Installing$packages"
  # shellcheck disable=SC2086
  brew install $packages
}

# JDK 17 and the parts of the Android SDK, given as sdkmanager names them. Where it asks to accept a
# license, that is yours to answer.
android_sdk() {
  brew_tools /opt/homebrew/opt/openjdk@17/bin/java openjdk@17
  export JAVA_HOME=/opt/homebrew/opt/openjdk@17
  export ANDROID_HOME="${ANDROID_HOME:-/opt/homebrew/share/android-commandlinetools}"
  local manager="$ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager" part folder
  [ -x "$manager" ] || brew install --cask android-commandlinetools
  for part in "$@"; do
    folder="$ANDROID_HOME/$(printf '%s' "$part" | tr ';' '/')"
    [ -d "$folder" ] || "$manager" "$part"
  done
}
newest() { ls -d "$1"/* | sort -V | tail -1; }

# The key makes an update an update: Android refuses a version signed with another one. It is made
# once and must be kept.
signing_key() {
  [ -f android/keystore.properties ] && [ -f android/release.jks ] && return 0
  fail "There is no signing key. Copy yours to android/release.jks and android/keystore.properties.
If there has never been one, make it with  scripts/build_android.sh --new-key
A phone with Navify signed with another key will not take the update."
}

# Gradle may still be writing there for a moment after a build.
remove() { rm -rf "$@" 2>/dev/null || { sleep 3; rm -rf "$@"; } || echo "Not everything could be deleted: $*" >&2; }

# Puts a finished file into installers/.
publish() { # <built file> <platform>
  local to
  to=$(installer "$2")
  mkdir -p installers
  cp "$1" "installers/$to.part"
  mv "installers/$to.part" "installers/$to"
  echo "$built_from" >"$state/$to"
}

extension() {
  case $1 in macos) echo dmg ;; windows) echo exe ;; android) echo apk ;; esac
}

build() { # [platform]...
  local platform
  [ $# -gt 0 ] || set -- $platforms
  for platform in "$@"; do
    case " $platforms " in *" $platform "*) ;; *) fail "Unknown platform: $platform. There are: $platforms" ;; esac
  done
  built_from=$(git rev-parse HEAD)
  if [ -n "$(git status --porcelain)" ]; then
    echo "Also in this build: changes that are not committed yet"
    built_from=uncommitted
  fi
  tools "$@"

  say "Deleting the old build"
  for platform in "$@"; do
    find installers -maxdepth 1 -type f -name "*.$(extension "$platform")" -print -delete 2>/dev/null || true
  done
  # Also when the build fails or is stopped.
  trap 'rm -rf "$work"; clean' EXIT
  clean
  for platform in "$@"; do
    say "Building $(installer "$platform")"
    "build_$platform"
  done
}

# push.sh needs only what is above.
[ "${BASH_SOURCE[0]}" = "$0" ] || return 0

[ "$(git branch --show-current)" = main ] || fail "Switch to main first"
build "$@"
say "Done: $version"
ls -lh installers
