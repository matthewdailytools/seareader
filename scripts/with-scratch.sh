#!/bin/bash
set -euo pipefail

if [[ "$#" -eq 0 ]]; then
    printf 'Usage: %s command [arguments...]\n' "$0" >&2
    exit 2
fi

scratch="$(mktemp -d "${TMPDIR:-/tmp}/seareader-run.XXXXXXXX")"
trap 'rm -rf -- "$scratch"' EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM
export SEAREADER_SCRATCH="$scratch"
"$@"
