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
apply kernel/amazon/mt8695 0011-mtu3-single-disconnect

# PackageManager does not extract JNI from a bundled system APK.
unzip -joq "$here/carlink/CarLink.apk" 'lib/armeabi-v7a/*.so' -d "$here/carlink/jni"

jar=$here/prebuilt/scrcpy-sheldon.jar
if [[ ! -s $jar || $here/capture/0001-scrcpy-sheldon-gpu.patch -nt $jar ]]; then
    "$here/build-scrcpy.sh"
fi
