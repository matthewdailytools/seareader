#!/bin/bash
set -euo pipefail
tests="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$tests/../../.." && pwd)"
if [[ -z "${SEAREADER_SCRATCH:-}" ]]; then
    exec "$root/scripts/with-scratch.sh" "$tests/native-roundtrip.sh" "$@"
fi
input="${1:?Windows native fixture directory required}"
work="$(mktemp -d "$SEAREADER_SCRATCH/mac-roundtrip.XXXXXXXX")"
trap 'rm -rf "$work"' EXIT
sources=()
for file in "$tests/../Sources"/*.swift; do
    [[ "$file" == */SeaReaderApp.swift ]] || sources+=("$file")
done
xcrun swiftc -DSEAREADER_FORMAT_TEST -swift-version 5 "${sources[@]}" \
    "$tests/Roundtrip/NativeRoundtripMain.swift" -lz -lsqlite3 -o "$work/roundtrip"
"$work/roundtrip" "$input" "$work"
