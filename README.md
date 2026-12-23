# LineageOS 20 for Amazon Fire TV Stick (Sheldon)

| Product | UI | USB |
| --- | --- | --- |
| `lineage_sheldon` | Android TV, stock HDMI composer | Android USB |
| `lineage_sheldon_car` | Headless touch display, scrcpy GPU capture | Wired CarPlay with `g_iphone` and `0x51` role switch |

Car uses CatPlay, not USBMUX or OkCarLink. It starts as a USB device, then
becomes the host and uses the head unit's NCM interface. The included CarLink
Android app is separate from this USB transport.

Car reports its default display as finger-operated even with no physical
touchscreen. This lets CarLink select touch input for scrcpy and the car's
HID instead of defaulting to rotary focus. To check a new session, look
for `CarPlay primary input=touch` in CarLink's log.

Car uses Android 13's AIDL hostapd and supplicant with the MediaTek chip HAL.
Its default Wi-Fi country is Spain (`ro.boot.wificountrycode=ES` in
`lineage_sheldon_car.mk`); set the correct country for your location.

Car uses the last six serial characters for its hostname (`sheldon-123abc`),
device and Bluetooth names (`Sheldon-123ABC`) and default hotspot SSID.
The suffix can be visible on local networks. The first migration keeps a
custom hotspot SSID and password. Wi-Fi Direct naming stays with Android
and CarLink.

CarLink 1.0.18 defaults to **Car hotspot**. On the first eligible owner boot,
`CarLinkDefaults` copies Android's saved hotspot name and password into
CarLink's private preferences. The official APK stays signed by upstream.
The stock Sheldon hotspot defaults to 5 GHz channel 36; custom SSIDs and
fixed channels are left alone. No password is embedded in the ROM.

- CarLink can start the hotspot when connecting, not at every boot. This
  uses the revocable **Modify system settings** app-op. Hosting disconnects
  the MT7663 Wi-Fi client. This is a local link, not an Internet uplink.
- To keep the stick connected to Wi-Fi, select **Wi-Fi Direct** instead
  and leave the hotspot off. CarLink defaults to **Automatic, 5 GHz** for
  Direct only if no channel preference is saved. This does not fall back
  to 2.4 GHz. To allow both bands, select **Automatic** in Advanced
  settings → Connection → CarPlay → Wi-Fi Direct channel.
- CarPlay calls default to **Sound → Call audio plays as → Media**.
  Android Auto calls still use Bluetooth hands-free.
- The migration preserves other explicit connection modes and existing
  credentials. After changing Android's hotspot, update CarLink's saved
  details too. Clearing CarLink data allows the migration to run again
  on the next boot.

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
