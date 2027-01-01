#!/bin/bash
set -euo pipefail
rev=388ffb2eb7d3ba39d9c6b39272f2d6a47b1dc454
out="$PWD/Vendor/TinyASR"
mkdir -p "$out"
if [[ -s "$out/libtinyasr.a" && "$(cat "$out/version" 2>/dev/null || true)" == "$rev" ]]; then exit 0; fi
if ! command -v cargo >/dev/null; then echo 'Install stable Rust (cargo) to build TinyASR.' >&2; exit 1; fi
repo="${TINYASR_SOURCE:-$PWD/.build/tiny-src-$rev}"
if [[ ! -d "$repo/.git" ]]; then
    git init -q "$repo"
    git -C "$repo" remote add origin https://github.com/dkaraush/tinyasr.git
    git -C "$repo" sparse-checkout set src include
    git -C "$repo" fetch --filter=blob:none --depth=1 origin "$rev"
    git -C "$repo" checkout --detach FETCH_HEAD
fi
test "$(git -C "$repo" rev-parse HEAD)" = "$rev"
for header in tinyasr.h tinylid.h; do cmp "$repo/include/$header" "Sources/TinyASR/$header"; done
(cd "$repo" && cargo build --release --offline --features c-api)
cp "$repo/target/release/libtinyasr.a" "$out/"
echo "$rev" > "$out/version"
