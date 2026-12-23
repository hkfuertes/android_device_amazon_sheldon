#!/usr/bin/env python3
"""Run with vendor/lineage/bootanimation/bootanimation.tar. Requires ffmpeg/libx264."""
import re
import subprocess
import sys
import tarfile
from pathlib import Path


def ffmpeg(data, *args):
    return subprocess.check_output(['ffmpeg', '-v', 'error', *args, 'pipe:1'], input=data)


with tarfile.open(sys.argv[1]) as archive:
    logo = archive.extractfile('part3/00460.png').read()

for w, h in [(800, 480), (1024, 600), (1280, 720), (1920, 1080)]:
    # The final LineageOS mark, with three cycling indicators (no fictitious percentage).
    base = ffmpeg(logo, '-i', 'pipe:0', '-vf',
                  f'scale={h}:-2:flags=bicubic+accurate_rnd,pad={w}:{h}:(ow-iw)/2:(oh-ih)/2,format=gray',
                  '-f', 'rawvideo')
    r = h // 100
    frames = bytearray()
    for phase in range(3):
        frame = bytearray(base)
        for dot in range(3):
            for y in range(-r, r+1):
                for x in range(-r, r+1):
                    if x*x + y*y <= r*r:
                        frame[(h*2//3+y)*w + w//2 + (dot-1)*r*5 + x] = 255 if dot == phase else 72
        frames.extend(frame)
    avc = ffmpeg(frames, '-f', 'rawvideo', '-pix_fmt', 'gray', '-s', f'{w}x{h}', '-r', '3',
                 '-i', 'pipe:0', '-pix_fmt', 'yuv420p', '-c:v', 'libx264', '-profile:v', 'baseline',
                 '-g', '1', '-crf', '17', '-threads', '1', '-f', 'h264')
    # One SPS/PPS followed by three independently decodable IDRs, all Annex B.
    nals = re.split(b'\x00\x00\x00?\x01', avc)[1:]
    units = [nal for kind in (7, 8, 5) for nal in ([n for n in nals if n[0] & 31 == kind][:3 if kind == 5 else 1])]
    assert [n[0] & 31 for n in units] == [7, 8, 5, 5, 5]
    stream = b''.join(b'\x00\x00\x00\x01' + n for n in units)
    decoded = ffmpeg(stream, '-xerror', '-f', 'h264', '-i', 'pipe:0', '-pix_fmt', 'gray', '-f', 'rawvideo')
    assert len(decoded) == 3*w*h and len({decoded[i:i+w*h] for i in range(0, len(decoded), w*h)}) == 3
    # The logo's black margin must match the padding after decoding.
    for i in range(0, len(decoded), w*h):
        edge = i + h//2*w + (w-h)//2
        assert not any(decoded[edge-16:edge+32])
    Path(__file__).with_name(f'{w}x{h}.h264').write_bytes(stream)
