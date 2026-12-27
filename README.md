# LineageOS 20 for Amazon Fire TV Stick (Sheldon)

| Product | UI | USB |
| --- | --- | --- |
| `lineage_sheldon` | Android TV, stock HDMI composer | Android USB |
| `lineage_sheldon_car` | Headless touch display, scrcpy GPU capture | Wired CarPlay with `g_iphone` and `0x51` role switch |

Car uses CatPlay, not USBMUX or OkCarLink. It starts as a USB device, then
becomes the host and uses the head unit's NCM interface. The included CarLink
Android app is separate from this USB transport.

Sheldon waits 100 ms after acknowledging `0x51` before switching to host.
To test the previous 1 s delay, set `persist.vendor.carplay.role_delay_ms` to
`1000` and reboot; set it to `100` to restore the new timing. This affects
USB negotiation only, not video, touch latency or the iPhone's display zoom.
The 4.4 gadget port includes CatPlay `04a81c4`, `3611b13`, `6fecf73` and
`765e4d6` from the Buildroot `bcbc40e1` baseline. It keeps Sheldon's MTU3
role backend and the existing Android Rust audio pipeline.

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

[CarLink 1.1.0](https://github.com/F-e-n-y-x/CarLink/tree/v1.1.0) defaults
to **Car hotspot**. On the first eligible owner boot,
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
  For a [two-way desk test](#test-carlink-calls-in-two-terminals), use
  scrcpy for playback and the separate Sheldon microphone script for input.
  Android Auto calls still use Bluetooth hands-free.
- The migration preserves other explicit connection modes and existing
  credentials. After changing Android's hotspot, update CarLink's saved
  details too. Clearing CarLink data allows the migration to run again
  on the next boot.

During early CarPlay sessions the transmitter loops three pre-encoded H.264
frames at 800×480, 1024×600, 1280×720 or 1920×1080. Other sizes wait for
Android. After boot, scrcpy supplies both the display and playback audio.
The Car-only input HAL exposes a built-in microphone. Reading it requests
24 kHz mono duplex audio in car mode; standby restores 48 kHz stereo.
In desk mode, the input is silent unless the microphone script is running.

**Car userdebug is a lab image:** it includes Magisk and unauthenticated root
ADB, potentially on TCP 5555. Keep it off untrusted networks. CarPlay takes
over the USB port by default. For PC setup, attach an HDMI dummy before
powering on and connect via USB with `scrcpy`. The dummy selects USB ADB, not
HDMI output. Remove it and power-cycle to return to CarPlay. Keep recovery
access available.

## Car display scaling

Each connection uses the first advertised display's pixel dimensions and frame
rate (up to 60 FPS). Android scales a 48 dp touch target toward 12 mm, leaving
about 384 dp or more on the short side on typical panels. The LG's 800×480 px,
176×99 mm profile gives 200 dpi (640×384 dp). Missing or implausible physical
sizes fall back to the previous resolution-based scale. Neither the HID
coordinates nor CarLink's separate iPhone interface size are changed.

To tune one screen, take its display UUID from the `auto_dpi` log line, strip
hyphens and lowercase it. For example, on the next connection:

```sh
adb shell setprop persist.vendor.carplay.dpi.3785f012ac40493dab52f2417e822693 180
```

A screen override wins over `persist.vendor.carplay.density` (all screens).
Set an override to `0` to ignore it. The `capture:` log shows the applied
request. In CarLink, try **Large** instead of **Medium** to enlarge the iPhone UI.

## Test CarLink calls in two terminals

Stock scrcpy forwards Android playback to the computer. Its `--audio-source=mic`
option captures **Android's** microphone, not the computer's. The separate
[bridge script](carplay/mic/bridge.py) sends 24 kHz mono PCM16 over ADB to
Sheldon Car's `sheldon.carplay.mic` socket. It does not launch scrcpy, work
on stock Android, or take over the car microphone.

**Setup:** Boot with the HDMI dummy. Wait for Android to finish starting.
Use root adbd over USB or a trusted Wi-Fi connection. Install scrcpy, adb,
Python 3 and FFmpeg on the computer. Replace `SERIAL` in both terminals with
one device ID from `adb devices` (or its connected `IP:port`). Prefer USB if
CarLink will start the hotspot: tethering can drop the Wi-Fi ADB connection.

**Build once** if you don't already have `sheldon-mic.pyz`. From this repo's
root, with the Android NDK LLVM toolchain and Python 3 on `PATH`, run:

```sh
./carplay/mic/build-bridge.sh
```

Only copy `sheldon-mic.pyz` to the test computer. It includes the temporary
[ARMv7 helper](carplay/mic/bridge.c). No ROM rebuild is required.

**Terminal 1 — display, controls and speakers.** Leave this running:

```sh
scrcpy -s SERIAL
```

**Terminal 2 — microphone.** From the directory containing the script:

```sh
python3 sheldon-mic.pyz -s SERIAL
```

For a first test, append `--tone` to the second command instead of opening
an actual microphone. At low volume, run **CarLink → Diagnostics → Test call
audio**. After five seconds you should hear the tone. Press Ctrl+C in
terminal 2, run the command without `--tone` and repeat with your voice.
Use headphones and set **Sound → Call audio plays as → Media** for playback.

- **macOS:** Allow microphone access for the terminal. The default input is
  used unless you specify an audio index such as `--device 0`.
- **Linux:** Use the default PulseAudio source or pass `--device NAME`.
- **Windows:** Use `py -3` instead of `python3` and add `--device "NAME"`.
  List DirectShow microphones with `ffmpeg -list_devices true -f dshow -i dummy`.

The script waits for Android to request input. **Any app allowed to record
from that input can receive the computer microphone**, not just CarLink.
Press Ctrl+C in terminal 2 to stop and remove the helper. Closing scrcpy
alone does not stop the script.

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
