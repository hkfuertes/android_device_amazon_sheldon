# Experimental wired OkCarLink for Sheldon

This branch adds a second USB backend to `lineage_sheldon_car` only. It does not
replace CatPlay, install a Magisk module or require a modified receiver.

| Boot selection | USB owner | Intended receiver |
| --- | --- | --- |
| `catplay` (default) | `g_iphone`, then host after `0x51` | Role-switch head units such as the tested Dacia LG |
| `okcarlink` | Android configfs `g1`, device throughout | USBMUX / Lockdown receivers such as CarLink on a tablet (untested) |

## Build

Use the Android 13 ARM32 CarPlay build environment and the `sheldon-bionic-test`
NDK image. The preparation script applies the seven Car patches plus the
experimental FunctionFS patch and prepares the scrcpy JAR.
The helper needs the platform framework classes and ARM32 `libssl` and `libcrypto`
from a built Sheldon tree. From the LOS20 root:

```sh
export ANDROID_BUILD_TOP=$PWD
dev=$PWD/device/amazon/sheldon
"$dev/carplay/prepare.sh"
"$dev/carplay/okcarlink/build.sh"
python3 "$dev/carplay/okcarlink/check.py"
source build/envsetup.sh
lunch lineage_sheldon_car-userdebug
mka bacon -j8
```

`build.sh` extracts the pinned [MIT-licensed upstream](https://github.com/Enthlinn/OkCarLink/tree/14166e37fa81da287e81fa94b80f59536ec2393f), applies `arm32.patch` and writes ignored files under `out/`.
Set `OKCAR_SRC` to an existing local clone to build offline. Reverse `0008` with
`git apply -R` in the kernel tree before building the unmodified branch again.

## Offline USBMUX check

Run the built ARM32 device endpoint, not the Linux host-side `usbmuxd`:

```sh
python3 "$dev/carplay/okcarlink/check-mux.py" qemu-arm /path/to/bionic-sysroot
```

The sysroot needs `system/bin/linker`, the ARM32 libraries in `system/lib` and
`apex/com.android.runtime/lib/bionic`. Use a Linux host with unprivileged user
and PID namespaces. The test substitutes three PTYs for FunctionFS endpoints,
checks the FS/HS descriptors and vendor reads, then exchanges USBMUX v2 frames
and reads the simulated device name via Lockdown on port 62078. It does not
exercise a physical UDC, pairing, TLS, CarKit or media.

## Lab test and rollback

Use an isolated network: this userdebug product has unauthenticated root ADB.
Confirm the target serial and retain an independent control path before taking
USB away from ADB. Run the following **on the stick** to select the experimental
backend for the next boot:

```sh
setprop persist.vendor.carplay.driver okcarlink
reboot
```

Remove the HDMI dummy before booting. Check `getprop vendor.carplay.driver` and
`getprop init.svc.vendor.okcarlink` after Android boots. `vendor.catplay` must
not be running. Expect `11271000.usb` in `/config/usb_gadget/g1/UDC`, a `usb0`
interface, and configurations 1 and 6 with FunctionFS and NCM. Check the actual
endpoint addresses on the host: the UDC may remap the requested 0x04 and 0x85.
Test negotiation, mirror video, audio and touch separately. A dummy at boot selects USB ADB regardless of
backend. There is no live switch. To return to CatPlay, set `persist.vendor.carplay.driver` to `catplay` and reboot.

The 4.4 patch accepts flag `0x40` only for the required device vendor reads
`0x52`/`0x53`, including before configuration. It is not a general FunctionFS
backport. The wired daemon uses mirror mode and legacy uinput v4. Its identity
is generated locally under `/data/vendor/carplay/okcar`, never packaged. No
wireless listener, WebUI, `0x51` handoff or CatPlay native capture integration
is enabled for this backend. Upstream sends mono Opus on AltAudio, not CatPlay's
stereo PCM. The host check exercises a mock gadget and failed-start cleanup.
Pass an ARM32 runner after `check.py` (e.g. `qemu-arm -L /path/to/bionic-sysroot`)
to additionally check the legacy uinput byte layout and axis limits in a regular
file. Neither check validates physical enumeration, pairing or playback.
