#!/bin/bash
set -euo pipefail

project="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$project/../.." && pwd)"

# A delayed simctl diagnostics collector can recreate a deleted xcresult bundle.
# Keep normal test output and allow an explicit diagnostics request for debugging.
diagnostics=never
for argument in "$@"; do
    if [[ "$argument" == -collect-test-diagnostics ]]; then
        diagnostics=""
        break
    fi
done
if [[ -n "$diagnostics" ]]; then
    set -- -collect-test-diagnostics "$diagnostics" "$@"
fi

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
    if [[ -n "${SEAREADER_WINDOWS_ROUNDTRIP_INPUT:-}" ]]; then
        cp -R "$SEAREADER_WINDOWS_ROUNDTRIP_INPUT" "$native/ios/Tests/Fixtures/windows-r1"
    fi
    if [[ -n "${SEAREADER_ANDROID_EXCHANGE_DIR:-}" ]]; then
        cp "$SEAREADER_ANDROID_EXCHANGE_DIR"/cross-page-txt-android.{txt,json} "$native/ios/Tests/Fixtures/"
    fi
    if [[ -n "${SEAREADER_RELAY_CONFIG:-}" ]]; then
        cp "$root/native/tests/MobileBookmarkRelayTests.swift" "$native/ios/Tests/"
        cp "$SEAREADER_RELAY_CONFIG" "$native/ios/Tests/Fixtures/relay.json"
    fi
    cd "$native/ios"
    xcodegen generate
    exec xcodebuild -scheme SeaReader -derivedDataPath "$SEAREADER_SCRATCH/DerivedData" "$@" test
' seareader-ios-check "$root" "$@"
