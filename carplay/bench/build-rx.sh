#!/bin/bash
# Cross-compile the receiver on the Linux x86_64 workstation, not on the 512 MB Pi.
set -euo pipefail
cd "$(dirname "$0")"
rev=bc6edae49554f2d0160b18ed18fc7b7376353115
src=$(mktemp -d)
trap 'rm -rf "$src"' EXIT
git -C "$src" init -q
git -C "$src" fetch -q --depth=1 https://github.com/catplay-labs/catplay.git "$rev"
git -C "$src" checkout -q --detach "$rev"
git -C "$src" apply "$PWD/catplay.patch"
mkdir -p "$src/catplay_carplay_rx_gadget/src/bin"
cp bench.rs lg-hid*.bin "$src/catplay_carplay_rx_gadget/src/bin/"
docker run --rm -v "$src:/src:ro" -w /src -v sheldon-bench-cargo:/cargo -v sheldon-bench-target:/target \
    -e CARGO_HOME=/cargo -e CARGO_TARGET_DIR=/target --entrypoint sh sheldon-pi-rx:rebuild -ec '
    cargo build -j6 --locked --release --target aarch64-unknown-linux-gnu -p catplay_carplay_rx_gadget --features usb --bin bench >&2
    cat /target/aarch64-unknown-linux-gnu/release/bench' > "$src/rx"
file "$src/rx" | grep 'ARM aarch64'
install -m 755 "$src/rx" rx
sha256sum rx
