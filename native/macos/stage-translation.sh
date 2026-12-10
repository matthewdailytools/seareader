#!/bin/bash
set -euo pipefail

if [[ $# -lt 1 || $# -gt 2 || -z "${1:-}" ]]; then
    printf 'Usage: %s <local-worker directory> [arm64|x64]\n' "$0" >&2
    exit 2
fi

root="$(cd "$(dirname "$0")/../.." && pwd)"
architecture="${2:-$(uname -m)}"
version="26.13.1"
case "$architecture" in
    arm64) checksum=aec2514ea1ceb2ba52455e9ec65986f6749a06dd759e5db2a72e6889668c9735 ;;
    x64|x86_64)
        architecture=x64
        checksum=82bb96078a24ca50b9c9a38f2379e6be6d87171fcd400fc14c8934b3bce96e2f ;;
    *) printf 'Unsupported architecture: %s\n' "$architecture" >&2; exit 2 ;;
esac

worker="$1"
destination="$worker/$architecture"
if [[ -e "$destination" || -L "$destination" ]]; then
    printf 'Worker directory already exists: %s\n' "$destination" >&2
    exit 1
fi

wrapper="$root/scripts/with-scratch.sh"
script="$root/native/macos/stage-translation.sh"
if [[ -z "${SEAREADER_SCRATCH:-}" ]]; then
    exec "$wrapper" "$script" "$@"
fi

publish_root="$worker"
while [[ ! -d "$publish_root" ]]; do
    publish_root="$(dirname -- "$publish_root")"
done
# A directory rename needs staging on the destination volume.
if [[ "$(stat -Lf '%d' "$SEAREADER_SCRATCH")" != "$(stat -Lf '%d' "$publish_root")" ]]; then
    exec "$wrapper" --publish-in "$publish_root" "$script" "$@"
fi

cache="${XDG_CACHE_HOME:-$HOME/Library/Caches}/SeaReaderBuild"
temporary="$(mktemp -d "$SEAREADER_SCRATCH/translation.XXXXXXXX")"
trap 'rm -rf -- "$temporary"' EXIT

name="node-v$version-darwin-$architecture"
archive="$cache/$name.tar.gz"
valid_archive() {
    [[ -f "$1" ]] && [[ "$(shasum -a 256 "$1" | cut -d ' ' -f 1)" == "$checksum" ]]
}
if ! valid_archive "$archive"; then
    if ! "$wrapper" --publish-in "$cache" /bin/bash -s -- "$archive" "$version" "$name" "$checksum" <<'BASH'
set -euo pipefail
archive="$1"
version="$2"
name="$3"
checksum="$4"
download="$SEAREADER_SCRATCH/node.tar.gz"
for distribution in https://cdn.npmmirror.com/binaries/node https://nodejs.org/dist; do
    if curl -fLsS --max-time 150 "$distribution/v$version/$name.tar.gz" -o "$download" &&
        [[ "$(shasum -a 256 "$download" | cut -d ' ' -f 1)" == "$checksum" ]]; then
        exec python3 -B -c 'import os, sys; os.replace(sys.argv[1], sys.argv[2])' "$download" "$archive"
    fi
done
exit 1
BASH
    then
        printf 'Could not cache a verified Node.js distribution.\n' >&2
        exit 1
    fi
fi
tar -xzf "$archive" -C "$temporary"
node_runtime="$temporary/$name"
node="$node_runtime/bin/node"
npm="$node_runtime/lib/node_modules/npm/bin/npm-cli.js"

# A universal build may run on an arm64 host without Rosetta. Use the host's
# Node to stage dependencies and package the target's verified Node runtime.
if [[ "$(uname -m)" == arm64 && "$architecture" == x64 ]] ||
   [[ "$(uname -m)" == x86_64 && "$architecture" == arm64 ]]; then
    node="$(command -v node)"
fi

stage="$temporary/local-worker"
mkdir -p "$stage/native/worker"
"$node" "$root/native/macos/translation-lock.mjs" "$root/package-lock.json" "$stage" "$architecture"
(
    cd "$stage"
    "$node" "$npm" ci --omit=dev --ignore-scripts --no-audit --no-fund --logs-dir "$temporary/npm-logs" \
        --cpu "$architecture" --os darwin
)

cp "$node_runtime/bin/node" "$stage/node"
cp "$node_runtime/LICENSE" "$stage/Node-LICENSE"
cp -R "$root/native/worker/licenses" "$stage/licenses"
for file in translate.mjs translation.mjs translation-models.mjs translation-worker.mjs; do
    cp "$root/native/worker/$file" "$stage/native/worker/$file"
done

onnx_bins="$stage/node_modules/onnxruntime-node/bin/napi-v6"
if [[ -d "$onnx_bins" ]]; then
    find "$onnx_bins" -mindepth 1 -maxdepth 1 -type d ! -name darwin -exec rm -rf {} +
    find "$onnx_bins/darwin" -mindepth 1 -maxdepth 1 -type d ! -name "$architecture" -exec rm -rf {} +
fi

binding="$onnx_bins/darwin/$architecture/onnxruntime_binding.node"
if [[ ! -f "$binding" ]]; then
    printf 'Missing ONNX runtime for %s.\n' "$architecture" >&2
    exit 1
fi
if [[ "$node" == "$node_runtime/bin/node" ]] ||
   { [[ "$architecture" == x64 ]] && /usr/bin/arch -x86_64 /usr/bin/true >/dev/null 2>&1; }; then
    (
        cd "$stage"
        ./node --input-type=module -e 'await import("@huggingface/transformers")'
    )
fi
mkdir -p -- "$worker"
python3 -B - "$stage" "$destination" <<'PY'
import ctypes
import os
import sys

source, destination = sys.argv[1:]
rename_exclusive = 0x00000004  # Darwin RENAME_EXCL
rename = ctypes.CDLL(None, use_errno=True).renamex_np
rename.argtypes = (ctypes.c_char_p, ctypes.c_char_p, ctypes.c_uint)
rename.restype = ctypes.c_int
if rename(os.fsencode(source), os.fsencode(destination), rename_exclusive) != 0:
    raise SystemExit(f"Could not publish translation worker {destination}: {os.strerror(ctypes.get_errno())}")
PY
