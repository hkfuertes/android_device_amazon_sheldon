#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Send host microphone audio to the Sheldon Car HAL over a selected ADB transport."""
import argparse
import re
import subprocess as sp
import sys
import tempfile
import time
import zipfile


def source(args):
    if args.tone:
        return ['-re', '-f', 'lavfi', '-i', 'sine=frequency=440:sample_rate=24000']
    if sys.platform == 'darwin':
        return ['-f', 'avfoundation', '-i', ':' + (args.device or 'default')]
    if sys.platform == 'win32':
        if not args.device:
            sys.exit('Specify --device with the microphone name from ffmpeg -list_devices true -f dshow -i dummy')
        return ['-f', 'dshow', '-audio_buffer_size', '30', '-i', 'audio=' + args.device]
    return ['-f', 'pulse', '-i', args.device or 'default']


def record(adb, helper, ffmpeg):
    # Check every time, including after a reconnect. Never stop or replace CatPlay.
    cmd = f'[ "$(getprop vendor.carplay.active)" = 0 ] && exec {helper}'
    with tempfile.TemporaryFile() as errors, sp.Popen(
            adb + ['shell', '-T', cmd], stdin=sp.PIPE, stdout=sp.PIPE) as link:
        mic = None
        try:
            print('Waiting for Android to request the microphone...', flush=True)
            if link.stdout.readline().strip() != b'RECORD':
                sys.exit('Could not open the mic bridge. Check ADB and the HDMI dummy.')
            print('Streaming to Sheldon. Ctrl+C to stop.', flush=True)
            mic = sp.Popen(ffmpeg, stdin=sp.DEVNULL, stdout=link.stdin, stderr=errors)
            while link.poll() is None:
                if mic.poll() is not None:
                    # Standby can close the pipe just before adb reports success.
                    try:
                        link.wait(timeout=0.5)
                    except sp.TimeoutExpired:
                        errors.seek(0)
                        sys.stderr.buffer.write(errors.read(2048))
                        sys.exit('FFmpeg stopped. Check input selection and microphone permission.')
                    break
                time.sleep(0.1)
            if link.returncode:
                sys.exit('ADB microphone session disconnected.')
        finally:
            if mic and mic.poll() is None:
                mic.kill()
                mic.wait()
            if link.poll() is None:
                link.kill()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('-s', '--serial', required=True, help='ADB serial or connected IP:port')
    inputs = parser.add_mutually_exclusive_group()
    inputs.add_argument('--device', help='macOS audio index, Linux Pulse source or Windows DirectShow name')
    inputs.add_argument('--tone', action='store_true', help='send a test tone instead of opening the microphone')
    args = parser.parse_args()
    ffmpeg = ['ffmpeg', '-nostdin', '-loglevel', 'error'] + source(args) + [
        '-ac', '1', '-ar', '24000', '-af', 'asetnsamples=n=480:p=0',
        '-f', 's16le', '-flush_packets', '1', 'pipe:1']
    sp.run(['ffmpeg', '-version'], stdout=sp.DEVNULL, check=True)
    adb = ['adb', '-s', args.serial]
    shell = adb + ['shell', '-T']
    check = ('[ "$(id -u)" = 0 ] && [ "$(getprop ro.product.system.name)" = lineage_sheldon_car ] && '
             '[ "$(getprop sys.boot_completed)" = 1 ] && [ "$(getprop vendor.carplay.active)" = 0 ] && '
             '[ -f /vendor/lib/hw/audio.carplay.default.so ] && getprop ro.product.cpu.abi')
    abi = sp.run(shell + [check], stdout=sp.PIPE, timeout=10).stdout.strip()
    if abi not in (b'arm64-v8a', b'armeabi-v7a'):
        sys.exit('Requires Sheldon Car, HDMI dummy, completed boot and root adbd. No settings changed.')
    with zipfile.ZipFile(sys.argv[0]) as bundle:
        binary = bundle.read(abi.decode('ascii'))
    folder = sp.check_output(shell + ['mktemp -d /data/local/sheldon-mic.XXXXXX'], timeout=10).decode().strip()
    if not re.fullmatch(r'/data/local/sheldon-mic\.[a-zA-Z0-9]{6}', folder):
        sys.exit('Unexpected temporary directory')
    helper = folder + '/bridge'
    try:
        sp.run(shell + [f'cat >{helper} && chmod 700 {helper}'], input=binary, check=True, timeout=15)
        while True:
            record(adb, helper, ffmpeg)
    finally:
        sp.run(shell + [f'rm -f {helper}; rmdir {folder}'], timeout=5)


if __name__ == '__main__':
    try:
        main()
    except KeyboardInterrupt:
        print('Stopped.')
    except (OSError, sp.SubprocessError) as error:
        sys.exit(str(error))
