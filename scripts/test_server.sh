#!/bin/sh
# Starts or stops a throwaway Navidrome for tests that change data:
#   scripts/test_server.sh up|down
# It lives in test_server/, listens on this Mac only, and `up` always starts
# from an empty database.
set -eu
cd "$(dirname "$0")/.."

version=0.64.2
sha256=8b0a7798001453719ad50c12f7025a6044546c4a3568efe51feb296681f29956
dir=$PWD/test_server
bin=$dir/navidrome-$version/navidrome

download() {
  [ ! -x "$bin" ] || return 0
  archive=$dir/navidrome.tar.gz
  mkdir -p "$dir/navidrome-$version"
  curl -fL --progress-bar -o "$archive" \
    "https://github.com/navidrome/navidrome/releases/download/v$version/navidrome_${version}_darwin_arm64.tar.gz"
  echo "$sha256  $archive" | shasum -a 256 -c - > /dev/null
  tar -xzf "$archive" -C "$dir/navidrome-$version" navidrome
  rm "$archive"
}

stop() {
  [ -f "$dir/pid" ] || return 0
  pid=$(cat "$dir/pid")
  # The number may belong to another program by now.
  if [ "$(ps -p "$pid" -o comm= || true)" = "$bin" ]; then
    kill "$pid"
    while kill -0 "$pid" 2> /dev/null; do sleep 0.1; done
  fi
  rm "$dir/pid"
}

case "${1:-}" in
  up)
    stop
    if nc -z 127.0.0.1 14533 2> /dev/null; then
      echo "Port 14533 is taken by another program" >&2
      exit 1
    fi
    download
    rm -rf "$dir/data"
    mkdir -p "$dir/data"
    fvm dart run tool/generate_music.dart
    # The password creates the user "admin" on the first start.
    ND_ADDRESS=127.0.0.1 ND_PORT=14533 \
      ND_MUSICFOLDER="$dir/music" ND_DATAFOLDER="$dir/data" \
      ND_DEVAUTOCREATEADMINPASSWORD=navify-test \
      ND_ENABLEINSIGHTSCOLLECTOR=false ND_ENABLEEXTERNALSERVICES=false \
      ND_LOGLEVEL=warn \
      nohup "$bin" > "$dir/navidrome.log" 2>&1 < /dev/null &
    echo $! > "$dir/pid"
    fvm dart run tool/check_test_server.dart
    ;;
  down)
    stop
    rm -rf "$dir/data"
    ;;
  *)
    echo "Usage: scripts/test_server.sh up|down" >&2
    exit 2
    ;;
esac
