#!/usr/bin/env python3
"""Check the Car target_files ZIP (not the block OTA). Requires aapt2 on PATH."""
import hashlib
import io
import json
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
    apk = target.read('SYSTEM/app/Obtainium/Obtainium.apk')
    if hashlib.sha256(apk).hexdigest() != '0e15ab30650e7b6ef9166e2b81cc09251009fb2430b8544c9d78fdd4819c9010':
        sys.exit('Obtainium must match the signed ARM64 v1.7.6 release')
    assert b'ObtainiumDefaults' in target.read('SYSTEM/etc/init/obtainium.rc')
    with zipfile.ZipFile(io.BytesIO(target.read('SYSTEM/framework/CarLinkDefaults.jar'))) as jar:
        dex = jar.read('classes.dex')
        if not all(s in dex for s in (b'LObtainiumDefaults;', b'\x05mount\0', b'getServiceOrThrow', b'getUserGid')):
            sys.exit('Missing Obtainium first-boot storage service or shared group fix')
    for package, repo, asset in (
            ('org.cromite.cromite', 'uazo/cromite', 'arm64_ChromePublic.apk'),
            ('com.looker.droidify', 'Droid-ify/client', 'app-release.apk')):
        record = json.loads(target.read(f'SYSTEM/etc/obtainium/{package}.json'))
        assert record['id'] == package and record['url'] == 'https://github.com/' + repo
        settings = json.loads(record['additionalSettings'])
        pattern = re.compile(settings['apkFilterRegEx'])
        assert not settings['includePrereleases'] and pattern.search(asset)
        assert not any(pattern.search(name) for name in ('arm64_SystemWebView.apk', 'arm_ChromePublic.apk', 'app-debug.apk'))
        (name, url), = json.loads(record['apkUrls'])
        assert name == asset and url.startswith(record['url'] + '/releases/download/') and url.endswith('/' + asset)
    print('OBTAINIUM_ARM64_AND_SOURCES_OK')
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
