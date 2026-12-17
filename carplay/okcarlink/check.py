#!/usr/bin/env python3
"""Exercise the USB ownership and rollback paths without Android or a UDC."""
from pathlib import Path
import re
import struct
import subprocess
import sys
import tempfile

here = Path(__file__).resolve().parent
for name, rc in [('catplay', here.parent/'init.carplay.rc'), ('okcarlink', here/'init.rc')]:
    for block in rc.read_text().split('\non '):
        if '    start vendor.' + name in block:
            trigger = block.splitlines()[0]
            assert 'property:vendor.carplay.driver=' + name in trigger
            assert 'property:vendor.carplay.active=1' in trigger

with tempfile.TemporaryDirectory() as tmp:
    root = Path(tmp)
    script = (here/'usb.sh').read_text()
    script = re.sub(r'/(?:config|sys|dev|proc)/', lambda m: tmp + m[0], script)
    g = root/'config/usb_gadget/g1'
    for d in [g/'functions', g/'configs/b.1/strings/0x409', g/'strings/0x409',
              root/'dev/usb-ffs/okcar', root/'sys/class/udc/11271000.usb',
              root/'proc/net', root/'proc/sys/net/ipv6/conf/usb0']:
        d.mkdir(parents=True)
    (root/'proc/net/unix').write_text('0 @okcar-carkit\n')
    (root/'proc/mounts').touch()
    (g/'UDC').touch()
    attrs = script.split("attrs='")[1].split("'")[0].split()
    for a in attrs:
        (g/a).write_text('original\n')
    # Simulate configfs virtual attributes and fail just after binding the UDC.
    mocks = '''
getprop() { case $1 in vendor.carplay.active) echo "$active";; vendor.carplay.driver) echo "$driver";; *) echo none;; esac; }
mount() { :; }
umount() { :; }
app_process32() { exec sleep 4; }
okcar-ffs-usbmux() { if [ "$1" != --gen-identity ]; then touch "$ffs/ep2"; exec sleep 4; fi; }
rmdir() {
    if [ "$1" = configs/b.6 ]; then command rmdir "$1/strings"; fi
    rm -f "$1"/configuration "$1"/MaxPower "$1"/bmAttributes
    command rmdir "$1"
}
ip() {
    test "$(cat UDC)" = "$udc"
    for c in configs/b.1 configs/b.6; do test -L "$c/ffs.okcar"; test -L "$c/ncm.okcar"; done
    exit 42
}
'''
    def run(active='1', driver='okcarlink'):
        return subprocess.run(['bash', '-c', mocks + script, 'test', 'start'],
                              env={'active': active, 'driver': driver}, timeout=8).returncode
    assert run(active='0') == 1 and run(driver='catplay') == 1
    assert not (g/'UDC').read_text() and not list((g/'functions').iterdir())
    (g/'UDC').write_text('busy\n')
    assert run() == 1 and (g/'UDC').read_text() == 'busy\n'
    (g/'UDC').write_text('')
    assert run() == 42 and (g/'UDC').read_text() == 'none\n'
    assert not (g/'configs/b.6').exists() and not list((g/'functions').iterdir())
    assert all((g/a).read_text() == 'original\n' for a in attrs)
    print('USB ownership and rollback OK')

    # Optional ARM32 runner (qemu-arm with a Bionic sysroot). Only redirect the
    # path in a scratch copy; UI_DEV_CREATE must fail on the ordinary file.
    if sys.argv[1:]:
        binary = (here/'out/okcar-uinputd').read_bytes()
        assert b'/dev/uinput\0' in binary
        program = root/'mock-touch'
        program.write_bytes(binary.replace(b'/dev/uinput\0', b'uinput-test\0'))
        program.chmod(0o700)
        target = root/'uinput-test'
        target.touch()
        result = subprocess.run([*sys.argv[1:], str(program), '--width', '800', '--height', '480'],
                                cwd=root, capture_output=True, timeout=8)
        assert b'UI_DEV_CREATE' in result.stderr, result.stderr
        data = target.read_bytes()
        assert len(data) == 1116 and data.startswith(b'okcar-uinput-touch\0')
        maxima = struct.unpack_from('<64i', data, 92)
        assert [maxima[i] for i in (0x2f, 0x35, 0x36, 0x39, 0x3a)] == [4, 799, 479, 0x7fffffff, 255]
        print('uinput v4 layout and 800x480 touch bounds OK')
