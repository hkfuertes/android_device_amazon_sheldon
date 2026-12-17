#!/bin/bash
# Build against an existing LineageOS 20 ARM32 tree and the CarPlay NDK image.
set -euo pipefail
cd "$(dirname "$0")"
top=$(realpath "${ANDROID_BUILD_TOP:?set ANDROID_BUILD_TOP to the built LOS20 tree}")
ref=14166e37fa81da287e81fa94b80f59536ec2393f
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
src=${OKCAR_SRC:-$tmp/upstream}
if [ -z "${OKCAR_SRC:-}" ]; then
    git clone --quiet --no-checkout https://github.com/Enthlinn/OkCarLink.git "$src"
fi
git -C "$src" archive "$ref" | tar -x -C "$tmp"
git -C "$tmp" apply "$PWD/arm32.patch"
TREE="$top" JH="$top/prebuilts/jdk/jdk17/linux-x86" D8_JAR="$top/prebuilts/r8/r8.jar" bash "$tmp/tools/build-daemon.sh"
test -s "$tmp/build/okcar-link.dex"
docker run --rm --user "$(id -u):$(id -g)" -v "$tmp:/src" -v "$top:/los:ro" -w /src \
    sheldon-bionic-test bash -ec '
    cc=armv7a-linux-androideabi33-clang
    "$cc" -O2 -Wl,--build-id -o build/okcar-uinputd native/uinputd/okcar-uinputd.c
    "$cc" -O2 -D_GNU_SOURCE -Wl,--build-id -o build/okcar-ffs-usbmux \
        native/ffs-usbmux/{okcar-ffs-usbmux,lockdown_proto}.c \
        -I/los/external/boringssl/src/include -L/los/out/target/product/sheldon/system/lib -lssl -lcrypto
    llvm-readelf -h build/okcar-ffs-usbmux | grep -q "Machine:.*ARM"'
mkdir -p out
install -m 755 "$tmp"/build/okcar-{uinputd,ffs-usbmux} out/
install -m 644 "$tmp"/build/okcar-link.dex "$tmp"/module/system/usr/idc/okcar-uinput-touch.idc out/
sha256sum out/*
