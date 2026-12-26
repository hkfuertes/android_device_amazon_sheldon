#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Put the Android NDK LLVM toolchain and Python 3 on PATH. No ROM build needed.
set -eu
out=${1:-sheldon-mic.pyz}
src=$(dirname "$0")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
armv7a-linux-androideabi33-clang -Wall -Werror -Os -s "$src/bridge.c" -o "$tmp/armeabi-v7a"
aarch64-linux-android33-clang -Wall -Werror -Os -s "$src/bridge.c" -o "$tmp/arm64-v8a"
cp "$src/bridge.py" "$tmp/__main__.py"
python3 -m zipapp "$tmp" -p '/usr/bin/env python3' -o "$out"
