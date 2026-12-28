#!/bin/sh
set -eu
cd "$(dirname "$0")/../app"
key=../private/secrets/easyreader-release.properties
if [ ! -f android/key.properties ]; then
    if [ ! -f "$key" ]; then
        echo 'Missing release signing properties' >&2
        exit 1
    fi
    ln -s "../$key" android/key.properties
    trap 'unlink android/key.properties' EXIT
fi
flutter build apk --release --split-per-abi --target-platform android-arm64 "$@"
