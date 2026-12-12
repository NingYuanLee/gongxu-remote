"""Generate flat PNG icons for lingqiRemote (stdlib only, no Pillow).

Usage: python tools/make_icons.py <project_root>
Writes:
  AppScope/resources/base/media/app_icon.png   (256x256, full-bleed)
  entry/src/main/resources/base/media/startIcon.png (256x256, rounded corners)
"""
import os
import struct
import sys
import zlib

BG = (42, 91, 215)
FG = (255, 255, 255)
ACCENT = (42, 91, 215)
SS = 3  # supersampling per axis


def write_png(path, w, h, pixels):
    def chunk(tag, data):
        return struct.pack('>I', len(data)) + tag + data + struct.pack('>I', zlib.crc32(tag + data) & 0xffffffff)

    raw = bytearray()
    for y in range(h):
        raw.append(0)
        raw.extend(pixels[y * w * 4:(y + 1) * w * 4])
    data = b'\x89PNG\r\n\x1a\n'
    data += chunk(b'IHDR', struct.pack('>IIBBBBB', w, h, 8, 6, 0, 0, 0))
    data += chunk(b'IDAT', zlib.compress(bytes(raw), 9))
    data += chunk(b'IEND', b'')
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, 'wb') as f:
        f.write(data)


def in_round_rect(x, y, l, t, r, b, rad):
    if x < l or x > r or y < t or y > b:
        return False
    cx = min(max(x, l + rad), r - rad)
    cy = min(max(y, t + rad), b - rad)
    return (x - cx) ** 2 + (y - cy) ** 2 <= rad * rad


def color_at(x, y):
    # x, y in unit coordinates.
    if in_round_rect(x, y, 0.30, 0.22, 0.70, 0.78, 0.03):
        if in_round_rect(x, y, 0.34, 0.27, 0.66, 0.45, 0.015):
            return ACCENT
        return FG
    for col_l in (0.12, 0.78):
        for i in range(5):
            top = 0.22 + i * 0.112
            if in_round_rect(x, y, col_l, top, col_l + 0.10, top + 0.085, 0.02):
                return FG
    return BG


def render(size, rounded):
    px = bytearray(size * size * 4)
    outer = 0.22
    for py in range(size):
        for px_i in range(size):
            r = g = b = a = 0
            for sy in range(SS):
                for sx in range(SS):
                    ux = (px_i + (sx + 0.5) / SS) / size
                    uy = (py + (sy + 0.5) / SS) / size
                    if rounded and not in_round_rect(ux, uy, 0.0, 0.0, 1.0, 1.0, outer):
                        continue
                    c = color_at(ux, uy)
                    r += c[0]
                    g += c[1]
                    b += c[2]
                    a += 255
            n = SS * SS
            idx = (py * size + px_i) * 4
            if a == 0:
                px[idx:idx + 4] = bytes((0, 0, 0, 0))
            else:
                cover = a / (255 * n)
                px[idx] = int(r / (a / 255))
                px[idx + 1] = int(g / (a / 255))
                px[idx + 2] = int(b / (a / 255))
                px[idx + 3] = int(round(255 * cover))
    return px


def main():
    root = sys.argv[1] if len(sys.argv) > 1 else '.'
    size = 256
    write_png(os.path.join(root, 'AppScope', 'resources', 'base', 'media', 'app_icon.png'), size, size, render(size, False))
    write_png(os.path.join(root, 'entry', 'src', 'main', 'resources', 'base', 'media', 'startIcon.png'), size, size, render(size, True))
    print('icons written')


if __name__ == '__main__':
    main()
