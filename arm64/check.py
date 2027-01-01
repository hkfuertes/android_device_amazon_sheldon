"""Offline build checks only. Not a boot, graphics or ABI conformance test."""
from pathlib import Path
import struct
import sys
import zlib

if not __debug__:
    raise SystemExit('Run without -O')
work = Path(sys.argv[1])
out = work / 'out'
boot = out / 'arch/arm64/boot'
config = (out / '.config').read_text().splitlines()
for key in ('ARM64', 'ARM64_4K_PAGES', 'COMPAT', 'COMPAT_BINFMT_ELF', 'MACH_MT8695',
            'MTK_TIMER', 'ARM_PSCI_FW', 'USB_MTU3_DUAL_ROLE', 'ANDROID_BINDER_IPC',
            'MTK_ION', 'ROGUE_GE8300', 'MTK_VIDEOCODEC_DRIVER'):
    assert f'CONFIG_{key}=y' in config, key
assert 'CONFIG_ANDROID_BINDER_IPC_32BIT=y' not in config
symbols = [line.split()[-1] for line in (out / 'System.map').read_text().splitlines()]
for sym in ('compat_sys_execve', 'compat_sys_ioctl', 'compat_ion_ioctl', 'binder_ioctl',
            'pvr_compat_ioctl', 'PVRSRVDriverInit', 'mtk_timer_get_cnt'):
    assert sym in symbols, sym
assert symbols.count('vcodec_unlocked_compat_ioctl') == 2  # decoder and encoder
if b'5776728' in (boot / 'Image').read_bytes():
    assert 'ge_ioctl' in symbols and 'ion_dma_buf_vmap' in symbols
    profile = (work / 'k44/drivers/gpu/img-rogue/profile/config_kernel.h').read_text().splitlines()
    assert '#define UPDATE_FENCE_CHECKPOINT_COUNT 2' in profile
    assert '#define CACHEFLUSH_NO_KMRBF_USING_UMVA' in profile

blob = (boot / 'Image.gz-dtb').read_bytes()
stream = zlib.decompressobj(31)
raw = stream.decompress(blob)
assert stream.eof and raw == (boot / 'Image').read_bytes() and raw[56:60] == b'ARM\x64'
offset, footprint, flags = struct.unpack_from('<QQQ', raw, 8)
assert offset == 0x80000 and flags & 15 == 10 and footprint >= len(raw)
dtb = stream.unused_data
assert dtb == (boot / 'dts/mediatek/sheldon.dtb').read_bytes()
assert struct.unpack_from('>II', dtb) == (0xd00dfeed, len(dtb))
assert b'mediatek,discth\0' in dtb and b'mediatek,mt6577-timer\0' in dtb
assert footprint + len(dtb) <= 28 * 1024**2  # dual-architecture LK output window
release = (out / 'include/config/kernel.release').read_bytes().strip()
for name in ('g_iphone', 'iap2_char', 'iap2_hid', 'iap2_scan', 'iap2_usb_bulk', 'hid-multitouch'):
    folder = 'hid_multitouch' if name == 'hid-multitouch' else 'g_iphone'
    data = (work / folder / (name + '.ko')).read_bytes()
    assert data[:6] == b'\x7fELF\x02\x01' and struct.unpack_from('<H', data, 18)[0] == 183, name
    assert b'vermagic=' + release + b' ' in data, name
print(f'SHELDON_ARM64_OK {release.decode()}: {len(blob)} bytes, footprint {footprint}, DTB {len(dtb)}, 6 modules')
