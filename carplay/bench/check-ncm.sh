#!/bin/sh
set -eu
[ "$(hostname)" = catplay-bench ] || exit 1
name=3f980000.usb
role=/sys/class/usb_role/$name-role-switch/role
[ "$(cat "$role")" = host ] && [ "$(cat /sys/class/udc/$name/state)" = 'not attached' ] && [ -z "$(ls /sys/bus/usb/devices | grep -E '^[0-9]+-[1-9]' || true)" ] || exit 1
modprobe libcomposite; modprobe usb_f_ncm; modprobe usb_f_fs
g=/sys/kernel/config/usb_gadget/catplay-test
mkdir "$g"; cd "$g"
cleanup(){
    if [ -n "$(cat UDC)" ]; then echo '' > UDC; fi
    rm -f configs/c.1/ncm.bench
    for p in functions/ffs.bench functions/ncm.bench configs/c.1; do if [ -d "$p" ]; then rmdir "$p"; fi; done
    cd /; rmdir "$g"; echo host > "$role"
}
trap cleanup EXIT
echo 0x1d6b > idVendor; echo 0x0104 > idProduct; mkdir configs/c.1 functions/ncm.bench functions/ffs.bench
ln -s "$g/functions/ncm.bench" configs/c.1/
grep functionfs /proc/filesystems
host_bit(){
    reg=$(awk '/^GINTSTS /{print $3; exit}' /sys/kernel/debug/usb/$name/regdump)
    [ -n "$reg" ] && [ "$((reg & 1))" = "$1" ]
}
before=$(dmesg | grep -c 'Mode Mismatch' || true)
echo device > "$role"; sleep 1; echo "$name" > UDC; sleep 1
host_bit 0
printf 'role=%s UDC=%s gadget=%s interface=%s\n' "$(cat "$role")" "$(cat UDC)" "$(cat /sys/class/udc/$name/function)" "$(cat functions/ncm.bench/ifname)"
cleanup
trap - EXIT
sleep 1
host_bit 1
delta=$(($(dmesg | grep -c 'Mode Mismatch' || true)-before))
printf 'role=%s, Mode Mismatch delta=%s\n' "$(cat "$role")" "$delta"
[ "$delta" = 0 ] && [ "$(cat "$role")" = host ] || exit 1
lsusb -t
