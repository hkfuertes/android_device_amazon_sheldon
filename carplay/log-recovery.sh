#!/system/bin/sh
# TWRP: mount Cache, then adb pull /cache/carplay. No decrypted /data required.
set -e
umask 077
mountpoint -q /cache
cd /cache/carplay
# Keep the latest four activations, independent of the unreliable boot clock.
for i in 3 2 1; do
    prev=$((i - 1)).log
    if [ -f "$prev" ]; then mv -f "$prev" "$i.log"; fi
done
: > 0.log
# logcat flushes stdout per message, unlike -f. Sync only this low-volume file.
chattr +S 0.log || log -t CarPlay 'Cache does not support synchronous writes'
echo "CarPlay start: $(date -u)" >> 0.log
# logcat -e saturated a core during boot. Match literals and flush every selected line.
logcat -b kernel -b main -b system -v threadtime -v usec -T 1000 |
    grep --line-buffered -F 'xhci-mtk
actual port 0 status
actual port 1 status
Port Status Change Event
usb 1-1:
mtu3
g_iphone
iPhone:
iap2_
cdc_ncm
NCM usb
vendor.catplay
session +
capture +
capture: video
RequestUI
POST /feedback
: RTSP/1.0
Entered error state
Transmitter error
session ended
MissingUdc
USB disconnect
setting usb role
Role Switch requested
over-current
kernel panic' >> 0.log
