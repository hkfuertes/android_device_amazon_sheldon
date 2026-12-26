#!/bin/bash
# Build outside the Android tree. Does not package or flash a boot image.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
base=c256543c13d2e2f235aa1ae4562ff8724b90dab6
work=$(realpath -m "${2:?Usage: build.sh KERNEL_GIT_TREE NEW_WORK_DIR}")
mkdir "$work"
git -C "$1" archive "$base" | tar -x -C "$work" --one-top-level=k44
cp -r "$here"/../carplay/{g_iphone,hid_multitouch} "$work/"
cp "$here/sheldon.config" "$work/"
cd "$work/k44"
git apply --no-index "$here"/../carplay/{0001-mt8695-quiet-venc,0005-mt8695-usb2-discth,0006-sheldon-hdmi-cap}.patch "$here/mt8695.patch"

# Amazon omitted the ARM64 implementations. Preserve their license headers.
donor() {
    gh api "repos/deadman96385/android_kernel_lenovo_$1/contents/$3?ref=$2" \
        -H 'Accept: application/vnd.github.raw+json' > "$4"
    echo "$5  $4" | sha256sum -c -
}
donor mt8167s a9e681a8e4aa612733df79acc360c730f9f791f0 arch/arm64/mm/cache-mtk-v8.S \
    drivers/misc/mediatek/cmo/cache-mtk-v8.S 51da301d49e98691c214f8387ad903349ec52d10306a9b93c9cb495797b437cd
case ${3:-amazon} in
    rogue) bash "$here/rogue.sh" "$work" ;;
    amazon) donor mt8167 ce21b321791b345354a9ecd559b924658da6754a \
        drivers/misc/mediatek/gpu/gpu_rgx/m1.10ED5051533/services/server/env/linux/osfunc_arm64.c \
        drivers/gpu/img-rogue/services/server/env/linux/osfunc_arm64.c 8cd735a50ed1d9a2ee9d79512282cb02f4afaaf7711d179603e936737c527168 ;;
    *) echo 'Expected amazon or rogue' >&2; exit 2 ;;
esac

docker run --rm --network none --user "$(id -u):$(id -g)" -v "$work:/w" -w /w/k44 \
    --entrypoint bash sheldon-debian-kernel -ec '
    export ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- HOSTCFLAGS=-fcommon
    mkdir /w/out
    scripts/kconfig/merge_config.sh -m -O /w/out arch/arm/configs/mt8695_defconfig \
        arch/arm/configs/amazon/sheldon.config /w/sheldon.config
    make O=/w/out olddefconfig
    make O=/w/out -j6 Image.gz-dtb modules
    for module in g_iphone hid_multitouch; do
        make O=/w/out -j10 M=/w/$module modules
    done'
python3 "$here/check.py" "$work"
