"""Create/convert an original 640x200 looping landscape for VGA mode 13h.

Usage (on the host, not DOS): python ASSETS.PY [your_640x200_image.png]
Requires Pillow. The generated files are included, so wmake does not need Python.
The palette occupies indices 16..31; the existing bird and UI keep indices 0..15.
"""
from pathlib import Path
import math
import sys
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent
W, H = 640, 200
# RGB values are multiples of 4 for the VGA's 6-bit DAC.
COLORS = [(24, 40, 76), (32, 56, 100), (48, 76, 124), (72, 100, 144),
          (100, 124, 160), (156, 164, 184), (216, 208, 192), (248, 224, 172),
          (68, 84, 112), (60, 72, 88), (44, 64, 76), (32, 52, 64),
          (28, 44, 48), (48, 76, 68), (80, 104, 84), (124, 140, 108)]


def make_landscape():
    """Periodic hills + clouds, so the final column joins the first naturally."""
    im = Image.new('RGB', (W, H))
    d = ImageDraw.Draw(im)
    for y in range(H):
        d.line((0, y, W - 1, y), fill=COLORS[min(4, y * 5 // 148)])
    # Clouds are rendered at translated positions to wrap cleanly at the seam.
    for cx, cy, r in [(40, 39, 19), (176, 61, 13), (309, 34, 23),
                       (476, 55, 17), (633, 29, 15)]:
        for dx in (-W, 0, W):
            x = cx + dx
            d.ellipse((x-r*2, cy, x+r*2, cy+r), fill=COLORS[5])
            d.ellipse((x-r, cy-r//2, x+r, cy+r//2), fill=COLORS[6])
    # Periodic ridgelines: no hard edge when the horizontal offset wraps.
    for base, amp, period, color, phase in [(120, 21, 3, 8, .2), (143, 17, 4, 9, 1.1),
                                               (158, 13, 5, 10, .7), (180, 9, 7, 11, 2.0)]:
        for x in range(W):
            t = 2 * math.pi * x / W
            y = int(base + amp * (0.65 * math.sin(period*t+phase) + 0.35*math.sin(2*period*t)))
            d.line((x, y, x, H-1), fill=COLORS[color])
    return im


def convert(source):
    if source.size != (W, H):
        raise SystemExit(f'Expected an image of {W}x{H} pixels, got {source.size}.')
    source = source.convert('RGB')
    # Map each pixel to the nearest of the 16 reserved background colors.
    cache = {}
    result = bytearray()
    pixels = source.tobytes()
    for color in zip(pixels[::3], pixels[1::3], pixels[2::3]):
        if color not in cache:
            cache[color] = 16 + min(range(len(COLORS)), key=lambda i:
                sum((c - p) ** 2 for c, p in zip(color, COLORS[i])))
        result.append(cache[color])
    (ROOT / 'BG.BIN').write_bytes(result)
    (ROOT / 'BG.PAL').write_bytes(bytes(c // 4 for rgb in COLORS for c in rgb))
    preview = Image.new('RGB', (W, H))
    preview.putdata([COLORS[i - 16] for i in result])
    preview.save(ROOT / 'BG.PNG')


if __name__ == '__main__':
    convert(Image.open(sys.argv[1]) if len(sys.argv) > 1 else make_landscape())
    print('BG.BIN (128000 bytes), BG.PAL (48 bytes), BG.PNG written.')
