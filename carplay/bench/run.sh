#!/bin/bash
# Foreground receiver: stdin for touch commands, Ctrl-C for clean shutdown.
set -euo pipefail
cd "$(dirname "$0")"
[[ $(hostname) == catplay-bench && $(uname -r) == 6.18.65+rpt-rpi-v8 ]]
[[ $(basename "$(readlink -f /sys/bus/platform/devices/3f980000.usb/driver)") == dwc2_bench ]]
[[ $(cat /sys/class/usb_role/3f980000.usb-role-switch/role) == host ]]
[[ -z $(cat /sys/class/udc/3f980000.usb/function) ]]
grep -qx 'unmanaged-devices=interface-name:usb0' /run/NetworkManager/conf.d/90-catplay-bench.conf
profile=(LG_USB=1 LG_HID=1 LG_MODES=1 LG_CAPS=1 LG_STATS=1 LG_NIGHT=1)
env "${profile[@]}" ./rx --check
case ${1:-} in
    --capture) profile+=(BENCH_AV=1) ;;
    '') ;;
    *) echo 'Usage: ./run.sh [--capture]' >&2; exit 2 ;;
esac
rx=$PWD/rx
umask 077
dir=$(mktemp -d /dev/shm/catplay.XXXXXX)
cd "$dir"
echo "Session: $dir; press Ctrl-C to stop. Commands: ui | x y | x1 y1 x2 y2"
sudo -v
sudo env "${profile[@]}" RUST_LOG=error PREBUFFER_MS="${PREBUFFER_MS:-0}" REQUEST_UI_MS="${REQUEST_UI_MS:-4185}" \
    "$rx" 2>&1 | tee rx.log
