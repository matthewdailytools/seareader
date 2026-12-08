#!/bin/bash
set -euo pipefail

project="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$project/../.." && pwd)"

exec "$root/scripts/with-scratch.sh" bash -c '
    set -euo pipefail
    root="$1"
    shift
    native="$SEAREADER_SCRATCH/native"
    mkdir -p "$native/ios"
    for directory in Sources Shared ShareExtension Tests UITests; do
        cp -R "$root/native/ios/$directory" "$native/ios/"
    done
    assets="$root/native/android/app/src/androidTest/assets"
    if [[ -d "$assets" ]]; then
        mkdir -p "$native/android/app/src/androidTest"
        cp -R "$assets" "$native/android/app/src/androidTest/"
    fi
    cp "$root/native/ios/project.yml" "$native/ios/"
    ln -s "$root/native/macos" "$native/macos"
    ln -s "$root/native/SeaReader.Native" "$native/SeaReader.Native"
    python3 -B "$root/native/tests/FormatFeed/mobile_fixtures.py" --native-root "$native"
    cd "$native/ios"
    xcodegen generate
    exec xcodebuild -scheme SeaReader -derivedDataPath "$SEAREADER_SCRATCH/DerivedData" "$@" test
' seareader-ios-check "$root" "$@"
