#!/bin/bash
# On a dedicated Raspberry Pi 3A+ with Lite arm64 and SSH. Never reboot automatically.
set -euo pipefail
cd "$(dirname "$0")"
release=6.18.65+rpt-rpi-v8
rev=5eafcb4f0fe5b158f2c91895d337cbe93bc55cdb
[[ $(hostname) == catplay-bench && $(uname -m) == aarch64 ]]
grep -aq 'Raspberry Pi 3 Model A Plus' /proc/device-tree/model
if [[ $(uname -r) != "$release" ]]; then
    echo "Kernel $(uname -r) != $release. Do not load the old module. See Kernel changes in README.md." >&2
    exit 1
fi
[[ -x ./rx && -f /boot/firmware/config.txt ]]
sudo apt-get update
sudo apt-get install -y --no-install-recommends build-essential patch device-tree-compiler \
    ca-certificates wget usbutils raspi-utils-core network-manager libusb-1.0-0 libssl3t64 libdbus-1-3 \
    "linux-headers-$release"
LG_USB=1 LG_HID=1 LG_MODES=1 LG_CAPS=1 LG_STATS=1 LG_NIGHT=1 ./rx --check
src=$(mktemp -d)
trap 'rm -rf "$src"' EXIT
while read -r hash file; do
    wget -q -O "$src/$file" "https://raw.githubusercontent.com/raspberrypi/linux/$rev/drivers/usb/dwc2/$file"
done < dwc2.sha256
(cd "$src" && sha256sum -c -) < dwc2.sha256
patch -d "$src" -p1 --fuzz=0 < dwc2.patch
cp Kbuild "$src/"
make -C "/lib/modules/$release/build" M="$src" -j1 modules
[[ $(modinfo -F vermagic "$src/dwc2_bench.ko") == "$release "* ]]
install -D -m644 "$src/dwc2_bench.ko" dwc2/dwc2_bench.ko
dtc -@ -I dts -O dtb -o "$src/catplay-role.dtbo" catplay-role.dts
config=/boot/firmware/config.txt
if ! grep -qx 'dtoverlay=catplay-role' "$config"; then
    if grep -qx 'dtoverlay=dwc2,dr_mode=otg' "$config"; then
        echo 'Existing dwc2 OTG overlay. Review [all] and add catplay-role manually.' >&2; exit 1
    fi
    sudo cp -n "$config" "$config.before-catplay"
    printf '\n[all]\n# CatPlay bench\ndtoverlay=dwc2,dr_mode=otg\ndtoverlay=catplay-role\n' | sudo tee -a "$config" >/dev/null
fi
sudo cp "$src/catplay-role.dtbo" /boot/firmware/overlays/
# Apply with next boot; do not interrupt SSH now.
wifi=$(nmcli -g GENERAL.CON-UUID device show wlan0)
[[ -n $wifi && $wifi != -- ]]
sudo nmcli connection modify uuid "$wifi" 802-11-wireless.powersave 2
echo 'Ready. Review config.txt and reboot the Pi with its USB port empty.'
