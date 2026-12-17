#!/system/bin/sh
# Android 4.4 configfs has a single android0. Borrow g1 only after init releases it.
set -eu
umask 077
cd /config/usb_gadget/g1
# configfs is volatile. Never restore a snapshot from a previous boot.
state=/dev/okcar-state
mkdir -p "$state"
ffs=/dev/usb-ffs/okcar
udc=11271000.usb
attrs='idVendor idProduct bcdDevice strings/0x409/manufacturer strings/0x409/product strings/0x409/serialnumber configs/b.1/bmAttributes configs/b.1/strings/0x409/configuration'

cleanup() {
    [ -d "$state/saved" ] || return 0
    if [ "$(cat UDC)" = "$udc" ]; then echo none > UDC; fi
    for c in configs/b.6 configs/b.1; do
        rm -f "$c/ffs.okcar" "$c/ncm.okcar"
    done
    if grep -q " $ffs functionfs " /proc/mounts; then umount "$ffs"; fi
    for d in functions/ffs.okcar functions/ncm.okcar configs/b.6/strings/0x409 configs/b.6; do
        if [ -d "$d" ]; then rmdir "$d"; fi
    done
    for attr in $attrs; do
        printf '%s\n' "$(cat "$state/saved/${attr##*/}")" > "$attr"
    done
    rm -r "$state/saved"
}

case ${1:-} in
    stop) cleanup; exit 0 ;;
    start) ;;
    *) exit 2 ;;
esac
[ "$(getprop vendor.carplay.active)" = 1 ]
[ "$(getprop vendor.carplay.driver)" = okcarlink ]
[ "$(getprop sys.usb.state)" = none ]
cleanup
[ -d "/sys/class/udc/$udc" ] && [ -z "$(cat UDC)" ] || exit 1
for link in configs/b.1/*; do [ ! -L "$link" ] || exit 1; done
[ ! -d configs/b.6 ]
mkdir -p "$state/saving"
for attr in $attrs; do cat "$attr" > "$state/saving/${attr##*/}"; done
mv "$state/saving" "$state/saved"
shutdown() {
    for pid in ${mux:-} ${java:-}; do kill "$pid" 2>/dev/null || :; done
    wait || :
    cleanup
}
trap shutdown EXIT

export OKCAR_NO_ROLE_SWAP=1
okcar-ffs-usbmux --gen-identity
CLASSPATH=/system/etc/carplay/okcar-link.dex app_process32 /system/bin com.okcar.link.daemon.LinkDaemon --sheldon &
java=$!

echo 0x05ac > idVendor
echo 0x12a8 > idProduct
echo 0x1004 > bcdDevice
echo 'Apple Inc.' > strings/0x409/manufacturer
echo iPhone > strings/0x409/product
echo 'Apple Mobile Device' > configs/b.1/strings/0x409/configuration
mkdir -p configs/b.6/strings/0x409
echo 'PTP + Apple Mobile Device + Apple USB Ethernet + NCM' > configs/b.6/strings/0x409/configuration
mkdir functions/ffs.okcar functions/ncm.okcar
for c in configs/b.1 configs/b.6; do
    echo 500 > "$c/MaxPower"
    echo 0xc0 > "$c/bmAttributes"
    ln -s "$PWD/functions/ffs.okcar" "$c/ffs.okcar"
    ln -s "$PWD/functions/ncm.okcar" "$c/ncm.okcar"
done
mount -t functionfs okcar "$ffs"
okcar-ffs-usbmux "$ffs/ep0" &
mux=$!
for i in $(seq 1 100); do
    kill -0 "$mux" "$java"
    if [ -e "$ffs/ep2" ] && grep -q ' @okcar-carkit$' /proc/net/unix; then break; fi
    sleep 0.1
done
[ -e "$ffs/ep2" ] && grep -q ' @okcar-carkit$' /proc/net/unix || exit 1
echo "$udc" > UDC
echo 0 > /proc/sys/net/ipv6/conf/usb0/disable_ipv6
ip link set usb0 up
while kill -0 "$mux" "$java"; do sleep 2; done
exit 1
