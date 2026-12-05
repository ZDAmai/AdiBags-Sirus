"""Generate the original, small WoW-compatible beveled quality rim and shimmer atlas.

No image libraries required. TGA is uncompressed 32-bit BGRA, bottom-up,
matching stock 3.3.5 texture support. Each atlas tile has a transparent gutter.
"""
from pathlib import Path
from math import hypot, exp
from struct import pack

ASSETS = Path(__file__).resolve().parents[1] / "AdiBags" / "assets"
FRAMES = 16
GRID = 4
TILE = 32


def clamp(x):
    return max(0, min(1, x))


def distance(x, y):
    """Signed distance to a rounded rectangle, in normalized coordinates."""
    qx, qy = abs(x - .5) - .415, abs(y - .5) - .415
    return hypot(max(qx, 0), max(qy, 0)) + min(max(qx, qy), 0) - .07


def rim(x, y):
    d = -distance(x, y)
    coverage = clamp(d * 96 + .5) * clamp((.087 - d) * 96 + .5)
    # Dark edge, polished raised face, darker inset lip.
    if d < .019:
        light = .12 + .25 * clamp(d / .019)
    elif d < .044:
        light = .76 + .18 * (1 - (x + y) / 2)
    elif d < .067:
        light = .56 + .18 * (1 - (x + y) / 2)
    else:
        light = .17
    return light, coverage


def perimeter(x, y):
    # Clockwise from top left; choose nearest edge and project onto it.
    edge = min(range(4), key=lambda i: (y, 1-x, 1-y, x)[i])
    return (x + edge if edge == 0 else
            y + edge if edge == 1 else
            1-x + edge if edge == 2 else 1-y + edge) / 4


def wave(x, y, frame):
    d = -distance(x, y)
    band = clamp((d - .012) * 70) * clamp((.066 - d) * 70)
    # A short, smooth moving highlight (not a full-frame flash).
    offset = (perimeter(x, y) - frame / FRAMES + .5) % 1 - .5
    strength = exp(-.5 * (offset / .065) ** 2)
    return 1, band * strength


def tga(path, width, height, pixel):
    data = bytearray(pack("<BBBHHBHHHHBB", 0, 0, 2, 0, 0, 0, 0, 0,
                          width, height, 32, 8))
    # Sample each source pixel 4x4, averaging premultiplied intensity.
    for j in reversed(range(height)):
        for i in range(width):
            lsum = asum = 0
            for sy in range(4):
                for sx in range(4):
                    light, alpha = pixel(i + (sx + .5)/4, j + (sy + .5)/4)
                    lsum += light * alpha
                    asum += alpha
            gray = round(clamp(lsum/asum if asum else 0) * 255)
            data.extend((gray, gray, gray, round(clamp(asum / 16) * 255)))
    path.write_bytes(data)


def atlas_pixel(x, y):
    col, row = int(x // TILE), int(y // TILE)
    u, v = (x % TILE - 1) / (TILE - 2), (y % TILE - 1) / (TILE - 2)
    if not (0 <= u <= 1 and 0 <= v <= 1):
        return 0, 0
    return wave(u, v, row * GRID + col)


if __name__ == "__main__":
    tga(ASSETS / "SirusQualityRim.tga", 64, 64, lambda x, y: rim(x/64, y/64))
    tga(ASSETS / "SirusQualityWave.tga", GRID*TILE, GRID*TILE, atlas_pixel)
