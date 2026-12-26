#!/usr/bin/env python3
"""Make boot-only TWRP packages from a Sheldon build and its stock ARM32 boot."""
import argparse
import hashlib
from pathlib import Path
import struct
import subprocess as sp
import sys
import tempfile
from zipfile import ZipFile, ZipInfo

META = 'META-INF/com/google/android/'
BOOT = '/dev/block/platform/soc/11230000.mmc/by-name/boot'


def package(dest, updater, image, label):
    # range_sha1 reads whole 4 KiB blocks. Keep the 2 KiB boot page size.
    image += bytes(-len(image) % 4096)
    # The loader reads only the first 1 KiB of the real header. Only v1's
    # header_size word may be discarded, never arguments or a recovery DTBO.
    if (len(image) > 16 << 20 or image[:8] != b'ANDROID!'
            or image[1024:2048] != bytes(620) + struct.pack('<I', 1648) + bytes(400)):
        raise SystemExit('Unexpected data in second half of Sheldon v1 header')
    script = f'''assert(getprop("ro.product.device") == "sheldon" || abort("Requires sheldon"));
ui_print("Sheldon: {label} (boot only)");
assert(package_extract_file("boot.img", "{BOOT}"));
assert(range_sha1("{BOOT}", "2,0,{len(image)//4096}") == "{hashlib.sha1(image).hexdigest()}" || abort("Boot readback failed"));
ui_print("Boot readback OK");
'''
    with ZipFile(dest, 'x') as out:
        for name, data in [(META+'update-binary', updater), (META+'updater-script', script.encode()),
                           ('boot.img', image)]:
            info = ZipInfo(name)
            info.external_attr = (0o100755 if name.endswith('binary') else 0o100644) << 16
            out.writestr(info, data)
    with ZipFile(dest) as out:
        if out.testzip() or out.read('boot.img') != image:
            raise SystemExit('Bad TWRP archive')
    return f'{hashlib.sha256(dest.read_bytes()).hexdigest()}  {dest.name}\n'


parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('work', type=Path, help='Completed arm64/build.sh directory')
parser.add_argument('stock', type=Path, help='Unmodified ARM32 boot.img.stock')
parser.add_argument('ota', type=Path, help='Matching trusted LineageOS 20 Car OTA')
parser.add_argument('output', type=Path, help='New directory for both ZIPs')
args = parser.parse_args()
stock = args.stock.read_bytes()
with ZipFile(args.ota) as ota:
    ref = ota.read('boot.img')
    updater = ota.read(META+'update-binary')
    script = ota.read(META+'updater-script')
size = struct.unpack_from('<I', stock, 8)[0]
if (BOOT.encode() not in script or ref[:16] != stock[:16] or ref[2048:2048+size] != stock[2048:2048+size]
        or updater[:6] != b'\x7fELF\x01\x01' or updater[18:20] != b'\x28\x00'):
    sys.exit('Expected matching Sheldon ARM32 kernel and updater')
with tempfile.TemporaryDirectory() as tmp:
    image = Path(tmp) / 'boot.img'
    sp.run([sys.executable, Path(__file__).with_name('boot.py'), args.work, args.stock, image], check=True)
    sp.run([sys.executable, Path(__file__).with_name('smoke.py'), args.work, image], check=True)
    args.output.mkdir()
    hashes = package(args.output/'sheldon-arm32-stock.zip', updater, stock, 'stock ARM32')
    hashes += package(args.output/'sheldon-arm64-probe.zip', updater, image.read_bytes(), 'experimental ARM64')
    (args.output/'SHA256SUMS').write_text(hashes)
    print(hashes, end='')
