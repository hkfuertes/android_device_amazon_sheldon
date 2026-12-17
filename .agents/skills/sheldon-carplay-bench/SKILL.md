---
name: sheldon-carplay-bench
description: Recreate, operate, diagnose, or dismantle the Sheldon wired CarPlay test bench over SSH on a Raspberry Pi 3A+ running Raspberry Pi OS Lite 64-bit. Use for CatPlay RX, the LG-like head unit, DWC2 role switching, and CarPlay cold-boot, touch, or audio tests. Use this skill for requests in English or Spanish to set up the Pi as a simulated car receiver.
---

# Sheldon CarPlay bench

This is a repository skill. Resolve `../../../carplay/bench/` from this file's directory. Read **[README.md](../../../carplay/bench/README.md)** first; it pins the OS image, kernel, receiver, wiring, commands and known failures. Do not rely on an old conversation, an existing checkout outside this repo or a remembered IP. Reply in the user's language.

## Start from a fresh Pi

1. Ask for the SSH destination (`user@host`) if missing. The owner provisions Raspberry Pi OS Lite arm64, SSH and Wi-Fi. Never request a password in chat, disable SSH host verification or overwrite a host key. Confirm the dedicated USB port is physically empty. Treat the Pi as the **car** and the Fire TV Stick as the **phone**.
2. Before changing anything, use read-only SSH to check `/proc/device-tree/model`, `hostname`, `uname -mr`, `/etc/rpi-issue`, `lsusb`, `df -h /` and whether `~/catplay-bench` already exists. Confirm Raspberry Pi 3 Model A Plus, `aarch64`, `catplay-bench`, kernel `6.18.65+rpt-rpi-v8`. On mismatch stop and offer the pinned image or an explicit port. Never override module version checks. Do not run these scripts on a 3B+ or through a hub.
3. Explain the planned changes and get the owner's approval before installation, reboot or USB takeover. On the workstation follow the README Docker build and SSH copy steps. Never replace an unrelated directory. On the Pi run `./install.sh` as the SSH user. Only reboot the Pi with approval and the port empty. Do **not** reboot, flash, wipe, set properties or use ADB on the stick as part of Pi installation.
4. After SSH returns, run `sudo ./prepare.sh` from the remote bench directory. For an already prepared Pi, inspect the current driver, role, bound gadget and active receiver before doing anything. Never unbind a live controller. An empty `lsusb` is not proof of an unplugged cable. Expect physical `GINTSTS` host bits **1,0,1,0,1**, NCM device mode, zero Mode Mismatch delta, then `PI_READY` in host mode. Stop on any failure. A successful sysfs role write alone is not evidence.
5. With permission, run `./run.sh` in a visible interactive SSH terminal. Wait for `LG_PROFILE_OK` and the waiting state, then ask the owner to connect the stick directly. Leave it foregrounded for taps/swipes. For cold boot start the receiver **before** plugging the stick. Keep default no-capture and zero prebuffer for baselines. Do not send credentials, record sensitive screens, enable verbose HID logs, or save private data to Git.

## Decide what passed

- Distinguish iPhone enumeration, role reversal, iAP2/NCM, RTSP Receiving, first AVC, live desktop, touch and real PCM. A keyframe can be a splash; `--check` is not a USB test. During a known playing clip report frame delta / elapsed seconds, peak, incomplete 10 ms reads, and disconnects. Do not claim unique frames, audible playback or A/V sync from counters alone.
- If something fails, identify the first failed stage. Use the README troubleshooting table. Do not hide audio gaps with receiver buffering. A Pi pass is **not** a real LG pass. ADB requires separate permission and an explicitly verified serial, even if the image exposes it.
- Stop with Ctrl-C, wait for host and an unbound UDC, and ask the owner to unplug before stock restoration. Report persistent vs boot-only changes, tests not performed and any artifacts left behind. A later Pi boot loses the bench driver and NetworkManager exclusion: rerun `prepare.sh`, not the whole installation.
