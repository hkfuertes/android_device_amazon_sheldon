# LineageOS 20 for Amazon Fire TV Stick (Sheldon)

| Product | UI | USB |
| --- | --- | --- |
| `lineage_sheldon` | Android TV, stock HDMI composer | Android USB |
| `lineage_sheldon_car` | Headless touch display, native AVC capture | Wired CarPlay with `g_iphone` and `0x51` role switch |

Car defaults to CatPlay: it starts as a USB device, then becomes the host
and uses the head unit's NCM interface. This experimental branch also offers
[OkCarLink USBMUX](carplay/okcarlink/README.md) for receivers that stay in host
mode. The bundled CarLink Android app is separate from either USB backend.

**Car userdebug is a lab image:** it includes Magisk and unauthenticated root
ADB, potentially on TCP 5555. Keep it off untrusted networks. CarPlay takes
over the USB port by default. For PC setup, attach an HDMI dummy before
powering on and connect via USB with `scrcpy`. The dummy selects USB ADB, not
HDMI output. Remove it and power-cycle to return to CarPlay. Keep recovery
access available.

## Build

Start with a synced `lineage-20.0` LineageOS tree and Git LFS. Use separate
source trees for TV and Car. Both products write to `out/target/product/sheldon`;
Car also patches the kernel and Android frameworks. A different `OUT_DIR` alone
does not isolate those source changes.

From the LineageOS root, install the [local manifest](sheldon.xml) into
`.repo/local_manifests/sheldon.xml` and sync. It targets this fork's
`lineage-20.0` branch. Before the PR merges, change **only the device project**
revision to `lineage-20.0-carplay`.

```sh
repo sync -c --no-tags -j4
(cd external/chromium-webview/prebuilt/arm && git lfs pull)
```

### TV

Use the unmodified kernel and frameworks. No CarPlay preparation is needed.

```sh
source build/envsetup.sh
lunch lineage_sheldon-userdebug
mka bacon -j8
```

### Car

Before sourcing `envsetup.sh`, provide JDK 17 and Android SDK 36 with build-tools
36.0.0 (`ANDROID_HOME`). The preparation script applies `carplay/0001`–`0008`
and builds the patched scrcpy server for audio and fallback capture. The ARM32
CatPlay daemon is already included. The [OkCarLink build](carplay/okcarlink/README.md#build)
requires a previously built ARM32 tree and the NDK image. Run preparation again after a sync.

```sh
device/amazon/sheldon/carplay/prepare.sh
ANDROID_BUILD_TOP=$PWD device/amazon/sheldon/carplay/okcarlink/build.sh
source build/envsetup.sh
lunch lineage_sheldon_car-userdebug
mka bacon -j8
```

See the [Raspberry Pi 3A+ receiver guide](carplay/bench/README.md) for the
physical USB bench. A successful build does not verify a head unit's USB role
switch, display, touch or audio.
