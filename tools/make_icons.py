"""Generate the mod's icon set: one DDS per stat/category/UI button, plus PNG
copies for the browser preview.

No third-party libraries: the glyphs are rasterised here, downsampled 2x for
smooth edges, written as uncompressed A8R8G8B8 DDS (what the SCFA UI loader
expects; the client does not read PNG for UI textures) and as PNG for the
preview page.

Usage:
    python3 tools/make_icons.py
"""

from pathlib import Path
import struct
import zlib

ROOT = Path(__file__).resolve().parents[1]
DDS_DIR = ROOT / 'mods/current/RoguelikeUI/textures'
PNG_DIR = ROOT / 'preview/icons'

MASTER = 64
FINAL = 32

# palette
STEEL = (214, 231, 240, 255)
DIM = (150, 176, 191, 255)
HEALTH = (232, 116, 116, 255)
DAMAGE = (242, 158, 96, 255)
ROF = (243, 210, 116, 255)
RANGE = (118, 214, 202, 255)
PROJ = (136, 182, 242, 255)
SPLASH = (238, 132, 112, 255)
SPEED = (144, 217, 154, 255)
BUILD = (176, 226, 214, 255)
MASS = (150, 206, 255, 255)
ENERGY = (247, 226, 120, 255)
REGEN = (150, 226, 170, 255)
SHIELD = (150, 190, 250, 255)
DROPS = (232, 172, 118, 255)

CAT = {
    'cat_land': (159, 209, 138, 255),
    'cat_navy': (111, 184, 232, 255),
    'cat_air': (182, 163, 239, 255),
    'cat_structures': (213, 193, 132, 255),
    'cat_drops': (226, 160, 106, 255),
    'cat_economy': (127, 217, 196, 255),
    'cat_special': (224, 138, 192, 255),
    'cat_acu': (143, 184, 255, 255),
    'cat_shield': (168, 154, 246, 255),
    'cat_regen': (150, 226, 170, 255),
}


class Canvas:
    def __init__(self, size=MASTER):
        self.size = size
        self.px = [(0, 0, 0, 0)] * (size * size)

    def blend(self, x, y, color, alpha=1.0):
        if x < 0 or y < 0 or x >= self.size or y >= self.size:
            return
        if alpha <= 0:
            return
        r, g, b, a = color
        a = int(round(a * alpha))
        if a <= 0:
            return
        index = y * self.size + x
        br, bg, bb, ba = self.px[index]
        # straight-alpha over
        sa = a / 255.0
        da = ba / 255.0
        outa = sa + da * (1 - sa)
        if outa <= 0:
            self.px[index] = (0, 0, 0, 0)
            return
        self.px[index] = (
            int(round((r * sa + br * da * (1 - sa)) / outa)),
            int(round((g * sa + bg * da * (1 - sa)) / outa)),
            int(round((b * sa + bb * da * (1 - sa)) / outa)),
            int(round(outa * 255)),
        )

    def rect(self, x0, y0, x1, y1, color):
        for y in range(int(round(y0)), int(round(y1))):
            for x in range(int(round(x0)), int(round(x1))):
                self.blend(x, y, color)

    def round_rect(self, x0, y0, x1, y1, radius, color):
        for y in range(int(y0), int(y1)):
            for x in range(int(x0), int(x1)):
                dx = 0
                dy = 0
                if x < x0 + radius:
                    dx = x0 + radius - x
                elif x > x1 - radius - 1:
                    dx = x - (x1 - radius - 1)
                if y < y0 + radius:
                    dy = y0 + radius - y
                elif y > y1 - radius - 1:
                    dy = y - (y1 - radius - 1)
                if dx * dx + dy * dy <= radius * radius:
                    self.blend(x, y, color)

    def disc(self, cx, cy, radius, color):
        r2 = radius * radius
        for y in range(int(cy - radius) - 1, int(cy + radius) + 2):
            for x in range(int(cx - radius) - 1, int(cx + radius) + 2):
                if (x + 0.5 - cx) ** 2 + (y + 0.5 - cy) ** 2 <= r2:
                    self.blend(x, y, color)

    def ring(self, cx, cy, outer, inner, color):
        o2 = outer * outer
        i2 = inner * inner
        for y in range(int(cy - outer) - 1, int(cy + outer) + 2):
            for x in range(int(cx - outer) - 1, int(cx + outer) + 2):
                d = (x + 0.5 - cx) ** 2 + (y + 0.5 - cy) ** 2
                if i2 <= d <= o2:
                    self.blend(x, y, color)

    def arc(self, cx, cy, radius, width, start_deg, end_deg, color):
        import math
        steps = max(24, int(radius * 3))
        for i in range(steps + 1):
            angle = math.radians(start_deg + (end_deg - start_deg) * i / steps)
            x = cx + math.cos(angle) * radius
            y = cy + math.sin(angle) * radius
            self.disc(x, y, width / 2.0, color)

    def line(self, x0, y0, x1, y1, width, color):
        import math
        length = math.hypot(x1 - x0, y1 - y0)
        steps = max(1, int(length * 2))
        for i in range(steps + 1):
            t = i / float(steps)
            self.disc(x0 + (x1 - x0) * t, y0 + (y1 - y0) * t, width / 2.0, color)

    def poly(self, points, color):
        ys = [p[1] for p in points]
        ymin = int(min(ys))
        ymax = int(max(ys))
        for y in range(ymin, ymax + 1):
            xs = []
            n = len(points)
            for i in range(n):
                x0, y0 = points[i]
                x1, y1 = points[(i + 1) % n]
                if y0 == y1:
                    continue
                if (y0 <= y + 0.5 < y1) or (y1 <= y + 0.5 < y0):
                    t = (y + 0.5 - y0) / (y1 - y0)
                    xs.append(x0 + (x1 - x0) * t)
            xs.sort()
            for i in range(0, len(xs) - 1, 2):
                for x in range(int(round(xs[i])), int(round(xs[i + 1]))):
                    self.blend(x, y, color)

    def downsample(self, factor=2):
        out = Canvas(self.size // factor)
        for y in range(out.size):
            for x in range(out.size):
                acc = [0, 0, 0, 0]
                for dy in range(factor):
                    for dx in range(factor):
                        r, g, b, a = self.px[(y * factor + dy) * self.size + x * factor + dx]
                        acc[0] += r * a
                        acc[1] += g * a
                        acc[2] += b * a
                        acc[3] += a
                if acc[3] == 0:
                    out.px[y * out.size + x] = (0, 0, 0, 0)
                else:
                    out.px[y * out.size + x] = (
                        int(round(acc[0] / acc[3])),
                        int(round(acc[1] / acc[3])),
                        int(round(acc[2] / acc[3])),
                        int(round(acc[3] / (factor * factor))),
                    )
        return out

    def rgba_rows(self):
        for y in range(self.size):
            row = bytearray()
            for x in range(self.size):
                r, g, b, a = self.px[y * self.size + x]
                row += bytes((r, g, b, a))
            yield bytes(row)


# ----------------------------------------------------------------- drawing

def draw(name):
    c = Canvas()
    if name == 'health':
        c.disc(22, 25, 12, HEALTH)
        c.disc(42, 25, 12, HEALTH)
        c.poly([(10, 28), (54, 28), (32, 56)], HEALTH)
    elif name == 'damage':
        c.poly([(32, 6), (38, 24), (56, 20), (42, 32), (56, 44), (38, 40), (32, 58),
                (26, 40), (8, 44), (22, 32), (8, 20), (26, 24)], DAMAGE)
        c.disc(32, 32, 6, (255, 246, 232, 255))
    elif name == 'rof':
        c.ring(32, 32, 24, 18, ROF)
        c.line(32, 32, 32, 15, 6, ROF)
        c.line(32, 32, 44, 38, 6, ROF)
        c.disc(32, 32, 4, (255, 250, 226, 255))
    elif name == 'range':
        c.arc(32, 34, 24, 5, 200, 340, RANGE)
        c.arc(32, 34, 15, 5, 200, 340, RANGE)
        c.disc(32, 34, 4, RANGE)
        c.rect(30, 36, 34, 50, RANGE)
    elif name == 'projspeed':
        c.poly([(16, 26), (36, 26), (36, 16), (54, 32), (36, 48), (36, 38), (16, 38)], PROJ)
        c.rect(6, 28, 13, 36, PROJ)
    elif name == 'splash':
        c.disc(32, 32, 11, SPLASH)
        for deg in range(0, 360, 45):
            import math
            a = math.radians(deg)
            x = 32 + math.cos(a) * 22
            y = 32 + math.sin(a) * 22
            c.disc(x, y, 4, SPLASH)
        c.ring(32, 32, 27, 25, SPLASH)
    elif name == 'speed':
        c.poly([(10, 14), (30, 32), (10, 50), (10, 38), (20, 32), (10, 26)], SPEED)
        c.poly([(28, 14), (48, 32), (28, 50), (28, 38), (38, 32), (28, 26)], SPEED)
        c.rect(46, 28, 56, 36, SPEED)
    elif name == 'buildpower':
        c.ring(22, 42, 13, 6, BUILD)
        c.line(28, 36, 50, 14, 8, BUILD)
        c.poly([(46, 8), (58, 20), (50, 26), (40, 16)], BUILD)
    elif name == 'mass':
        for i in range(6):
            import math
            a0 = math.radians(60 * i)
            a1 = math.radians(60 * (i + 1))
            c.line(32 + math.cos(a0) * 22, 32 + math.sin(a0) * 22,
                   32 + math.cos(a1) * 22, 32 + math.sin(a1) * 22, 6, MASS)
        c.disc(32, 32, 5, MASS)
    elif name == 'energy':
        c.poly([(38, 6), (18, 36), (30, 36), (26, 58), (46, 28), (34, 28)], ENERGY)
    elif name == 'regen':
        c.rect(26, 12, 38, 52, REGEN)
        c.rect(12, 26, 52, 38, REGEN)
        c.ring(32, 32, 28, 25, (110, 200, 150, 255))
    elif name == 'shield':
        c.poly([(32, 8), (52, 18), (48, 42), (32, 56), (16, 42), (12, 18)], SHIELD)
        c.poly([(32, 16), (45, 23), (42, 39), (32, 48), (22, 39), (19, 23)], (26, 44, 66, 255))
        c.line(32, 18, 32, 46, 4, SHIELD)
    elif name == 'dropsize':
        c.round_rect(14, 26, 50, 56, 4, DROPS)
        c.rect(14, 38, 50, 43, (40, 30, 24, 120))
        c.rect(29, 6, 35, 20, DROPS)
        c.poly([(20, 20), (44, 20), (32, 30)], DROPS)
    elif name == 'dropinterval':
        c.rect(16, 8, 48, 13, DROPS)
        c.rect(16, 51, 48, 56, DROPS)
        c.poly([(20, 14), (44, 14), (32, 32)], DROPS)
        c.poly([(20, 50), (44, 50), (32, 32)], DROPS)
    elif name == 'cat_land':
        col = CAT['cat_land']
        c.round_rect(8, 34, 56, 52, 5, col)
        c.round_rect(20, 22, 44, 36, 3, col)
        c.rect(42, 26, 58, 31, col)
        for x in (16, 28, 40, 50):
            c.disc(x, 53, 4, col)
    elif name == 'cat_navy':
        col = CAT['cat_navy']
        c.poly([(8, 34), (56, 34), (46, 52), (18, 52)], col)
        c.rect(30, 10, 35, 34, col)
        c.poly([(26, 18), (46, 18), (40, 26), (26, 26)], col)
        c.arc(22, 56, 8, 3, 200, 340, col)
        c.arc(44, 56, 8, 3, 200, 340, col)
    elif name == 'cat_air':
        col = CAT['cat_air']
        c.poly([(32, 6), (37, 28), (56, 38), (56, 44), (37, 38), (36, 50), (46, 56),
                (46, 59), (32, 55), (18, 59), (18, 56), (28, 50), (27, 38), (8, 44),
                (8, 38), (27, 28)], col)
    elif name == 'cat_structures':
        col = CAT['cat_structures']
        c.poly([(32, 8), (58, 26), (6, 26)], col)
        c.rect(12, 26, 52, 54, col)
        c.rect(26, 40, 38, 54, (30, 34, 40, 255))
        c.rect(16, 32, 23, 38, (255, 250, 226, 180))
        c.rect(41, 32, 48, 38, (255, 250, 226, 180))
    elif name == 'cat_drops':
        col = CAT['cat_drops']
        c.arc(32, 34, 24, 6, 180, 360, col)
        c.line(10, 34, 24, 48, 3, col)
        c.line(54, 34, 40, 48, 3, col)
        c.line(32, 10, 32, 46, 3, col)
        c.round_rect(22, 44, 42, 58, 3, col)
    elif name == 'cat_economy':
        col = CAT['cat_economy']
        c.rect(12, 38, 20, 56, col)
        c.rect(26, 28, 34, 56, col)
        c.rect(40, 18, 48, 56, col)
        c.line(46, 22, 54, 10, 4, col)
        c.poly([(50, 6), (58, 10), (50, 14)], col)
    elif name == 'cat_special':
        col = CAT['cat_special']
        c.poly([(32, 6), (39, 25), (58, 32), (39, 39), (32, 58), (25, 39), (6, 32), (25, 25)], col)
        c.disc(32, 32, 6, (255, 246, 250, 255))
    elif name == 'cat_acu':
        col = CAT['cat_acu']
        c.arc(32, 32, 22, 12, 180, 360, col)
        c.rect(10, 32, 54, 40, col)
        c.rect(14, 40, 50, 54, col)
        c.rect(22, 38, 42, 46, (24, 32, 44, 255))
        c.rect(44, 12, 47, 30, col)
    elif name == 'gear':
        col = STEEL
        c.ring(32, 32, 21, 12, col)
        import math
        for i in range(8):
            a = math.radians(45 * i)
            x = 32 + math.cos(a) * 24
            y = 32 + math.sin(a) * 24
            c.round_rect(x - 5, y - 5, x + 5, y + 5, 2, col)
        c.disc(32, 32, 5, col)
    elif name == 'pin':
        c.disc(32, 24, 13, STEEL)
        c.poly([(22, 32), (42, 32), (32, 58)], STEEL)
        c.disc(32, 23, 5, (24, 32, 44, 255))
    elif name == 'collapse':
        c.rect(14, 28, 50, 36, DIM)
        c.line(20, 12, 32, 22, 5, DIM)
        c.line(44, 12, 32, 22, 5, DIM)
    elif name == 'arrow-left':
        c.line(14, 32, 48, 32, 6, STEEL)
        c.line(32, 18, 16, 32, 6, STEEL)
        c.line(32, 46, 16, 32, 6, STEEL)
    elif name == 'arrow-right':
        c.line(16, 32, 50, 32, 6, STEEL)
        c.line(32, 18, 48, 32, 6, STEEL)
        c.line(32, 46, 48, 32, 6, STEEL)
    elif name == 'arrow-up':
        c.line(32, 14, 32, 50, 6, STEEL)
        c.line(18, 30, 32, 14, 6, STEEL)
        c.line(46, 30, 32, 14, 6, STEEL)
    elif name == 'arrow-down':
        c.line(32, 14, 32, 50, 6, STEEL)
        c.line(18, 34, 32, 50, 6, STEEL)
        c.line(46, 34, 32, 50, 6, STEEL)
    elif name == 'close':
        c.line(18, 18, 46, 46, 6, STEEL)
        c.line(46, 18, 18, 46, 6, STEEL)
    elif name == 'vet':
        # Three chevrons: one per veterancy level.
        for i, y in enumerate((16, 30, 44)):
            c.line(16, y + 8, 32, y, 6, ROF)
            c.line(48, y + 8, 32, y, 6, ROF)
    elif name == 'income':
        c.line(20, 52, 44, 22, 6, MASS)
        c.poly([(32, 8), (52, 26), (38, 26), (38, 34), (26, 34), (26, 26), (12, 26)], MASS)
        c.ring(48, 48, 10, 5, (232, 206, 140, 255))
    elif name == 'mass_total':
        # A stack of coins: total mass handed over.
        c.rect(16, 44, 48, 50, MASS)
        c.disc(32, 44, 16, MASS)
        c.rect(16, 26, 48, 34, (120, 176, 236, 255))
        c.disc(32, 26, 16, (120, 176, 236, 255))
        c.rect(16, 14, 48, 20, (150, 206, 255, 255))
        c.disc(32, 14, 16, (150, 206, 255, 255))
    elif name == 'shield_size':
        c.arc(32, 32, 24, 4, 0, 360, SHIELD)
        c.arc(32, 32, 15, 3, 0, 360, SHIELD)
        c.line(32, 20, 32, 44, 4, SHIELD)
        c.line(20, 32, 44, 32, 4, SHIELD)
        c.poly([(32, 4), (38, 12), (26, 12)], SHIELD)
    elif name == 'regen_flat':
        c.rect(26, 14, 38, 50, REGEN)
        c.rect(14, 26, 50, 38, REGEN)
        c.ring(46, 46, 10, 6, (110, 190, 140, 255))
    elif name == 'spawned':
        # Three small units stepping out of a box.
        c.rect(8, 34, 26, 52, DROPS)
        c.disc(40, 16, 8, DROPS)
        c.rect(34, 24, 46, 40, DROPS)
        c.disc(52, 34, 7, DROPS)
        c.rect(46, 41, 58, 54, DROPS)
    elif name == 'killline':
        # Crosshair over a progress bar: kills towards the next pick.
        c.arc(32, 30, 18, 4, 0, 360, DAMAGE)
        c.line(32, 6, 32, 16, 4, DAMAGE)
        c.line(32, 44, 32, 50, 4, DAMAGE)
        c.line(8, 30, 18, 30, 4, DAMAGE)
        c.line(46, 30, 56, 30, 4, DAMAGE)
        c.rect(10, 54, 54, 60, (70, 84, 96, 255))
        c.rect(10, 54, 34, 60, (144, 217, 154, 255))
    elif name == 'cat_shield':
        col = CAT['cat_shield']
        c.poly([(32, 6), (54, 16), (54, 34), (32, 58), (10, 34), (10, 16)], col)
        c.poly([(32, 14), (46, 21), (46, 33), (32, 48), (18, 33), (18, 21)], (28, 30, 46, 255))
    elif name == 'cat_regen':
        col = CAT['cat_regen']
        c.arc(32, 32, 20, 10, 40, 320, col)
        c.poly([(44, 8), (58, 16), (42, 22)], col)
    elif name == 'cost':
        c.ring(32, 32, 22, 16, (232, 206, 140, 255))
        c.rect(24, 24, 40, 40, (232, 206, 140, 255))
    else:
        raise SystemExit('unknown icon: ' + name)
    return c


NAMES = [
    'health', 'damage', 'rof', 'range', 'projspeed', 'splash', 'speed', 'buildpower',
    'mass', 'energy', 'regen', 'shield', 'dropsize', 'dropinterval', 'cost',
    'cat_land', 'cat_navy', 'cat_air', 'cat_structures', 'cat_drops', 'cat_economy',
    'cat_special', 'cat_acu',
    'vet', 'income', 'mass_total', 'shield_size', 'regen_flat', 'spawned', 'killline',
    'cat_shield', 'cat_regen',
    'gear', 'pin', 'collapse', 'arrow-left', 'arrow-right', 'arrow-up', 'arrow-down', 'close',
]


def write_dds(path, canvas):
    header = [124, 0x100F, canvas.size, canvas.size, canvas.size * 4, 0, 0] + [0] * 11 + \
             [32, 0x41, 0, 32, 0xff0000, 0xff00, 0xff, 0xff000000] + [0x1000, 0, 0, 0, 0]
    body = bytearray()
    for y in range(canvas.size):
        for x in range(canvas.size):
            r, g, b, a = canvas.px[y * canvas.size + x]
            body += bytes((b, g, r, a))
    path.write_bytes(b'DDS ' + struct.pack('<31I', *header) + bytes(body))


def png_chunk(kind, data):
    return struct.pack('>I', len(data)) + kind + data + struct.pack('>I', zlib.crc32(kind + data) & 0xFFFFFFFF)


def write_png(path, canvas):
    raw = b''.join(b'\x00' + row for row in canvas.rgba_rows())
    png = b'\x89PNG\r\n\x1a\n'
    png += png_chunk(b'IHDR', struct.pack('>IIBBBBB', canvas.size, canvas.size, 8, 6, 0, 0, 0))
    png += png_chunk(b'IDAT', zlib.compress(raw, 9))
    png += png_chunk(b'IEND', b'')
    path.write_bytes(png)


def main():
    DDS_DIR.mkdir(parents=True, exist_ok=True)
    PNG_DIR.mkdir(parents=True, exist_ok=True)
    for name in NAMES:
        master = draw(name)
        small = master.downsample(2)
        write_dds(DDS_DIR / (name + '.dds'), small)
        write_png(PNG_DIR / (name + '.png'), master)
    print('wrote %d icons to %s and %s' % (len(NAMES), DDS_DIR, PNG_DIR))


if __name__ == '__main__':
    main()
