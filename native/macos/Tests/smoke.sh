#!/bin/bash
set -euo pipefail

tests="$(cd "$(dirname "$0")" && pwd)"
project="$(cd "$tests/.." && pwd)"
if [[ -z "${SEAREADER_SCRATCH:-}" ]]; then
    exec "$project/../../scripts/with-scratch.sh" "$tests/smoke.sh" "$@"
fi
work="$(mktemp -d "${TMPDIR:-/tmp}/seareader-smoke.XXXXXXXX")"
server=""
cleanup() {
    if [[ -n "$server" ]]; then
        kill "$server" 2>/dev/null || true
        wait "$server" 2>/dev/null || true
    fi
    rm -rf "$work"
}
trap cleanup EXIT
python3 "$tests/rss_fixtures.py" "$work" &
server="$!"
for _ in {1..50}; do
    [[ -f "$work/port" ]] && break
    sleep 0.1
done
port="$(cat "$work/port")"
export SEAREADER_APPLE_EPUB_EXCHANGE_FIXTURES="$project/../tests/FormatFeed/epub-exchange"
if [[ -n "${SEAREADER_FORMAT_FIXTURES:-}" && -z "${SEAREADER_KINDLE_TOOL:-}" ]]; then
    "$project/stage-kindle.sh" "$work/Kindle" "${SEAREADER_TEST_ARCH:-$(uname -m)}"
    export SEAREADER_KINDLE_TOOL="$work/Kindle/mobitool"
fi
sources=()
for file in "$project"/Sources/*.swift; do
    [[ "$file" == */SeaReaderApp.swift ]] || sources+=("$file")
done
xcrun swiftc -DSEAREADER_FORMAT_TEST -swift-version 5 -target "${SEAREADER_TEST_ARCH:-$(uname -m)}-apple-macosx14.0" \
    "${sources[@]}" "$tests"/*Tests.swift -lz -lsqlite3 -o "$work/smoke"
"$work/smoke" "$work" "http://127.0.0.1:$port/"
