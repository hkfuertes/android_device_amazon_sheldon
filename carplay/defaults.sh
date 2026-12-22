#!/system/bin/sh
# The kernel hostname and Android property are volatile. Never publish the full serial.
if [ "$1" = hostname ]; then
    serial=$(getprop ro.serialno)
    [ "${#serial}" -gt 6 ] || exit 0
    suffix=$(printf %s "$serial" | tail -c 6 | tr A-Z a-z)
    case "$suffix" in *[!a-z0-9]*|'') exit 0 ;; esac
    echo "sheldon-$suffix" > /proc/sys/kernel/hostname
    setprop net.hostname "sheldon-$suffix"
    exit $?
fi

# Car only. Apply once per user, including upgrades without a data wipe.
cmd settings put global stay_on_while_plugged_in 7
[ "$(cmd settings get secure sheldon_car_ui_v1)" = 1 ] && exit 0

set -e
cmd settings put global auto_time 1
cmd settings put global auto_time_zone 0
cmd alarm set-timezone Europe/Madrid
cmd settings put system time_12_24 24
cmd overlay enable-exclusive --user 0 --category com.android.internal.systemui.navbar.gestural
content call --uri content://lineagesettings/system --method PUT_system --arg navigation_bar_hint --extra value:s:0

# Preserve customized tiles, order and other hidden status icons on upgrades.
icons=$(cmd settings get secure icon_blacklist)
case ",$icons," in
    ,null,) cmd settings put secure icon_blacklist rotate,headset,battery ;;
    *,battery,*) ;;
    *) cmd settings put secure icon_blacklist "${icons:+$icons,}battery" ;;
esac
tiles=$(cmd settings get secure sysui_qs_tiles)
if [ "$tiles" != null ]; then
    kept=
    IFS=,
    set -f
    for tile in $tiles; do
        case "$tile" in
            battery|custom\(com.amazon.sheldon.carplay.settings/*\)) continue ;;
        esac
        kept=${kept:+$kept,}$tile
    done
    [ "$kept" = "$tiles" ] || cmd settings put secure sysui_qs_tiles "$kept"
fi
cmd settings put secure sheldon_car_ui_v1 1
