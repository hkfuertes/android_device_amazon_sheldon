#!/bin/bash
# Prepare a dedicated LineageOS 20 Car tree. Never run from a make rule.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
cd "$here/../../../.."
test -f build/envsetup.sh || { echo 'Expected device/amazon/sheldon in a LineageOS tree' >&2; exit 1; }

apply() {
    local tree=$1 patch=$here/$2.patch
    if ! git -C "$tree" apply --check --reverse "$patch" 2>/dev/null; then
        git -C "$tree" apply "$patch"
    fi
}

apply kernel/amazon/mt8695 0001-mt8695-quiet-venc
apply kernel/amazon/mt8695 0005-mt8695-usb2-discth
apply frameworks/av 0002-mt8695-avc-high
apply frameworks/base 0003-sheldon-scrcpy-gpu
apply frameworks/av 0004-mt8695-codec2-ion
apply kernel/amazon/mt8695 0006-sheldon-hdmi-cap
apply frameworks/base 0007-sheldon-no-battery
apply external/wpa_supplicant_8 0008-sheldon-wifi-country
apply packages/modules/Wifi 0009-sheldon-softap-channels
apply frameworks/base 0010-sheldon-car-touchscreen

# Keep the signed APK and license outside Git. Reuse verified offline copies.
obtainium="$here/../arm64/prebuilt"
mkdir -p "$obtainium"
fetch() {
    local file="$obtainium/$1"
    if [[ ! -f $file ]]; then
        wget -q -O "$file.part" "$2"
        echo "$3  $file.part" | sha256sum -c -
        mv "$file.part" "$file"
    else
        echo "$3  $file" | sha256sum -c -
    fi
}
fetch Obtainium.apk https://github.com/ImranR98/Obtainium/releases/download/v1.7.6/app-arm64-v8a-release.apk \
    0e15ab30650e7b6ef9166e2b81cc09251009fb2430b8544c9d78fdd4819c9010
fetch Obtainium-LICENSE.txt https://raw.githubusercontent.com/ImranR98/Obtainium/9f0bb2c82a4d91361f5c2f709a3f730cd9d39629/LICENSE.txt \
    3972dc9744f6499f0f9b2dbf76696f2ae7ad8af9b23dde66d6af86c9dfb36986

# PackageManager does not extract JNI from a bundled system APK.
unzip -joq "$here/carlink/CarLink.apk" 'lib/arm64-v8a/*.so' -d "$here/carlink/jni/arm64"

jar=$here/prebuilt/scrcpy-sheldon.jar
if [[ ! -s $jar || $here/capture/0001-scrcpy-sheldon-gpu.patch -nt $jar ]]; then
    "$here/build-scrcpy.sh"
fi
