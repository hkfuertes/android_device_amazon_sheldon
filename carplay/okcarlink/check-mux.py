#!/usr/bin/env python3
"""Run the ARM32 device endpoint against synthetic FunctionFS pipes, not a UDC."""
import os
import plistlib
import select
import struct
import subprocess
import sys
import tempfile
import tty
from pathlib import Path


def read(fd, size):
    data = b''
    while len(data) < size:
        assert select.select([fd], [], [], 5)[0], f'timed out after {len(data)}/{size} bytes'
        chunk = os.read(fd, size - len(data))
        assert chunk, 'unexpected endpoint EOF'
        data += chunk
    return data


def check(ep0, out, incoming):
    magic, size, flags = struct.unpack('<III', read(ep0, 12))
    assert (magic, size, flags) == (3, 66, 0x43)
    desc = read(ep0, size - 12)
    assert struct.unpack_from('<II', desc) == (3, 3)
    for pos in (8, 31):
        assert desc[pos+5:pos+8] == b'\xff\xfe\x02'
        assert (desc[pos+11], desc[pos+18]) == (4, 0x85)
    assert read(ep0, 16) == struct.pack('<IIII', 2, 16, 0, 0)
    for request, index, reply in [(0x52, 4, b'\0'), (0x53, 0, b'\1\0\0\0')]:
        os.write(ep0, struct.pack('<BBHHHB3x', 0xc0, request, 0, index, len(reply), 4))
        assert read(ep0, len(reply)) == reply
    os.write(ep0, struct.pack('8xB3x', 2))  # FUNCTIONFS_ENABLE

    def receive():
        proto, length, word, seq, _ = struct.unpack('!IIIHH', read(incoming, 16))
        assert 16 <= length <= 65536
        return proto, word, seq, read(incoming, length - 16)

    os.write(out, struct.pack('!III8x', 0, 20, 2))
    proto, version, ack, pad = receive()
    assert (proto, version, len(pad)) == (0, 2, 4)

    def send(seq, protocol, payload):
        os.write(out, struct.pack('!IIIHH', protocol, 16 + len(payload), 0xfeedface, seq, ack) + payload)

    def tcp(seq, flags, payload=b''):
        return struct.pack('!HHIIBBH4x', 49152, 62078, seq, seq, 0x50, flags, 512) + payload

    send(0, 2, b'\x07')
    send(1, 6, tcp(0, 0x02))
    proto, _, ack, result = receive()
    assert proto == 1 and result == bytes(4)
    proto, _, ack, reply = receive()
    assert proto == 6 and struct.unpack_from('!HHII', reply) == (62078, 49152, 0, 1) and reply[13] == 0x12
    send(2, 6, tcp(1, 0x10))
    query = plistlib.dumps({'Request': 'GetValue', 'Key': 'DeviceName'})
    send(3, 6, tcp(1, 0x18, struct.pack('!I', len(query)) + query))
    for _ in range(4):
        proto, _, ack, reply = receive()
        assert proto == 6
        if len(reply) > 20:
            assert struct.unpack_from('!I', reply, 20)[0] == len(reply) - 24
            assert plistlib.loads(reply[24:])['Value'] == 'iPhone'
            print('ARM32: EP0, USBMUX v2, Lockdown GetValue OK')
            return
    raise AssertionError('missing Lockdown response')


if __name__ == '__main__':
    _, qemu, sysroot = sys.argv
    binary = Path(__file__).resolve().parent / 'out/okcar-ffs-usbmux'
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        for name in ('system', 'apex'):
            (root / name).symlink_to((Path(sysroot) / name).resolve(strict=True))
        endpoints = root / 'dev/usb-ffs/okcar'
        endpoints.mkdir(parents=True)
        pipes = [os.openpty() for _ in range(3)]
        for i, (_, slave) in enumerate(pipes):
            tty.setraw(slave)
            (endpoints / f'ep{i}').symlink_to(os.ttyname(slave))
        # Bionic ARM32 needs a low PID. Keep all endpoints in a temporary QEMU prefix.
        cmd = ['unshare', '--user', '--map-current-user', '--pid', '--fork', '--mount-proc',
               '--kill-child', qemu, '-L', tmp, '-E', 'LD_LIBRARY_PATH=/apex/com.android.runtime/lib/bionic:/system/lib', binary]
        with subprocess.Popen(cmd, stdin=subprocess.DEVNULL) as child:
            try:
                check(*(master for master, _ in pipes))
            finally:
                # unshare ignores SIGTERM while waiting. --kill-child reaps QEMU on exit.
                child.kill()
                for pair in pipes:
                    for fd in pair:
                        os.close(fd)
