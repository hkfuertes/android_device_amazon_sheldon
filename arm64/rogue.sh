#!/bin/bash
# Replace only the KMD inside the private kernel worktree prepared by build.sh.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
cd "${1:?Expected the private build work directory}"
test -f sheldon.config && test -d g_iphone && test ! -e k44/.git || exit 1
up=177f923c5ec81132355e6ebefb71d25149356f58
git clone --quiet --single-branch --depth=1 --branch 1.13-5776728/linux-k5.10 \
    https://git.ti.com/git/graphics/ti-img-rogue-driver.git ti
test "$(git -C ti rev-parse HEAD)" = 56d85a61716d1639825aa78372350a267e87db7a
mkdir rogue
git -C ti archive HEAD | tar -xf - -C rogue
mkdir rogue/profile
fetch() {
    gh api "repos/hkfuertes/sheldon-debian/contents/examples/gpu/rogue-1.13/$1?ref=$up" \
        -H 'Accept: application/vnd.github.raw+json' > "rogue/profile/$1"
    test "$(git hash-object "rogue/profile/$1")" = "$2"
}
fetch config_kernel.h c8c0c83803f5a2856fdb80bcbe6444b263517ca7
fetch config_kernel.mk d9217ecff77e31a3d05dd7e309daf64e9a468cba
fetch linux-7.2.patch 6764ea23123f2dd4b91404a2a2533216583c3887
# Use the platform definitions but keep the vendor power, IRQ and clock paths.
git -C rogue apply --no-index --include=Kbuild --include='services/system/rogue/rgx_mt8695/*' profile/linux-7.2.patch
old=k44/drivers/gpu/img-rogue
cp "$old/Kconfig" rogue/
cp "$old"/services/system/rgx_mt8695/mtk_{gpu_misc.c,gpu_misc.h,gpu_thermal.c,gpu_thermal.h,mfg.c,mfg.h,mfg_counter.c,mfg_counter.h} \
   rogue/services/system/rogue/rgx_mt8695/
git -C rogue apply --no-index "$here/rogue-4.4.patch"
mv "$old" amazon-rogue
mv rogue "$old"
# 4.4 uses legacy Android sync (two updates per fence, see TI core.mk).
cp "$here/ged/sheldon_ged.c" k44/drivers/gpu/
echo 'obj-$(CONFIG_ROGUE_GE8300) += sheldon_ged.o' >> k44/drivers/gpu/Makefile
