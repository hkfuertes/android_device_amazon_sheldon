# Rebuild the Sheldon CarPlay bench on a Raspberry Pi 3A+

The Pi acts as the **car**. The Sheldon acts as the **phone**. The receiver counts video frames, measures PCM, accepts touch commands and can save the streams. It does not run LG firmware or display video locally.

To delegate the setup from this repository, use `/skill:sheldon-carplay-bench Set up the Pi over SSH at user@catplay-bench.local`. The [project skill](../../.agents/skills/sheldon-carplay-bench/SKILL.md) lives in this branch. Use `/reload` in an existing Pi coding-agent session.

## 0. Start with Raspberry Pi OS Lite 64-bit and SSH

Use a **Raspberry Pi 3 Model A Plus**, hostname `catplay-bench`, working Wi-Fi, SSH and a user with sudo access. Leave the USB-A port **empty**. No desktop, keyboard or HDMI display is required.

For a fresh card, choose *Use custom* in Raspberry Pi Imager and set the hostname, Wi-Fi country, network and SSH public key. **Do not upgrade the kernel** before setting up the bench.

- [Official Raspberry Pi OS Lite arm64 Trixie image, 2026-12-15](https://downloads.raspberrypi.com/raspios_lite_arm64/images/raspios_lite_arm64-2026-12-15/2026-12-15-raspios-trixie-arm64-lite.img.xz) · [SHA-256 file](https://downloads.raspberrypi.com/raspios_lite_arm64/images/raspios_lite_arm64-2026-12-15/2026-12-15-raspios-trixie-arm64-lite.img.xz.sha256) · [release directory](https://downloads.raspberrypi.com/raspios_lite_arm64/images/raspios_lite_arm64-2026-12-15/).
- Compressed image SHA-256: `107690e9e57e67155638acf13567e05989c745353bba161eeb3b6bf930388426`.
- Original bench: `/etc/rpi-issue` dated 2026-12-15, pi-gen `ac7da68984dee90bee0e581a3dd2af067ec824bd` stage2, kernel and headers `6.18.65+rpt-rpi-v8` (`1:6.18.65-1+rpt1`), GCC 14.2. Check the running kernel, not just the image date.

**Wiring, after setup:** power the Pi through its micro-USB power input. Connect its only USB-A port directly to the Sheldon's micro-USB port with a data cable. No OTG adapter, hub, Y cable or second power feed. Do not tie two power supplies together. We did not measure VBUS during role reversal. A 3B+ has an internal hub and is not interchangeable with the 3A+ here.

Use an isolated lab network. Some Sheldon lab images expose unauthenticated root ADB on TCP 5555. The bench itself **does not require ADB**.

## 1. Build and install once

From the root of `lineage-20.0-carplay` on an x86_64 Linux workstation with Git, Docker, `file`, SSH and internet access:

```bash
cd carplay/bench
PI=user@catplay-bench.local  # replace with your SSH destination
ssh "$PI" 'hostname; uname -mr; head -1 /etc/rpi-issue; tr -d "\0" </proc/device-tree/model; echo; lsusb; df -h /'
docker build -t sheldon-pi-rx:rebuild - < Dockerfile
./build-rx.sh
# For a fresh Pi. If the directory exists, inspect it before reusing it.
ssh "$PI" 'mkdir -m 700 ~/catplay-bench' && \
scp -p rx install.sh prepare.sh run.sh bench-driver.sh check-ncm.sh Kbuild dwc2.patch dwc2.sha256 catplay-role.dts "$PI:catplay-bench/"
ssh -t "$PI" 'cd ~/catplay-bench && ./install.sh'
```

The workstation cross-compiles [CatPlay `bc6edae`](https://github.com/catplay-labs/catplay/tree/bc6edae49554f2d0160b18ed18fc7b7376353115) with `catplay.patch`, `bench.rs` and three HID descriptors. This avoids compiling Rust on a 512 MiB Pi. The `rx` binary and Docker caches are not part of this repository or the ROM. Check upstream licensing before redistributing binaries.

`install.sh` installs dependencies, runs `rx --check`, verifies the 15 pinned [DWC2 source files](https://github.com/raspberrypi/linux/tree/5eafcb4f0fe5b158f2c91895d337cbe93bc55cdb/drivers/usb/dwc2), builds `dwc2/dwc2_bench.ko` on the Pi and compiles the overlay. It disables power saving on the current `wlan0` connection for the next boot. It saves `/boot/firmware/config.txt.before-catplay` and appends:

```ini
[all]
dtoverlay=dwc2,dr_mode=otg
dtoverlay=catplay-role
```

It does not replace the boot kernel, auto-load the module, touch the stick or reboot. Review the config and reboot **only the Pi**, with USB empty: `ssh -t "$PI" 'sudo reboot'`. Wait for SSH to return.

## 2. After every Pi boot

```bash
ssh -t "$PI"
cd ~/catplay-bench
sudo ./prepare.sh
./run.sh
```

Wait for `PI_READY`, `LG_PROFILE_OK` and the waiting state. **Now** plug in a Sheldon with CarPlay enabled. Start the receiver before plugging in the stick to measure a cold boot. Only run one receiver. Keep this SSH terminal open for touch commands and use a second terminal for inspection.

`prepare.sh` needs a physically empty port, not just an empty `lsusb` listing. It checks `vcgencmd get_throttled`, switches drivers via `driver_override`, waits 3 seconds, keeps the root hub awake and checks `GINTSTS` in debugfs. Expect hardware host bits **1, 0, 1, 0, 1**. It then binds a temporary NCM gadget, checks FunctionFS and `Mode Mismatch delta=0`, removes the gadget and returns to host. `/run/NetworkManager/conf.d/90-catplay-bench.conf` keeps NetworkManager off `usb0`. The driver override and this exclusion disappear on reboot.

## 3. Run a trial

1. The Pi starts as host. Sheldon advertises `05ac:12a8` with four configurations. The LG profile selects configuration 2, reads 12 HID input reports and requests role reversal (`0x51`).
2. The Pi becomes a **device** (`3f980000.usb`, iAP2/NCM gadget) and Sheldon becomes **host**. It is normal for the iPhone to disappear from `lsusb`. Expect `usb0` with link-local IPv6. The profile models 18 reference USB requests, 800×480 at 60 Hz, three HID devices, eight PCM profiles, modes, capabilities and `RequestUI` at RECORD +4185 ms. It does not reproduce the LG's full identity or timing.
3. Look for `Receiving`, `AUDIO MainAudio`, `AVCC 800x480`, `VIDEO ... keys=...` and `UI reply ... Ok`. The first IDR can be a splash, **not** the desktop. Test touch once Android is ready.
4. Enter one command per line in the receiver terminal: `ui`, `362 186` (tap), `400 456` (Home on the tested layout) or `400 440 400 80` (swipe). Coordinates are `0..799`, `0..479`. Never enter secrets during capture.
5. Play a known clip with audio in Gallery. Divide the frame count delta by elapsed time. Sintel at 24 fps produced 960 frames in 40 seconds. `peak` should rise and `gaps` should be zero. These count incomplete **10 ms reads**, not USB packet loss. Use `PREBUFFER_MS=150 ./run.sh` for comparison only. The baseline is **0**; buffering can hide a transmitter bug. `REQUEST_UI_MS=2300 ./run.sh` requests the UI earlier.

By default only counters and `rx.log` are saved in the private directory printed by `run.sh`. `./run.sh --capture` also writes `test.h264` (up to 64 MiB), `test.pts` (**arrival** microseconds, frame count and bytes) and `test.pcm` (up to 50 seconds, s16le 48 kHz stereo for Media). Check `df -h /dev/shm` between trials. The media files are root-owned and lost on reboot. After stopping, retrieve them from the workstation, for example:

```bash
SESSION=/dev/shm/catplay.XXXXXX  # exact path printed by run.sh, no globs
umask 077
ssh "$PI" "sudo -n tar -C '$SESSION' -cf - rx.log test.h264 test.pts test.pcm" > trial.tar
mkdir trial && tar -C trial -xf trial.tar
ffmpeg -v error -i trial/test.h264 -f null -
ffplay -f s16le -ar 48000 -ch_layout stereo trial/test.pcm
```

Stop with **Ctrl-C**. Check `cat /sys/class/usb_role/3f980000.usb-role-switch/role` → `host`, `cat /sys/class/udc/3f980000.usb/function` → empty. To repeat, unplug the stick and run `./run.sh` again. Never commit captures, logs, pairing data or credentials.

## 4. Troubleshooting

| Symptom | What we learned |
|---|---|
| `role=device` but no NCM | The built-in DWC2 (`CONFIG_USB_DWC2=y`) could stay in hardware host mode with an already-valid session. `dwc2.patch` forces a mismatched role, renames the driver and avoids a duplicate `dwc2_pci_ids` export. Check `GINTSTS` bit 0, not just sysfs. |
| `MissingUdc` before iPhone enumeration | On one boot LK reported `NONSTANDARD_CHARGER`. Check the cable, power, `usb1/power/control=on` and retry cold with the receiver ready. Autosuspend was not proven to be the cause. |
| `KeepAliveTimeout` before media | `nmcli device status` should show `usb0` unmanaged. NetworkManager once replaced link-local IPv6 after RECORD and broke the session. This is different from USB link loss. |
| Stalls under load | Capture to tmpfs, not the SD card. Sheldon NCM TX/RX 3585/3584 avoided drops in MovieBench. This is a transmitter setting, not a Pi override. |
| Pi works but LG loses USB | On the actual car the decisive change was `DISCTH=15` on the Sheldon USB2 PHY (`../0005-mt8695-usb2-discth.patch`). The Pi cannot reproduce the electrical characteristics of that port. |

### Kernel changes

Do not use `insmod -f` or just bypass the version checks. Restore the pinned image or port to the exact `raspberrypi/linux` revision, refresh `dwc2.sha256`, review the patch and script guards, rebuild against matching headers and repeat the empty-port tests. The original source revision is `5eafcb4f0fe5b158f2c91895d337cbe93bc55cdb`, not the Buildroot kernel.

## 5. Tested scope and limitations

The physical bench exercised role reversal, NCM, iAP2, RTSP, AVC, stereo PCM, HID, forced disconnects and reconnection. With Fastboot `e985311`, measured from preloader detection: iPhone +16.38 s, first AVC +18.69 s, Android desktop +38.41 s in one session. A temporary audio handoff fix produced 0 incomplete reads in 60 seconds on a warm start, compared with 4783 in 50 seconds. These are historical results, **not** a hardware validation of the Native compositor or a fresh installation of this kit.

This is not a production LG: HomeKit state is in memory, CatPlay uses test authentication, and the bench contains no MFi chip or real keys. There is no local renderer, speaker, return microphone or Siri validation. The installer does not install ADB, flash a stick, recreate the temporary VLC relay or launch overnight tests. See [DIARIO.md](../DIARIO.md) for historical experiments.

## 6. Dismantle

Stop the receiver and unplug the stick. `sudo ./prepare.sh stock` rebinds the built-in DWC2 and removes the temporary NetworkManager exclusion. A reboot also drops both changes. To remove the persistent setup, compare `/boot/firmware/config.txt` with `config.txt.before-catplay`, remove **only** the added lines and remove `overlays/catplay-role.dtbo`. Restore the previous Wi-Fi power-save policy if needed (`0` is NetworkManager's default) and reboot the Pi. Do not overwrite unrelated changes with an old config backup.
