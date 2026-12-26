"""Run the pinned upstream installer on a stock, pre-amonet image. Linux x86_64 host."""
import hashlib
from pathlib import Path
import struct
import subprocess
import sys
import tempfile
import zipfile

arm64_ramdisk = sys.argv[1:2] == ['--arm64-ramdisk']
stock, output = map(Path, sys.argv[2:] if arm64_ramdisk else sys.argv[1:])
target = 'arm64-v8a' if arm64_ramdisk else 'armeabi-v7a'
apk = Path(__file__).with_name('Magisk-v31.1.apk')
if hashlib.sha256(apk.read_bytes()).hexdigest() != '89cefac0a318afa39fb3880c45c87b036c05bc1ebf02a7a715b7f8d7c26ac6e7':
    sys.exit('Unexpected Magisk APK')

with tempfile.TemporaryDirectory(dir=output.parent) as tmp, zipfile.ZipFile(apk) as z:
    work = Path(tmp)
    (work / 'boot_patch.sh').write_bytes(z.read('assets/boot_patch.sh'))
    for binary in ('magiskboot', 'magiskinit', 'magisk', 'init-ld'):
        abi = 'x86_64' if binary == 'magiskboot' else target
        (work / binary).write_bytes(z.read(f'lib/{abi}/lib{binary}.so'))
    subprocess.run(['bash', '-c', '''
        ui_print() { echo "$@"; }
        abort() { echo "$@" >&2; exit 1; }
        SOURCEDMODE=true BOOTMODE=false KEEPVERITY=true KEEPFORCEENCRYPT=true
        source ./boot_patch.sh "$1"
    ''', 'magisk', str(stock.resolve())], cwd=work, check=True)

    before = stock.read_bytes()
    patched = work / 'new-boot.img'
    after = patched.read_bytes()
    page, = struct.unpack_from('<I', before, 36)
    size, = struct.unpack_from('<I', before, 8)
    if (before[:8] != b'ANDROID!' or before[:16] != after[:16] or
            before[20:576] != after[20:576] or before[608:page+size] != after[608:page+size]):
        sys.exit('Magisk changed the kernel, DTB or boot parameters')
    subprocess.run(['./magiskboot', 'unpack', 'new-boot.img'], cwd=work, check=True)
    for entry in ('overlay.d/sbin/magisk.xz', '.backup/init.xz'):
        subprocess.run(['./magiskboot', 'cpio', 'ramdisk.cpio', 'exists ' + entry],
                       cwd=work, check=True)
    if arm64_ramdisk:
        # The ARM64 DTB needs the new compressed length before final mkbootimg.
        offset = page + (size + page - 1) // page * page
        length, = struct.unpack_from('<I', after, 16)
        if not length or offset + length > len(after):
            sys.exit('Invalid patched ramdisk bounds')
        output.write_bytes(after[offset:offset+length])
    else:
        patched.replace(output)
