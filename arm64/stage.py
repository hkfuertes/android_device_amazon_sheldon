#!/usr/bin/env python3
"""Stage local, matched 1.13 GPU files and the ARM64 kernel outside Git."""
import argparse
import hashlib
from pathlib import Path
import shutil
import subprocess as sp
import sys

here = Path(__file__).resolve().parent
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('kernel', type=Path, help='ARM64 kernel build with TI 1.13 and Car modules')
parser.add_argument('donor', type=Path, help='Root of the matching Nokia Wasp Android 11 dump')
parser.add_argument('dest', type=Path, nargs='?', default=here/'prebuilt')
args = parser.parse_args()
sp.run([sys.executable, here/'check.py', args.kernel], check=True)
image = args.kernel/'out/arch/arm64/boot/Image'
if b'5776728' not in image.read_bytes():
    sys.exit('Expected a 1.13@5776728 kernel, not the original Amazon DDK')
args.dest.mkdir(parents=True, exist_ok=True)
for entry in (here/'wasp.sha256').read_text().splitlines():
    digest, filename = entry.split()
    data = (args.donor/filename).read_bytes()
    if hashlib.sha256(data).hexdigest() != digest:
        sys.exit('Mismatched donor: ' + filename)
    # ARM32 gralloc also imports the existing Amazon ION ABI.
    if filename in ('vendor/lib/libion_mtk.so', 'vendor/lib/libion_ulit.so', 'vendor/lib/libladder.so'):
        continue
    target = args.dest/filename
    # The OMX libraries need Amazon's incompatible 32-bit DpBlitStream ABI.
    # Use a private SONAME and matching DT_NEEDED for the donor's GPU client.
    if filename in ('vendor/lib/libdpframework.so', 'vendor/lib/libgpu_aux.so'):
        name = b'libdpframework.so\0'
        if data.count(name) != 1:
            sys.exit('Unexpected dynamic strings: ' + filename)
        data = data.replace(name, b'libdprogue_mtk.so\0')
        if target.name == 'libdpframework.so':
            target = target.with_name('libdprogue_mtk.so')
    if target.name == 'gralloc.rogue.so':
        target = target.with_name('gralloc.mt8695.so')
    target.parent.mkdir(parents=True, exist_ok=True)
    target.write_bytes(data)
shutil.copyfile(image.with_name('Image.gz-dtb'), args.dest/'Image.gz-dtb')
modules = args.dest/'modules'
modules.mkdir(exist_ok=True)
for dirname in ('g_iphone', 'hid_multitouch'):
    for module in (args.kernel/dirname).glob('*.ko'):
        shutil.copyfile(module, modules/module.name)
print('STAGED: matched GPU, firmware, kernel and modules')
