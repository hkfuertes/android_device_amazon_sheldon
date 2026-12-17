#!/bin/bash
# Run as root once per Pi boot, USB port empty. The module and NM override are temporary.
set -euo pipefail
cd "$(dirname "$0")"
[[ $EUID == 0 && $(hostname) == catplay-bench && $(uname -r) == 6.18.65+rpt-rpi-v8 ]]
file=/run/NetworkManager/conf.d/90-catplay-bench.conf
if [[ ${1:-} == stock ]]; then
    ./bench-driver.sh stock
    rm -f "$file"
    nmcli general reload conf
    exit
fi
[[ $# == 0 && $(vcgencmd get_throttled) == throttled=0x0 ]]
mountpoint -q /sys/kernel/debug || mount -t debugfs debugfs /sys/kernel/debug
mountpoint -q /sys/kernel/config || mount -t configfs configfs /sys/kernel/config
./bench-driver.sh
./check-ncm.sh
mkdir -p "${file%/*}"
printf '[keyfile]\nunmanaged-devices=interface-name:usb0\n' > "$file"
nmcli general reload conf
echo 'PI_READY: host, USB port idle, usb0 excluded from NetworkManager.'
