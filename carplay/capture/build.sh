#!/bin/bash
# Standalone host build after mka bacon. Does not install anything on the device.
set -eu
cd "$(dirname "$0")"
top=${ANDROID_BUILD_TOP:?set ANDROID_BUILD_TOP to the LineageOS 20 tree}
out=${OUT_DIR:-$top/out}
[[ $out = /* ]] || out=$top/$out
sdk=$top/prebuilts/sdk/33/public/android.jar
framework=$out/soong/.intermediates/frameworks/base/framework-minus-apex/android_common/turbine-combined/framework-minus-apex.jar
jdk=$top/prebuilts/jdk/jdk11/linux-x86/bin
dest=$(mktemp -d)
armv7a-linux-androideabi33-clang++ -O3 -Wall -Werror -fPIC -shared -static-libstdc++ \
    gpu.cpp -o "$dest/libgpu.so" -lEGL -lGLESv3 -landroid
"$jdk/javac" --release 8 -cp "$framework:$sdk" -d "$dest" Grab.java
"$jdk/java" -cp "$out/host/linux-x86/framework/d8.jar" com.android.tools.r8.D8 \
    --min-api 29 --lib "$sdk" --output "$dest/grab.jar" "$dest/Grab.class"
echo "$dest"
