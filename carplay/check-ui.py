#!/usr/bin/env python3
"""Offline checks for Car USB selection and the one-time UI migration."""
from itertools import product
from pathlib import Path
from xml.etree import ElementTree
import shlex
import subprocess
import tempfile

here = Path(__file__).resolve().parent
# WindowManager requires faketouch as well as touchscreen for the Car display.
for xml, feature in [('car', 'touchscreen'), ('tablet_core_hardware', 'faketouch')]:
    flags = ElementTree.parse(here.parent / 'permissions' / (xml + '.xml'))
    assert flags.find(f'feature[@name="android.hardware.{feature}"]') is not None

rc = (here / 'init.carplay.rc').read_text()
assert 'persist.vendor.carplay.enable' not in rc
assert 'g_iphone.ko role_switch_defer_ms=${persist.vendor.carplay.role_delay_ms:-100}' in rc
for action in rc.split('\n\n'):
    if 'insmod ' in action or 'start vendor.catplay' in action:
        assert 'vendor.carplay.active=1' in action

select = shlex.split(next(line for line in rc.splitlines() if 'sheldon_hpd' in line))[-1]
with tempfile.TemporaryDirectory() as tmp:
    select = select.replace('/sys/', tmp + '/sys/')
    signals = [Path(s.rstrip(';')) for s in select.split() if s.startswith(tmp + '/')]
    assert len(signals) == 3
    for path in signals:
        path.parent.mkdir(parents=True, exist_ok=True)
    for values in product([None, 0, 1], repeat=3):
        for path, state in zip(signals, values):
            if state is None:
                path.unlink(missing_ok=True)
            else:
                path.write_text(f'{state}\n')
        actual = subprocess.check_output(['sh', '-c', 'setprop() { echo "$@"; }\n' + select],
                                         text=True, stderr=subprocess.DEVNULL)
        assert actual.strip() == f'vendor.carplay.active {int(1 not in values)}', values

mock = '''
cmd() {
    local IFS=' '
    case "$4" in
        icon_blacklist) if [ "$2" = get ]; then echo wifi; return; fi ;;
        sysui_qs_tiles) if [ "$2" = get ]; then echo 'battery,bt,custom(com.amazon.sheldon.carplay.settings/.CarPlayTile),custom(other/.Tile),wifi'; return; fi ;;
        sheldon_car_ui_v1) if [ "$2" = get ]; then echo "$DONE"; return; fi ;;
    esac
    echo "$*"
}
content() { echo "$*"; }
'''
script = mock + (here / 'defaults.sh').read_text()
hostname = script.replace('/proc/sys/kernel/hostname', '/dev/stdout')
for serial, expected in [('G071001234ABC9', 'sheldon-34abc9'), ('short', ''), ('invalid!12345', '')]:
    result = subprocess.check_output(['sh', '-c', 'getprop() { echo "$SERIAL"; }\n'
                                      'setprop() { echo "$@"; }\n' + hostname, 'sh', 'hostname'],
                                     env={'SERIAL': serial}, text=True)
    assert result.splitlines() == ([expected, 'net.hostname ' + expected] if expected else [])
first, again = [subprocess.check_output(['sh', '-c', script], env={'DONE': state}, text=True)
                for state in ('null', '1')]
assert 'secure sysui_qs_tiles bt,custom(other/.Tile),wifi' in first
assert 'secure icon_blacklist wifi,battery' in first
assert 'Europe/Madrid' in first and 'time_12_24 24' in first
assert 'navbar.gestural' in first and 'navigation_bar_hint --extra value:s:0' in first
assert again.strip() == 'settings put global stay_on_while_plugged_in 7'
