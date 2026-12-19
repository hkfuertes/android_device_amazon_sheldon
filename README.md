# LineageOS 20 for Amazon Fire TV Stick (Sheldon)

| Product | UI | USB |
| --- | --- | --- |
| `lineage_sheldon` | Android TV, stock HDMI composer | Android USB |
| `lineage_sheldon_car` | Headless touch display, scrcpy GPU capture | Wired CarPlay with `g_iphone` and `0x51` role switch |

Car uses CatPlay, not USBMUX or OkCarLink. It starts as a USB device, then
becomes the host and uses the head unit's NCM interface. The included CarLink
Android app is separate from this USB transport.

Car uses Android 13's AIDL hostapd and supplicant with the MediaTek chip HAL.
Its default Wi-Fi country is Spain (`ro.boot.wificountrycode=ES` in
`lineage_sheldon_car.mk`); set the correct country for your location.

Car uses the last six serial characters for its hostname (`sheldon-123abc`),
device and Bluetooth names (`Sheldon-123ABC`) and default hotspot SSID.
The suffix can be visible on local networks. The first migration keeps a
custom hotspot SSID and password. Wi-Fi Direct naming stays with Android
and CarLink.

For wireless CarLink, choose **one** of these modes:

- **Wi-Fi Direct:** leave the hotspot off. In CarLink, enable advanced settings
  and select Connection → CarPlay → Wi-Fi Direct channel → Automatic, 5 GHz.
  Channel 36 is also available. Direct can keep the stick on a Wi-Fi network.
- **Car hotspot:** configure a WPA2 hotspot in Android, select the 5 GHz band,
  enable it, and enter the same network name and password in CarLink. The
  MT7663 disconnects the Wi-Fi client while hosting the AP. This is a local
  link, not an Internet uplink. Android can fall back to 2.4 GHz.

During early CarPlay sessions the transmitter loops three pre-encoded H.264
frames at 800×480, 1024×600, 1280×720 or 1920×1080. Other sizes wait for
Android. After boot, scrcpy supplies both the display and playback audio.
The Car-only input HAL exposes a built-in microphone. Reading it requests
24 kHz mono duplex audio; standby restores 48 kHz stereo. No head unit means
silence. This path still needs testing with a physical microphone.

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
36.0.0 (`ANDROID_HOME`). The preparation script applies `carplay/0001`–`0007`
and builds the patched scrcpy server for display and playback audio capture. The ARM32
CatPlay daemon is already included. Run preparation again after a sync.

```sh
device/amazon/sheldon/carplay/prepare.sh
source build/envsetup.sh
lunch lineage_sheldon_car-userdebug
mka bacon -j8
```

See the [Raspberry Pi 3A+ receiver guide](carplay/bench/README.md) for the
physical USB bench. A successful build does not verify a head unit's USB role
switch, display, touch or audio.
