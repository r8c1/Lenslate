#!/bin/bash
# Fetch Sparkle's official macOS binary distribution, including the CLI tools.
set -euo pipefail
cd "$(dirname "$0")/.."
version=2.11.0
digest=34940e60a4f8a0b1c3bcbb8a6ecc15a0708b55d0b667e9a3bfc732df354bb89e
dir="$PWD/.build/Sparkle-$version"
archive="$dir.tar.xz"
mkdir -p .build
if [[ ! -f "$archive" ]]; then
    tmp="$(mktemp "$PWD/.build/sparkle-archive.XXXXXXXX")"
    curl -q -fsSL --proto '=https' --retry 3 \
        "https://github.com/sparkle-project/Sparkle/releases/download/$version/Sparkle-$version.tar.xz" -o "$tmp"
    echo "$digest  $tmp" | shasum -a 256 -c - >&2
    mv "$tmp" "$archive"
fi
echo "$digest  $archive" | shasum -a 256 -c - >&2
if [[ ! -f "$dir/.ready" ]]; then
    work="$(mktemp -d "$PWD/.build/sparkle-tools.XXXXXXXX")"
    tar -xf "$archive" -C "$work"
    test -x "$work/bin/generate_appcast"
    test -d "$work/Sparkle.framework"
    touch "$work/.ready"
    mv "$work" "$dir"
fi
# Recheck the cached executables that access the release key.
(
    cd "$dir"
    shasum -a 256 --quiet -c - <<'HASHES'
c37679f98d9121981cf7b2d18592fdc8b44931bffa604acf10c9e11791b6222e  bin/generate_keys
3338899b79b5f6794614e97ef776e7321ab550ffaf2e53fd483057bc8090ecd4  bin/generate_appcast
HASHES
)
printf '%s\n' "$dir"
