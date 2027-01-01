# Sheldon ARM64 kernel experiment

Experimental Android 13 Car target with an AArch64 kernel, `zygote64_32` and the existing 32-bit Amazon media HALs. TV stays ARM32. The boot-only probe below is distinct from the full multilib build. Do not flash `Image.gz-dtb`.

## Hardware bring-up: multilib Car

One dual-bootloader Sheldon reached Quickstep with the corrected kernel and vendor filenames on top of release 8. With an HDMI dummy, scrcpy 5.0.1 over USB recorded 1280×720 H.264 and Opus while switching between Settings and Home. SurfaceFlinger reported PowerVR Rogue GE8300, GLES 3.2, DDK 1.13@5776728. The MTK encoder and GPU YV12 path were active. This does not validate audible playback, sustained use or a session in a car.

- The TQ loader needs `rgx.sh.22.68.54.30`; it does not fall back to `rgx.sh`. WSEGL opens `gralloc.rogue.so` while Android selects `gralloc.mt8695.so`. For both ABIs the two names must resolve to one file. Installing two identical copies loads separate buffer registries and causes `GrallocIncRef` failures and launcher crashes. The test stick uses hard links; the ROM uses relative symlinks.
- `ged/sheldon_ged.c` provides only the four gralloc-extra metadata operations from MediaTek's GED ABI, not DVFS or event hints. The interface follows `drivers/gpu/mediatek/ged/include/ged_bridge_id.h` from LineageOS `android_kernel_amazon_mt8188` at `c12119cd9b0257cf1212954a152f217c6f30a122`. Compile `ged/check.c` with the API 33 NDK for each ABI and run both on the test device. Both must print `GED_METADATA_OK`.
- TI's legacy Android sync path needs two updates per fence. Cache maintenance must use kernel mappings, not direct user addresses. The MTK ION multimedia heap supplies the required DMA-BUF `vmap` and `vunmap` hooks. Check for `PVRSRV_ERROR_PMR_NO_KERNEL_MAPPING` and `OSCPUCacheInvalidateRangeKM` faults when exercising the UI.

Release 9 required the gralloc hard-link correction above. Do not reinstall the original release 9 ZIP over a corrected device. The ARM32 FairPlay and Widevine services started with `android.hardware.drm@1.1.vendor:32`; protected playback was not tested.

With scrcpy 5.0.1, an animated map and `OMX.MTK.VIDEO.ENCODER.AVC` at 8 Mbps, the corrected stick encoded 59.78 unique fps at 800×480, 59.90 at 1280×720 and 40.82 at 1920×1080 with a 60 fps limit. At 1080p with a 30 fps limit it delivered 29.86 fps. The encoder used `/dev/Vcodec1`. One 1080p60 teardown restarted `media.codec` (`LWProducerListener::onBufferReleased`, HIDL `DEAD_OBJECT`); the subsequent 1080p30 and 800×480 runs closed normally.

## Obtainium

Car includes the unmodified [Obtainium 1.7.6 ARM64 APK](https://github.com/ImranR98/Obtainium/releases/tag/v1.7.6) as a non-privileged app. `carplay/prepare.sh` downloads and verifies the APK and license into ignored `arm64/prebuilt/`. [Corresponding upstream source](https://github.com/ImranR98/Obtainium/tree/9f0bb2c82a4d91361f5c2f709a3f730cd9d39629) is GPLv3; provide the corresponding source when redistributing.

The first owner boot seeds Obtainium's external `files/app_data` as its own UID. It tracks [Cromite](https://github.com/uazo/cromite) (ARM64 browser, **not** WebView) and [Droid-ify](https://github.com/Droid-ify/client) (release APK). Existing entries are not overwritten. Removing a source after setup is respected. Refresh Obtainium before choosing Install; Android may ask to allow installation from this source. Neither app is bundled or installed automatically, and the default browser does not change.

## Minimal Car profile

This branch keeps Trebuchet QuickStep, Jelly and WebView (for browser playback), Gallery, CarLink and both app ABIs. It does not bundle YouTube or Google services. It removes the cellular apps, SecureElement, AudioFX, Eleven, camera extensions, work-profile provisioning and backup apps. Telecom stays for microphone/VoIP support, and CalendarProvider stays for Android's Do Not Disturb event rules.

The Car resource overlay lowers the default cached-process limit from 32 to 12, including empty processes. This is a ceiling, not a reservation or a RAM measurement. DeviceConfig can override it. The existing Go build optimizations and ZRAM remain; `ro.config.low_ram` stays off to preserve overlay permissions and picture-in-picture. Compare `dumpsys meminfo`, `dumpsys activity settings` and `/proc/meminfo` with the full build at the same idle and playback workloads. Check CarLink reconnection and switching back from the browser before drawing conclusions about latency.

## Full Android build

Use a dedicated LineageOS 20 tree and output directory. In addition to the normal Car prerequisites, use the cross-compiler image described below and a local, authorized copy of the Nokia Wasp Android 11 vendor files matching `wasp.sha256` (reference revision `2a7b0a680ac81c2e75c70a61adb3d5ffd00bd15b`). The manifest uses paths relative to the dump root. No vendor files are committed or licensed for redistribution by this project.

```sh
# From the root of the dedicated LineageOS tree:
device=device/amazon/sheldon
work=$(mktemp -d)
"$device/arm64/build.sh" kernel/amazon/mt8695 "$work/kernel" rogue
python3 "$device/arm64/stage.py" "$work/kernel" /path/to/wasp-dump
patch=$(realpath "$device/arm64/amazonlog.patch")
git -C hardware/amazon apply --reverse --check "$patch" 2>/dev/null || git -C hardware/amazon apply "$patch"
# TWRP is ARM32. The gatekeeper, keymaster and memtrack services also
# load ARM32-only HALs in-process. Apply these only to the dedicated tree.
for patch in "$device/arm64/"{twrp-updater,hal-services,media64}.patch; do
    git apply --reverse --check "$patch" 2>/dev/null || git apply "$patch" || exit 1
done
"$device/carplay/prepare.sh"
source build/envsetup.sh
lunch lineage_sheldon_car-userdebug
mka bacon -j8
python3 "$device/arm64/check-minimal.py" "$ANDROID_PRODUCT_OUT"/obj/PACKAGING/target_files_intermediates/lineage_sheldon_car-target_files-*.zip
```

The `rogue` build uses TI 1.13@5776728, the pinned Sheldon Linux profile and Amazon's 4.4 MFG power, frequency and thermal code. It does not use mainline's direct register initialization. GPU active power management remains disabled for initial diagnostics. The 32-bit donor GPU client has a separate `libdprogue_mtk.so` dependency because MediaTek OMX needs the original `libdpframework.so` ABI. The matched firmware, shaders, EGL, GLES and gralloc are staged under ignored `arm64/prebuilt/`. CarLink 1.1.0 uses the original signed ARM64 APK with twelve matching JNI libraries under `lib/arm64`. CatPlay targets `aarch64-linux-android` API 33 and starts the primary 64-bit `app_process` with `/system/lib64/libcarplay_gpu.so`. Android media, DRM framework and CAS services run in 64-bit processes. The vendor OMX and audio services and the legacy DRM HAL remain 32-bit to load their proprietary plugins. This is a lab image; the existing Car userdebug ADB settings are not suitable for an untrusted network.

`arm64/boot.mk` saves a non-Magisk `boot.img.stock` and applies Magisk 31.1 for `arm64-v8a` to the boot ramdisk only. Each image gets its own appended DTB initrd range based on the actual compressed ramdisk length. Do not reuse the stock DTB unchanged for the larger Magisk ramdisk. The recovery image does not get Magisk. An ARM64 boot image alone is not a multilib upgrade. Verify the complete block OTA, including both zygotes and the ARM64 modules, before any hardware test.

## Build and static checks

Use a local `amazon-oss/android_kernel_amazon_mt8695` Git checkout containing `c256543c13d2e2f235aa1ae4562ff8724b90dab6`. Only that commit is exported; local modifications are not read. On a Linux host with Git, GNU tar, authenticated GitHub CLI, Docker and Python 3, run from this device repository:

```sh
work=$(mktemp -d /var/tmp/mt8695.XXXXXX)
arm64/build.sh /path/to/android_kernel_amazon_mt8695 "$work/build"
python3 arm64/check.py "$work/build"
```

The build uses the local `sheldon-debian-kernel` image (GCC 14, `aarch64-linux-gnu-`, make, bc, flex and bison). The Android GCC 4.9 prebuilt is rejected by this kernel for ARM64. Before starting the network-isolated compiler, the script fetches two missing source files at pinned revisions and checks their hashes: MediaTek ARMv8 cache maintenance from the Lenovo MT8167S 4.4 tree and the PowerVR ARM64 OS implementation from the MT8167 1.10 DDK tree. No Nokia binaries are needed at this stage.

`SHELDON_ARM64_OK` checks the kernel configuration, linked symbols, ARM64 Image header, appended board DTB, decompression size and six ARM64 module headers and releases. The board reuses the ARM DTS, including the three existing Car patches. The old diagnostic OSD plane dump cannot safely represent a 64-bit pointer and is disabled on ARM64. Some vendor GCC diagnostics remain warnings; compilation is not a runtime safety check.

## Results and remaining gates

- After the ARM64 RAM console correction: `out/arch/arm64/boot/Image.gz-dtb` 8,503,778 bytes, image footprint 20,803,584 bytes. The 40,916-byte DTB matches the existing Car build before boot-specific fixups. These sizes may vary by toolchain and build metadata.
- Both MT8695 codec compat handlers, Binder, ION and the Amazon 1.10 PowerVR driver linked. A separate cross-compile compared 58 size, alignment and field-offset values between ARM32 ION structures and their ARM64 compat mirrors. No ioctl, OMX, GPU, USB or hardware boot test has run.
- Never load ARM32 `.ko` files on an ARM64 kernel. The six rebuilt modules remain outside the first boot probe. The current `/vendor/lib/modules` belongs to the ARM32 ROM. Plan the first hardware test with an HDMI dummy for USB ADB, not a CarPlay session.
- Do not mix the Nokia 1.13 runtime with the Amazon 1.10 driver. A matching kernel driver, firmware and 32/64-bit graphics userspace must be validated together before enabling Android multilib. An ARM64 kernel alone cannot run ARM64 APKs on the current system.

## Android first-stage probe

Use the unmodified `boot.img.stock` from the matching Car build, not the Magisk-patched OTA image. Put the LineageOS 20 host `mkbootimg` and `unpack_bootimg` on PATH. The host needs GNU cpio and QEMU system emulation (tested with 10.0.13); `fdtget` and `fdtput` run in the same Docker image as above.

```sh
export PATH="$ANDROID_BUILD_TOP/out/host/linux-x86/bin:$PATH"
python3 arm64/boot.py "$work/build" "$ANDROID_PRODUCT_OUT/boot.img.stock" "$work/boot.img"
python3 arm64/smoke.py "$work/build" "$work/boot.img"
```

`boot.py` preserves the XZ ramdisk and 32-bit Android init. It uses the ARM64 selector, load address `0x46080000`, original tags address `0x54000000` and ramdisk address `0x55000000`. Only the packaged DTB drops the conflicting `initrd=0x44000000,0x600000` and sets the actual `/chosen/linux,initrd-{start,end}` range. The result is a plain Android v1 image. No loader, recovery, system, vendor, app or Magisk installation is performed.

The initial emulation found an ARM64 alignment fault in `ram_console_early_init`: Device memory does not allow the DRAM log's unaligned accesses. With the DRAM mapping changed to Normal non-cacheable, `QEMU_FIRST_STAGE_OK` confirms four emulated Cortex-A53 CPUs and execution of Android 13 ARM32 init up to the wait for `system` and `vendor`. A separate temporary static AArch64 PID 1 also logged a marker and successfully executed the same ARM32 init.

QEMU loads the decompressed kernel and ramdisk directly using its own virtual board and boot addresses. Five board-only initcalls are omitted **in the virtual machine only**. This does not test the physical loader, MediaTek firmware, DRAM layout, onboard storage, or Android second stage. Successful emulation does not establish that a particular stick has a dual-capable loader.

## TWRP probe and fallback

```sh
python3 arm64/twrp.py "$work/build" "$ANDROID_PRODUCT_OUT/boot.img.stock" \
    /path/to/matching-sheldon-car-ota.zip "$work/twrp"
(cd "$work/twrp" && sha256sum -c SHA256SUMS)
```

Use a trusted OTA: its ARM32 updater runs in recovery. Packaging repeats the first-stage test and checks that the OTA kernel matches the stock image. Each ZIP targets only `boot` on `sheldon` and verifies the written 4 KiB blocks before recovery reapplies its wrapper. The ZIPs do not touch recovery, the bootloader, system, vendor or userdata. They require a working Sheldon amonet TWRP and an already dual-capable loader. The device assertion cannot identify the installed loader.

- `sheldon-arm64-probe.zip`: experimental AArch64 kernel with 32-bit Android init. Use an HDMI dummy before power-on to select USB ADB, not CarPlay. Do not expect 64-bit APK support.
- `sheldon-arm32-stock.zip`: the matching original ARM32 stock boot image, zero-padded to the readback block boundary if needed. No Magisk. This does **not** restore an existing customized boot image.

Before hardware testing, confirm the serial and save an independent, verified backup of the stick's current boot partition. Keep it off-device along with a tested recovery entry method. The offline installer check ran the real updater under QEMU user emulation against an isolated regular file. It refused an unknown device; with the device property simulated as `sheldon`, both writes and readbacks passed. This check does not exercise recovery wrapping or boot.
