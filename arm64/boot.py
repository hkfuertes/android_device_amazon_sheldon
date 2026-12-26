#!/usr/bin/env python3
"""Build a plain Android v1 boot image for an offline ARM64 / 32-bit init probe."""
import argparse
import lzma
import os
from pathlib import Path
import shlex
import struct
import subprocess as sp
import sys
import tempfile
import zlib


def require(ok, message):
    if not ok:
        raise SystemExit(message)


parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('work', type=Path, help='Completed arm64/build.sh work directory')
parser.add_argument('stock', type=Path, help='Sheldon Car boot.img.stock before Magisk')
parser.add_argument('output', type=Path, help='New, unwrapped output file')
args = parser.parse_args()
work = args.work.resolve()
sp.run([sys.executable, Path(__file__).with_name('check.py'), work], check=True)
boot = work / 'out/arch/arm64/boot'
base = args.stock.read_bytes()
require(base[:8] == b'ANDROID!' and len(base) <= 16 << 20, 'Expected plain Android boot image')
size, address, rsize, ram, second, _, tags, page, version, osver = struct.unpack_from('<10I', base, 8)
require((address, ram, second, tags, page, version) == (0x40008000, 0x55000000, 0, 0x54000000, 2048, 1)
        and 0 < rsize <= 16 << 20 and struct.unpack_from('<IQI', base, 1632) == (0, 0, 1648),
        'Unexpected Sheldon boot geometry')
with tempfile.TemporaryDirectory() as tmp:
    tmp = Path(tmp)

    def unpack(image, dest):
        return shlex.split(sp.check_output(['unpack_bootimg', '--boot_img', image, '--out', dest,
                                            '--format=mkbootimg'], text=True))

    params = unpack(args.stock, tmp / 'original')
    cmd = params.index('--cmdline') + 1
    require(params[cmd].startswith('bootopt=64S3,32N2,32N2 ') and 'initrd=' not in params[cmd],
            'Unexpected boot arguments')
    params[cmd] = params[cmd].replace('bootopt=64S3,32N2,32N2 ', 'bootopt=64S3,32N2,64N2 ', 1)
    ramdisk = (tmp / 'original/ramdisk').read_bytes()
    require(len(ramdisk) == rsize, 'Incomplete ramdisk')
    cpio = lzma.decompress(ramdisk)
    init = sp.check_output(['cpio', '-i', '--quiet', '--to-stdout', 'init'], input=cpio)
    require(b'.backup/.magisk\0' not in cpio and init[:6] == b'\x7fELF\x01\x01'
            and struct.unpack_from('<H', init, 18)[0] == 40, 'Expected stock ARM32 init, not Magisk')

    # The shared ARM DTS has a stale initrd= range crossing the RAM console.
    # ARM64 takes physical addresses from /chosen. Keep the vendor DTS unchanged.
    dtb = tmp / 'sheldon.dtb'
    dtb.write_bytes((boot / 'dts/mediatek/sheldon.dtb').read_bytes())
    sp.run(['docker', 'run', '--rm', '--network', 'none', '--user', f'{os.getuid()}:{os.getgid()}',
            '-v', f'{tmp}:/w', '-w', '/w', '--entrypoint', 'bash', 'sheldon-debian-kernel', '-ec', '''
        get() { fdtget -tx sheldon.dtb /chosen "$1"; }
        test "$(fdtget -tx sheldon.dtb /memory@40000000 reg)" = '0 40000000 0 40000000'
        args=$(fdtget -ts sheldon.dtb /chosen bootargs)
        args=${args/ initrd=0x44000000,0x600000/}
        [[ $args != *initrd=* && $args == *androidboot.hardware=mt8695* ]]
        fdtput -ts sheldon.dtb /chosen bootargs "$args"
        fdtput -tx sheldon.dtb /chosen linux,initrd-start 0 "$1"
        fdtput -tx sheldon.dtb /chosen linux,initrd-end 0 "$2"
        test "$(get linux,initrd-start)" = "0 $1"
        test "$(get linux,initrd-end)" = "0 $2"
        test "$(fdtget -ts sheldon.dtb /chosen bootargs)" = "$args"
    ''', '--', f'{ram:x}', f'{ram+rsize:x}'], check=True)
    kernel = tmp / 'Image.gz-dtb'
    kernel.write_bytes((boot / 'Image.gz').read_bytes() + dtb.read_bytes())
    load = 0x46080000
    footprint = struct.unpack_from('<Q', (boot / 'Image').read_bytes(), 16)[0]
    require(footprint + dtb.stat().st_size <= 28 << 20 and load + footprint < tags
            and tags + (2 << 20) <= ram and ram + rsize <= 0x783c0000, 'Unsafe memory layout')
    require(int(params[params.index('--base') + 1], 0) == 0, 'Expected absolute offsets')
    params[params.index('--kernel_offset') + 1] = hex(load)
    params[params.index('--kernel') + 1] = str(kernel)
    image = tmp / 'boot.img'
    sp.run(['mkbootimg', *params, '--output', image], check=True)
    data = image.read_bytes()
    require(len(data) <= 16 << 20 and len(data) % page == 0 and data[:8] == b'ANDROID!'
            and struct.unpack_from('<10I', data, 8) == (kernel.stat().st_size, load, rsize, ram, 0,
                                                         0, tags, page, version, osver), 'Bad boot header')
    result = unpack(image, tmp / 'check')
    require(result[result.index('--cmdline') + 1] == params[cmd]
            and (tmp / 'check/ramdisk').read_bytes() == ramdisk, 'Boot arguments or ramdisk changed')
    decoder = zlib.decompressobj(31)
    require(decoder.decompress((tmp / 'check/kernel').read_bytes()) == (boot / 'Image').read_bytes()
            and decoder.eof and decoder.unused_data == dtb.read_bytes(), 'Kernel or DTB changed')
    with args.output.open('xb') as f:
        f.write(data)
    print(f'BOOT_LAYOUT_OK: {len(data)} bytes, ARM64 {load:#x}, ARM32 initrd [{ram:#x}, {ram+rsize:#x})')
