#!/usr/bin/env python3
"""Set the appended FDT's initrd range from the actual compressed ramdisk."""
from pathlib import Path
import struct
import subprocess as sp
import sys
import tempfile
import zlib

kernel, ramdisk, output, tools = map(Path, sys.argv[1:])
blob = kernel.read_bytes()
stream = zlib.decompressobj(31)
image = stream.decompress(blob, 28 << 20)
dtb = stream.unused_data
if (not stream.eof or image[56:60] != b'ARMd' or dtb[:4] != b'\xd0\r\xfe\xed'
        or struct.unpack_from('>I', dtb, 4)[0] != len(dtb)):
    sys.exit('Expected one AArch64 Image.gz and one DTB')
start = 0x55000000
size = ramdisk.stat().st_size
if not 0 < size < 16 << 20:
    sys.exit('Unexpected initrd size')
with tempfile.TemporaryDirectory(dir=output.parent) as tmp:
    path = Path(tmp) / 'sheldon.dtb'
    path.write_bytes(dtb)

    def get(key, fmt):
        return sp.check_output([tools/'fdtget', '-t', fmt, path, '/chosen', key], text=True).strip()

    def put(key, fmt, *values):
        sp.run([tools/'fdtput', '-t', fmt, path, '/chosen', key, *values], check=True)
        if get(key, fmt) != ' '.join(values):
            sys.exit('FDT readback failed: ' + key)

    args = get('bootargs', 's').replace(' initrd=0x44000000,0x600000', '')
    if 'initrd=' in args or 'androidboot.hardware=mt8695' not in args:
        sys.exit('Unexpected Sheldon boot arguments')
    put('bootargs', 's', args)
    put('linux,initrd-start', 'x', '0', f'{start:x}')
    put('linux,initrd-end', 'x', '0', f'{start+size:x}')
    if struct.unpack_from('<Q', image, 16)[0] + path.stat().st_size > 28 << 20:
        sys.exit('Exceeded decompression window')
    output.write_bytes(blob[:-len(dtb)] + path.read_bytes())
