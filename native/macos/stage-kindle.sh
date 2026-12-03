#!/bin/bash
set -euo pipefail

project="$(cd "$(dirname "$0")" && pwd)"
destination="${1:?Usage: stage-kindle.sh OUTPUT_DIRECTORY [ARCHITECTURES]}"
architectures="${2:-arm64 x86_64}"
version=0.12
archive_name="libmobi-$version.tar.gz"
checksum=9a6fb2c56b916f8fa8b15e0c71008d908109508c944ea1d297881d4e277bf7e7
cache_dir="${SEAREADER_KINDLE_CACHE:-$HOME/Library/Caches/SeaReader-build/Kindle}"
archive="$cache_dir/$archive_name"
mkdir -p "$cache_dir"

matches_checksum() {
    [[ -f "$1" ]] && [[ "$(shasum -a 256 "$1" | awk '{print $1}')" == "$checksum" ]]
}

work="$(mktemp -d "${TMPDIR:-/tmp}/seareader-kindle-build.XXXXXXXX")"
trap 'rm -rf "$work"' EXIT
if ! matches_checksum "$archive"; then
    /usr/bin/curl --fail --location --silent --show-error --retry 2 --connect-timeout 15 --max-time 150 \
        --output "$work/$archive_name" "https://github.com/bfabiszewski/libmobi/releases/download/v$version/$archive_name"
    if ! matches_checksum "$work/$archive_name"; then
        printf 'libmobi source archive checksum mismatch.\n' >&2
        exit 1
    fi
    mv -f "$work/$archive_name" "$archive"
fi

tar -xf "$archive" -C "$work"
source_dir="$work/libmobi-$version"
target_os=14.0
library_sources=(
    buffer.c compression.c debug.c index.c memory.c meta.c parse_rawml.c read.c
    structure.c util.c write.c opf.c xmlwriter.c
)
sources=()
for unit in "${library_sources[@]}"; do sources+=("$source_dir/src/$unit"); done

libraries=()
tools=()
for architecture in $architectures; do
    case "$architecture" in arm64|x86_64) ;; *) printf 'Unknown macOS architecture %s\n' "$architecture" >&2; exit 1 ;; esac
    folder="$work/$architecture"
    mkdir -p "$folder"
    flags=(-std=gnu99 -O2 -arch "$architecture" "-mmacosx-version-min=$target_os"
           "-DPACKAGE_VERSION=\"$version\"" -DMOBI_INLINE=inline -DHAVE_STRDUP=1
           -DHAVE_UNISTD_H=1 -DHAVE_GETOPT=1 -DHAVE_SYS_RESOURCE_H=1 -DHAVE_ATTRIBUTE_NORETURN=1
           -DUSE_XMLWRITER=1 "-I$source_dir/src")
    /usr/bin/xcrun clang "${flags[@]}" -dynamiclib -install_name '@loader_path/libmobi.dylib' \
        "${sources[@]}" -lz -o "$folder/libmobi.dylib"
    /usr/bin/xcrun clang "${flags[@]}" -DMINIZ_NO_ZLIB_COMPATIBLE_NAMES -c "$source_dir/src/miniz.c" -o "$folder/miniz.o"
    /usr/bin/xcrun clang "${flags[@]}" "$source_dir/tools/mobitool.c" "$source_dir/tools/common.c" \
        "$folder/miniz.o" "$folder/libmobi.dylib" -o "$folder/mobitool"
    libraries+=("$folder/libmobi.dylib")
    tools+=("$folder/mobitool")
done

mkdir -p "$destination/source"
if [[ ${#tools[@]} -eq 1 ]]; then
    cp "${tools[0]}" "$destination/mobitool"
    cp "${libraries[0]}" "$destination/libmobi.dylib"
else
    /usr/bin/xcrun lipo -create "${tools[@]}" -output "$destination/mobitool"
    /usr/bin/xcrun lipo -create "${libraries[@]}" -output "$destination/libmobi.dylib"
fi
/usr/bin/codesign --force --sign - "$destination/libmobi.dylib"
/usr/bin/codesign --force --sign - "$destination/mobitool"
gpl="$project/../kindle/GPL-3.0.txt"
if [[ ! -f "$gpl" ]]; then gpl="$project/../GPL-3.0.txt"; fi
cp "$source_dir/COPYING" "$source_dir/AUTHORS" "$gpl" "$destination/"
cp "$archive" "$project/stage-kindle.sh" "$destination/source/"
