#!/bin/bash
set -euo pipefail

if [[ $# -lt 1 || $# -gt 2 ]]; then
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

destination="$1/$architecture"
if [[ -e "$destination" ]]; then
    printf 'Worker directory already exists: %s\n' "$destination" >&2
    exit 1
fi

cache="${XDG_CACHE_HOME:-$HOME/Library/Caches}/SeaReaderBuild"
mkdir -p "$cache"
temporary="$(mktemp -d "$cache/translation.XXXXXXXX")"
trap 'rm -rf "$temporary"' EXIT

name="node-v$version-darwin-$architecture"
archive="$cache/$name.tar.gz"
valid_archive() {
    [[ -f "$1" ]] && [[ "$(shasum -a 256 "$1" | cut -d ' ' -f 1)" == "$checksum" ]]
}
if ! valid_archive "$archive"; then
    for distribution in https://cdn.npmmirror.com/binaries/node https://nodejs.org/dist; do
        if curl -fLsS --max-time 150 "$distribution/v$version/$name.tar.gz" -o "$temporary/node.tar.gz" &&
            valid_archive "$temporary/node.tar.gz"; then
            mv "$temporary/node.tar.gz" "$archive"
            break
        fi
    done
    if ! valid_archive "$archive"; then
        printf 'Node.js distribution checksum mismatch.\n' >&2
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
"$node" "$npm" ci --prefix "$stage" --omit=dev --ignore-scripts --no-audit --no-fund \
    --cpu "$architecture" --os darwin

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
mkdir -p "$1"
mv "$stage" "$destination"
