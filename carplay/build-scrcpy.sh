#!/bin/bash
# Run before the ROM build. Requires git, JDK 17 and Android SDK 36 (build-tools 36.0.0).
set -eu
cd "$(dirname "$0")"
here=$PWD
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

git clone -q --depth 1 --branch v5.0.1 https://github.com/Genymobile/scrcpy.git "$work/src"
cd "$work/src"
[[ $(git rev-parse HEAD) == a60891aea193d92e7e5c3942700eca63f9d19a5f ]] || {
    echo 'Unexpected scrcpy revision' >&2; exit 1;
}
git apply "$here/capture/0001-scrcpy-sheldon-gpu.patch"
cd server
BUILD_DIR="$work/build" ./build_without_gradle.sh
jar tf "$work/build/scrcpy-server" | grep -qx classes.dex
install -m 644 "$work/build/scrcpy-server" "$here/prebuilt/scrcpy-sheldon.jar"
