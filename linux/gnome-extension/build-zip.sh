#!/bin/sh
set -eu

source_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
output=${1:-"$source_dir/../../build/ubuntu-gnome/claude-pet@agent-desktop-pet.local.shell-extension.zip"}
case "$output" in
    /*) ;;
    *) output="$PWD/$output" ;;
esac
mkdir -p -- "$(dirname -- "$output")"
scratch=$(mktemp -d "$(dirname -- "$output")/.claude-pet-zip.XXXXXX")
trap 'rm -f -- "$scratch/extension.zip"; rmdir -- "$scratch"' EXIT

(
    cd "$source_dir"
    zip -q -X "$scratch/extension.zip" metadata.json extension.js physics.js sprites.js log-parser.js log-watcher.js
)
mv -f -- "$scratch/extension.zip" "$output"
printf '%s\n' "$output"
