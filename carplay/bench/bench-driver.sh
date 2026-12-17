#!/bin/sh
set -eu
[ "$(hostname)" = catplay-bench ] && [ "$(uname -r)" = 6.18.65+rpt-rpi-v8 ] || exit 1
name=3f980000.usb
d=/sys/bus/platform/devices/$name
drivers=/sys/bus/platform/drivers
role=/sys/class/usb_role/$name-role-switch/role
if ls /sys/bus/usb/devices | grep -Eq '^[0-9]+-[1-9]' || [ "$(cat /sys/class/udc/$name/state)" != 'not attached' ] || [ -n "$(cat /sys/class/udc/$name/function)" ]; then
    echo 'Disconnect all USB devices before switching drivers.' >&2; exit 1
fi
stock() {
    echo '' > "$d/driver_override"
    if [ "$(readlink -f "$d/driver")" = "$drivers/dwc2_bench" ]; then echo "$name" > "$drivers/dwc2_bench/unbind"; fi
    if [ ! -e "$d/driver" ]; then echo "$name" > "$drivers/dwc2/bind"; fi
    if [ -e "$drivers/dwc2_bench" ]; then rmmod dwc2_bench; fi
}
case ${1:-test} in
    stock) stock; exit;;
    test) ;;
    *) exit 2;;
esac
trap stock EXIT
if [ ! -e "$drivers/dwc2_bench" ]; then insmod ./dwc2/dwc2_bench.ko; fi
if [ "$(readlink -f "$d/driver")" = "$drivers/dwc2" ]; then
    echo dwc2_bench > "$d/driver_override"
    echo "$name" > "$drivers/dwc2/unbind"
    echo "$name" > "$drivers/dwc2_bench/bind"
fi
[ "$(readlink -f "$d/driver")" = "$drivers/dwc2_bench" ]
# Wait for probe and keep the root hub awake before checking the hardware.
sleep 3
echo on > /sys/bus/usb/devices/usb1/power/control
for mode in host device host device host; do
    echo "$mode" > "$role"
    sleep 1
    reg=$(awk '/^GINTSTS /{print $3; exit}' /sys/kernel/debug/usb/$name/regdump)
    test -n "$reg"
    printf '%s: role=%s GINTSTS=%s host_bit=%s\n' "$mode" "$(cat "$role")" "$reg" "$((reg & 1))"
    [ "$(cat "$role")" = "$mode" ]
    if [ "$mode" = host ]; then test "$((reg & 1))" = 1; else test "$((reg & 1))" = 0; fi
done
trap - EXIT
