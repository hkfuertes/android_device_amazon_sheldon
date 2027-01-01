#!/usr/bin/env python3
"""Check the Car target_files ZIP (not the block OTA). Requires aapt2 on PATH."""
import re
import stat
import subprocess
import sys
import tempfile
import zipfile
from pathlib import Path
from xml.etree import ElementTree

with zipfile.ZipFile(sys.argv[1]) as target:
    apps = {Path(p).stem for p in target.namelist() if p.endswith('.apk') and '/overlay/' not in p}
    keep = set('TrebuchetQuickStep SystemUI Settings CarLink CarPlaySettings Telecom CalendarProvider '
               'DocumentsUI Jelly webview Gallery2 InProcessTethering Bluetooth LatinIME'.split())
    omit = set('AudioFX MusicFX Music Eleven TeleService TelephonyProvider SimAppDialog MmsService '
               'WAPPushManager SecureElement CameraExtensionsProxy ManagedProvisioning LocalTransport '
               'BackupRestoreConfirmation SharedStorageBackup WallpaperBackup'.split())
    if keep - apps or omit & apps:
        sys.exit(f'Missing: {sorted(keep - apps)}; unexpected: {sorted(omit & apps)}')
    for lib in ('lib', 'lib64'):
        gralloc = 'VENDOR/' + lib + '/hw/gralloc.'
        alias = target.getinfo(gralloc + 'rogue.so')
        if not stat.S_ISLNK(alias.external_attr >> 16) or target.read(alias) != b'gralloc.mt8695.so':
            sys.exit(f'{alias.filename} must be a symlink, not a second gralloc instance')
        target.getinfo(gralloc + 'mt8695.so')
    assert target.read('VENDOR/firmware/rgx.sh.22.68.54.30') == target.read('VENDOR/firmware/rgx.sh')
    assert target.read('VENDOR/lib/android.hardware.drm@1.1.so')[:5] == b'\x7fELF\x01'
    features = ElementTree.fromstring(target.read('SYSTEM/etc/permissions/sheldon_car.xml'))
    if features.find("unavailable-feature[@name='android.software.managed_users']") is None:
        sys.exit('Work profiles require ManagedProvisioning')
    with tempfile.TemporaryDirectory() as tmp:
        apk = Path(tmp) / 'car.apk'
        apk.write_bytes(target.read('VENDOR/overlay/FrameworksResOverlaySheldonCar.apk'))
        resources = subprocess.check_output(['aapt2', 'dump', 'resources', apk], text=True)
        if not re.search(r'integer/config_customizedMaxCachedProcesses\s+\(\) 12\b', resources):
            sys.exit('Missing Car cache limit')
print(f'CAR_MINIMAL_OK: {len(apps)} non-overlay APK names')
