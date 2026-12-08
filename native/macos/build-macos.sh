#!/bin/bash
set -euo pipefail

project="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$project/../.." && pwd)"
output="${SEAREADER_MACOS_OUTPUT:-$root/release/macos}"
identity="${SEAREADER_MACOS_SIGN_IDENTITY:--}"

case "${1:-package}" in
    debug|package) ;;
    *) printf 'Usage: %s [debug|package]\n' "$0" >&2; exit 2 ;;
esac

if [[ -z "${SEAREADER_SCRATCH:-}" ]]; then
    exec "$root/scripts/with-scratch.sh" "$project/build-macos.sh" "$@"
fi

mkdir -p "$output"
output="$(cd "$output" && pwd)"
staging="$(mktemp -d "$output/.package.XXXXXXXX")"
build=""
trap 'rm -rf -- "$staging" ${build:+"$build"}' EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM
build="$(mktemp -d "$SEAREADER_SCRATCH/macos-build.XXXXXXXX")"

if [[ "${1:-package}" == debug ]]; then
    xcodebuild -project "$project/SeaReader.xcodeproj" -scheme SeaReader \
        -configuration Debug -destination "platform=macOS,arch=$(uname -m)" \
        -derivedDataPath "$build" build
    mkdir -p "$output/debug"
    ditto "$build/Build/Products/Debug/SeaReader.app" "$staging/SeaReader.app"
    rm -rf -- "$output/debug/SeaReader.app"
    mv "$staging/SeaReader.app" "$output/debug/SeaReader.app"
    printf 'Debug app: %s/debug/SeaReader.app\n' "$output"
    exit 0
fi

xcodebuild -project "$project/SeaReader.xcodeproj" -scheme SeaReader \
    -configuration Release -destination 'generic/platform=macOS' -derivedDataPath "$build" \
    'ARCHS=arm64 x86_64' CODE_SIGNING_ALLOWED=NO -quiet build

app="$staging/SeaReader.app"
ditto "$build/Build/Products/Release/SeaReader.app" "$app"
worker="$app/Contents/Resources/local-worker"
"$project/stage-translation.sh" "$worker" arm64
"$project/stage-translation.sh" "$worker" x64

sign_options=(--force --sign "$identity")
if [[ "$identity" != "-" ]]; then sign_options+=(--options runtime --timestamp); fi
while IFS= read -r -d '' binary; do
    # Versioned dylibs may not have a .dylib extension at the end of their path.
    if file -b "$binary" | grep -q '^Mach-O'; then
        if [[ "$identity" != "-" && "${binary##*/}" == node ]]; then
            codesign "${sign_options[@]}" --preserve-metadata=entitlements "$binary"
        else
            codesign "${sign_options[@]}" "$binary"
        fi
    fi
done < <(find "$worker" -type f \( -name node -o -name '*.node' -o -iname '*.dylib*' \) -print0)
for binary in "$app/Contents/Resources/Kindle/"{libmobi.dylib,mobitool}; do
    lipo "$binary" -verify_arch arm64 x86_64
    codesign "${sign_options[@]}" "$binary"
done
codesign "${sign_options[@]}" "$app"
codesign --verify --deep --strict "$app"
lipo "$app/Contents/MacOS/SeaReader" -verify_arch arm64 x86_64

mkdir "$staging/image"
mv "$app" "$staging/image/SeaReader.app"
ln -s /Applications "$staging/image/Applications"
hdiutil create -quiet -volname SeaReader -srcfolder "$staging/image" -format UDZO "$staging/SeaReader-macOS.dmg"
hdiutil verify -quiet "$staging/SeaReader-macOS.dmg"

previous="$output/.previous-app"
if [[ -e "$previous" ]]; then
    printf 'Previous build remains at %s. Move it before packaging again.\n' "$previous" >&2
    exit 1
fi
if [[ -e "$output/SeaReader.app" ]]; then mv "$output/SeaReader.app" "$previous"; fi
if ! mv "$staging/image/SeaReader.app" "$output/SeaReader.app"; then
    if [[ -e "$previous" ]]; then mv "$previous" "$output/SeaReader.app"; fi
    exit 1
fi
if [[ -e "$previous" ]]; then rm -rf "$previous"; fi
mv -f "$staging/SeaReader-macOS.dmg" "$output/SeaReader-macOS.dmg"
printf 'App: %s/SeaReader.app\nDisk image: %s/SeaReader-macOS.dmg\n' "$output" "$output"
