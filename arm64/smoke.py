#!/usr/bin/env python3
"""Run the boot image's kernel and ramdisk on QEMU virt, not the Sheldon DTB."""
import json
from pathlib import Path
import struct
import subprocess as sp
import sys
import tempfile
import time
import zlib

work, image = map(Path, sys.argv[1:])
blob = image.read_bytes()
size, _, rsize, _, _, _, _, page = struct.unpack_from('<8I', blob, 8)
start = page + ((size + page - 1) // page) * page
kernel = zlib.decompress(blob[page:page + size], 31)
if kernel != (work / 'out/arch/arm64/boot/Image').read_bytes():
    sys.exit('Image does not match the supplied build')
symbols = {}
for line in (work / 'out/System.map').read_text().splitlines():
    address, _, name = line.split()[:3]
    symbols[name] = int(address, 16)
# No PL011 in the board kernel. Read printk via QMP on this non-KASLR build.
log = 0x40080000 + symbols['__log_buf'] - symbols['_text']
# These initcalls require physical MT8695 devices. Never add this to boot.img.
missing = 'tz_init,emi_bwl_mod_init,gcpu_init,disp_clk_init_late,mtk_smi_init_late'
with tempfile.TemporaryDirectory() as tmp:
    tmp = Path(tmp)
    (tmp / 'Image').write_bytes(kernel)
    (tmp / 'ramdisk').write_bytes(blob[start:start + rsize])
    with sp.Popen(['qemu-system-aarch64', '-machine', 'virt,gic-version=3,virtualization=on',
                   '-cpu', 'cortex-a53', '-smp', '4', '-m', '1G', '-accel', 'tcg', '-nodefaults',
                   '-display', 'none', '-nic', 'none', '-no-shutdown', '-no-reboot', '-qmp', 'stdio',
                   '-kernel', 'Image', '-initrd', 'ramdisk', '-append',
                   'panic=0 androidboot.hardware=mt8695 initcall_blacklist=' + missing],
                  cwd=tmp, stdin=sp.PIPE, stdout=sp.PIPE, text=True) as qemu:
        def command(name, **kwargs):
            print(json.dumps({'execute': name, 'arguments': kwargs}), file=qemu.stdin, flush=True)
            for line in qemu.stdout:
                reply = json.loads(line)
                if 'return' in reply:
                    return
                if 'error' in reply:
                    raise RuntimeError(reply['error'])
            raise RuntimeError('QEMU stopped')

        try:
            command('qmp_capabilities')
            for _ in range(30):
                time.sleep(0.5)
                command('pmemsave', val=log, size=65536, filename='printk')
                data = (tmp / 'printk').read_bytes()
                if b'Kernel panic' in data:
                    sys.exit('Guest panic before mount')
                if all(m in data for m in (b'Brought up 4 CPUs', b'init first stage started!',
                                            b'partition(s) not found in /sys', b'system, vendor')):
                    print('QEMU_FIRST_STAGE_OK: Android init waiting for system and vendor')
                    break
            else:
                sys.exit('First stage not confirmed within 15 seconds')
        finally:
            if qemu.poll() is None:
                qemu.terminate()
