#!/usr/bin/env python3
"""Original cave paintings for the Cave of Three Fires, drawn procedurally (deterministic) into RGBA PNGs that the
game projects onto the rock as decals (assets/textures/cave/paintings/). Pigment, not paint: ochre and charcoal
stamped with a grainy brush, the rock showing through.

    python3 tools/gen_cave_paintings.py

The panels tell, without words, how Aruun fell: three fires on the ridge (the old signal that the passage is safe),
lit by someone inside the palisade while the raiders wait outside; the survivors' flight through the snow to this
cave; the herds they lived on; their hands, a child's among them. Wayfinding marks lead to the hall and the exit.
"""
import math, os, struct, zlib
import numpy as np

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "assets", "textures", "cave", "paintings")
RED = np.array([0.50, 0.13, 0.06])
OCHRE = np.array([0.66, 0.36, 0.10])
BLACK = np.array([0.06, 0.05, 0.045])
BROWN = np.array([0.16, 0.10, 0.07])


def png(path, img):
    img = np.ascontiguousarray(np.clip(img * 255 + 0.5, 0, 255).astype(np.uint8))
    h, w = img.shape[:2]
    raw = b"".join(b"\x00" + img[y].tobytes() for y in range(h))

    def chunk(t, d):
        c = struct.pack(">I", len(d)) + t + d
        return c + struct.pack(">I", zlib.crc32(t + d) & 0xFFFFFFFF)

    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 6, 0, 0, 0))
                + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b""))


def upsample(g, h, w):
    """Bilinear resize of a coarse random grid (smooth blotches)."""
    gy = np.linspace(0, g.shape[0] - 1.001, h)
    gx = np.linspace(0, g.shape[1] - 1.001, w)
    iy, ix = gy.astype(int), gx.astype(int)
    fy, fx = (gy - iy)[:, None], (gx - ix)[None, :]
    fy, fx = fy * fy * (3 - 2 * fy), fx * fx * (3 - 2 * fx)
    return (g[iy][:, ix] * (1 - fy) * (1 - fx) + g[iy + 1][:, ix] * fy * (1 - fx)
            + g[iy][:, ix + 1] * (1 - fy) * fx + g[iy + 1][:, ix + 1] * fy * fx)


class Canvas:
    def __init__(self, w, h, seed):
        self.w, self.h = w, h
        self.rgb = np.zeros((h, w, 3))
        self.a = np.zeros((h, w))
        self.rng = np.random.default_rng(seed)
        # pigment grain: where the rock's pits did not take the colour
        g = self.rng.random((h // 4 + 2, w // 4 + 2))
        g = np.kron(g, np.ones((4, 4)))[:h, :w]
        fine = self.rng.random((h, w))
        self.grain = np.clip(0.55 + 0.3 * g + 0.25 * fine, 0, 1)

    def stamp(self, x, y, r, col, strength=0.9, soft=0.5):
        x, y = x * self.w, y * self.h
        r = r * self.w
        x0, x1 = int(max(x - r - 2, 0)), int(min(x + r + 3, self.w))
        y0, y1 = int(max(y - r - 2, 0)), int(min(y + r + 3, self.h))
        if x0 >= x1 or y0 >= y1:
            return
        yy, xx = np.mgrid[y0:y1, x0:x1]
        d = np.sqrt((xx - x) ** 2 + (yy - y) ** 2) / max(r, 0.5)
        k = np.clip((1.0 - d) / max(soft, 1e-3), 0, 1) * strength
        k = k * self.grain[y0:y1, x0:x1]
        a = self.a[y0:y1, x0:x1]
        new_a = a + k * (1 - a)
        w_new = np.where(new_a > 1e-4, k * (1 - a) / np.maximum(new_a, 1e-4), 0)
        self.rgb[y0:y1, x0:x1] = self.rgb[y0:y1, x0:x1] * (1 - w_new[..., None]) + col * w_new[..., None]
        self.a[y0:y1, x0:x1] = new_a

    def stroke(self, pts, r0, r1, col, strength=0.85, jitter=0.0015, step=0.35):
        pts = np.asarray(pts, float)
        segs = []
        for i in range(len(pts) - 1):
            segs.append((pts[i], pts[i + 1]))
        total = sum(np.linalg.norm((b - a) * [self.w, self.h]) for a, b in segs) or 1.0
        run = 0.0
        for a, b in segs:
            L = np.linalg.norm((b - a) * [self.w, self.h])
            n = max(int(L / max(step * min(r0, r1) * self.w, 0.8)), 1)
            for k in range(n):
                t = k / n
                p = a + (b - a) * t
                u = (run + L * t) / total
                r = r0 + (r1 - r0) * u
                j = self.rng.normal(0, jitter, 2)
                self.stamp(p[0] + j[0], p[1] + j[1], r, col, strength * self.rng.uniform(0.75, 1.0))
            run += L

    def fill_ellipse(self, cx, cy, rx, ry, col, strength=0.75):
        n = int(max(rx, ry) * self.w * 1.2)
        for _ in range(n * 4):
            a = self.rng.uniform(0, 2 * math.pi)
            r = math.sqrt(self.rng.uniform())
            self.stamp(cx + rx * r * math.cos(a), cy + ry * r * math.sin(a), max(rx, ry) * 0.25, col, strength * 0.5)

    def fill_poly(self, pts, col, strength=0.6):
        P = np.asarray(pts, float) * [self.w, self.h]
        x0, y0 = np.floor(P.min(0)).astype(int)
        x1, y1 = np.ceil(P.max(0)).astype(int) + 1
        x0, y0 = max(x0, 0), max(y0, 0)
        x1, y1 = min(x1, self.w), min(y1, self.h)
        yy, xx = np.mgrid[y0:y1, x0:x1] + 0.5
        inside = np.zeros(xx.shape, bool)
        n = len(P)
        for i in range(n):
            ax, ay = P[i]
            bx, by = P[(i + 1) % n]
            cond = ((ay > yy) != (by > yy)) & (xx < (bx - ax) * (yy - ay) / (by - ay + 1e-9) + ax)
            inside ^= cond
        # wash: blotchy, denser near the outline, rock showing through
        blot = upsample(self.rng.random((max((y1 - y0) // 14, 1) + 2, max((x1 - x0) // 14, 1) + 2)), y1 - y0, x1 - x0)
        k = inside * strength * np.clip(0.35 + 0.8 * blot, 0, 1) * self.grain[y0:y1, x0:x1]
        a = self.a[y0:y1, x0:x1]
        new_a = a + k * (1 - a)
        w_new = np.where(new_a > 1e-4, k * (1 - a) / np.maximum(new_a, 1e-4), 0)
        self.rgb[y0:y1, x0:x1] = self.rgb[y0:y1, x0:x1] * (1 - w_new[..., None]) + col * w_new[..., None]
        self.a[y0:y1, x0:x1] = new_a

    def image(self):
        out = np.zeros((self.h, self.w, 4))
        out[..., :3] = self.rgb
        out[..., 3] = np.clip(self.a, 0, 1) * 0.92
        # rub the edges of the panel away
        yy, xx = np.mgrid[0:self.h, 0:self.w]
        ex = np.minimum(xx, self.w - 1 - xx) / (0.12 * self.w)
        ey = np.minimum(yy, self.h - 1 - yy) / (0.12 * self.h)
        out[..., 3] *= np.clip(np.minimum(ex, ey), 0, 1)
        age = np.zeros((self.h, self.w))
        for cell, amp in ((64, 0.5), (24, 0.3), (8, 0.2)):
            age += upsample(self.rng.random((self.h // cell + 2, self.w // cell + 2)), self.h, self.w) * amp
        out[..., 3] *= np.clip((age - 0.12) * 1.7, 0.35, 1.0) * 0.9
        return out


def figure(c, x, y, s, col, walking=0.0, arms=None, carry=False, spear=False):
    """A stick figure, feet at (x, y), height s."""
    head = (x, y - s * 0.86)
    neck = (x, y - s * 0.74)
    hip = (x + walking * 0.04 * s, y - s * 0.4)
    w = c.w
    c.stamp(head[0], head[1], s * 0.085, col, 0.95, 0.4)
    c.stroke([neck, hip], s * 0.035, s * 0.03, col)
    stride = s * 0.17 * (1 if walking else 0.6)
    c.stroke([hip, (x + stride, y)], s * 0.03, s * 0.022, col)
    c.stroke([hip, (x - stride * (0.8 if walking else 1.0), y)], s * 0.03, s * 0.022, col)
    sh = (x, y - s * 0.68)
    if arms == "up":
        c.stroke([sh, (x + s * 0.12, y - s * 1.0)], s * 0.026, s * 0.02, col)
        c.stroke([sh, (x - s * 0.1, y - s * 0.5)], s * 0.026, s * 0.02, col)
    else:
        c.stroke([sh, (x + s * 0.16, y - s * 0.45)], s * 0.026, s * 0.02, col)
        c.stroke([sh, (x - s * 0.13, y - s * 0.42)], s * 0.026, s * 0.02, col)
    if carry:
        c.fill_ellipse(x - s * 0.12, y - s * 0.66, s * 0.09, s * 0.12, col, 0.6)
    if spear:
        c.stroke([(x + s * 0.2, y - s * 0.2), (x + s * 0.02, y - s * 1.15)], s * 0.016, s * 0.01, col)


def flame(c, x, y, s):
    """A fire: a red tongue with an ochre core, flickering up from (x, y)."""
    for j, (dx, h, lean) in enumerate(((-0.12, 0.7, -0.25), (0.0, 1.0, 0.1), (0.13, 0.75, 0.3), (0.05, 0.5, -0.1))):
        pts = [(x + (dx + lean * t * t + 0.04 * math.sin(t * 8 + j)) * s * 0.5, y - t * h * s) for t in np.linspace(0, 1, 9)]
        c.stroke(pts, s * 0.07, s * 0.01, RED, 0.85, jitter=0.001)
    c.stroke([(x, y), (x + 0.01 * s, y - 0.4 * s)], s * 0.05, s * 0.012, OCHRE, 0.8, jitter=0.001)


def painting_signal():
    c = Canvas(1024, 512, 11)
    ridge = [(0.04, 0.47), (0.16, 0.4), (0.29, 0.33), (0.4, 0.31), (0.5, 0.29), (0.6, 0.28), (0.7, 0.33), (0.82, 0.37), (0.96, 0.44)]
    c.stroke(ridge, 0.006, 0.005, BLACK, 0.9)
    for x, y in ((0.42, 0.305), (0.5, 0.29), (0.58, 0.282)):
        flame(c, x, y, 0.11)
    # the palisade with its gate, and the one inside who lit the fires
    for i in range(15):
        x = 0.31 + i * 0.026
        if abs(x - 0.505) < 0.03:
            continue
        top = 0.56 + c.rng.uniform(-0.01, 0.01)
        c.stroke([(x, 0.73), (x, top)], 0.0042, 0.0032, BLACK, 0.85)
        c.stamp(x, top - 0.006, 0.004, BLACK, 0.8)
    figure(c, 0.505, 0.73, 0.15, BLACK, arms="up")
    flame(c, 0.505 + 0.022, 0.585, 0.05)
    # the raiders waiting below the ridge, spears up
    for i in range(9):
        x = 0.7 + i * 0.03 + c.rng.uniform(-0.006, 0.006)
        y = 0.8 + 0.03 * math.sin(i * 1.7)
        figure(c, x, y, 0.1 + c.rng.uniform(-0.01, 0.01), RED, walking=-1, spear=True)
    for i in range(3):
        c.stamp(0.08 + i * 0.025, 0.82, 0.008, RED, 0.9, 0.3)
    return c.image()


def painting_flight():
    c = Canvas(1024, 512, 23)
    for row in range(3):
        y0 = 0.82 + row * 0.04
        pts = [(x, y0 + 0.012 * math.sin(x * 26 + row)) for x in np.linspace(0.05, 0.75, 30)]
        c.stroke(pts, 0.0035, 0.003, BLACK, 0.75)
    xs = [0.1, 0.17, 0.235, 0.29, 0.36, 0.43, 0.5]
    for i, x in enumerate(xs):
        small = i in (2, 5)
        figure(c, x, 0.72 + c.rng.uniform(-0.01, 0.01), 0.13 if small else 0.2, RED, walking=1, carry=not small)
    # falling snow
    for _ in range(70):
        c.stamp(c.rng.uniform(0.05, 0.7), c.rng.uniform(0.08, 0.45), 0.0035, BLACK, 0.7, 0.4)
    # the cave mouth they walk to
    arc = [(0.78 + 0.1 * (1 - math.cos(t)), 0.78 - 0.42 * math.sin(t)) for t in np.linspace(0, math.pi, 24)]
    c.stroke(arc, 0.012, 0.012, RED, 0.85)
    c.stroke([(0.74, 0.8), (1.0, 0.8)], 0.006, 0.006, RED, 0.7)
    return c.image()


def outline(c, pts, x, y, s, col, r=0.0045):
    P = [(x + px * s, y + py * s) for px, py in pts]
    c.stroke(P, r, r * 0.8, col, 0.9)


MAMMOTH = [(-0.5, 0.05), (-0.48, -0.25), (-0.35, -0.45), (-0.1, -0.52), (0.15, -0.48), (0.32, -0.38), (0.42, -0.2),
           (0.44, 0.0), (0.4, 0.25)]
MAMMOTH_TRUNK = [(0.42, -0.2), (0.52, -0.05), (0.55, 0.15), (0.5, 0.32), (0.46, 0.3)]
MAMMOTH_TUSK = [(0.4, 0.0), (0.55, 0.08), (0.66, 0.0), (0.68, -0.1)]
MAMMOTH_BELLY = [(-0.46, 0.05), (-0.3, 0.12), (0.0, 0.12), (0.3, 0.1)]
MAMMOTH_LEGS = [[(-0.4, 0.08), (-0.42, 0.42)], [(-0.25, 0.1), (-0.24, 0.43)], [(0.12, 0.11), (0.14, 0.43)], [(0.28, 0.1), (0.3, 0.42)]]
DEER = [(-0.4, -0.05), (-0.3, -0.12), (0.1, -0.12), (0.25, -0.2), (0.33, -0.38), (0.42, -0.36), (0.4, -0.28), (0.3, -0.1),
        (0.25, 0.08), (-0.35, 0.08), (-0.42, 0.0), (-0.4, -0.05)]
DEER_LEGS = [[(-0.3, 0.08), (-0.34, 0.42)], [(-0.2, 0.08), (-0.16, 0.42)], [(0.15, 0.08), (0.12, 0.42)], [(0.24, 0.08), (0.27, 0.42)]]
DEER_ANTLER = [[(0.34, -0.38), (0.3, -0.62), (0.2, -0.75)], [(0.31, -0.52), (0.42, -0.62)], [(0.36, -0.38), (0.46, -0.58), (0.56, -0.66)],
               [(0.27, -0.66), (0.33, -0.78)]]
BISON = [(-0.45, 0.1), (-0.45, -0.15), (-0.3, -0.3), (-0.05, -0.32), (0.12, -0.52), (0.3, -0.48), (0.42, -0.3), (0.48, -0.1),
         (0.42, 0.05), (0.3, 0.1), (-0.45, 0.1)]
BISON_LEGS = [[(-0.36, 0.1), (-0.38, 0.4)], [(-0.24, 0.1), (-0.22, 0.4)], [(0.22, 0.1), (0.2, 0.4)], [(0.34, 0.08), (0.37, 0.38)]]


def painting_herd():
    c = Canvas(1024, 512, 37)
    # mammoth, left
    x, y, s = 0.25, 0.48, 0.38
    c.fill_poly([(x + px * s, y + py * s) for px, py in MAMMOTH + MAMMOTH_BELLY[::-1]], RED, 0.6)
    outline(c, MAMMOTH, x, y, s, BLACK, 0.006)
    outline(c, MAMMOTH_TRUNK, x, y, s, BLACK, 0.005)
    outline(c, MAMMOTH_TUSK, x, y, s, OCHRE, 0.005)
    outline(c, MAMMOTH_BELLY, x, y, s, BLACK, 0.005)
    for L in MAMMOTH_LEGS:
        outline(c, L, x, y, s, BLACK, 0.006)
    # deer, right top
    x, y, s = 0.72, 0.4, 0.3
    c.fill_poly([(x + px * s, y + py * s) for px, py in DEER], OCHRE, 0.55)
    outline(c, DEER, x, y, s, BLACK, 0.0045)
    for L in DEER_LEGS + DEER_ANTLER:
        outline(c, L, x, y, s, BLACK, 0.004)
    # bison, right bottom
    x, y, s = 0.6, 0.72, 0.26
    c.fill_poly([(x + px * s, y + py * s) for px, py in BISON], RED, 0.6)
    outline(c, BISON, x, y, s, BLACK, 0.0055)
    for L in BISON_LEGS:
        outline(c, L, x, y, s, BLACK, 0.005)
    # tally of the hunt
    for i in range(7):
        c.stroke([(0.88 + i * 0.012, 0.78), (0.88 + i * 0.012, 0.86)], 0.003, 0.003, RED, 0.8)
    return c.image()


def hand_mask(w, h, cx, cy, s, ang, rng):
    yy, xx = np.mgrid[0:h, 0:w]
    X = (xx - cx) / (s * w)
    Y = (yy - cy) / (s * w)
    ca, sa = math.cos(ang), math.sin(ang)
    U = X * ca - Y * sa
    V = X * sa + Y * ca
    m = ((U / 0.3) ** 2 + ((V - 0.08) / 0.36) ** 2) < 1.0
    m |= (np.abs(U) < 0.17) & (V > 0.1) & (V < 0.62)  # wrist
    fingers = [(-0.27, -0.25, 0.42, 0.065), (-0.12, -0.4, 0.55, 0.07), (0.03, -0.42, 0.6, 0.07), (0.17, -0.38, 0.52, 0.065),
               (0.24, 0.12, 0.36, 0.072)]
    for i, (fx, fy, L, r) in enumerate(fingers):
        a = -0.25 + i * 0.12 if i < 4 else 1.05
        dx, dy = math.sin(a), -math.cos(a)
        t = np.clip(((U - fx) * dx + (V - fy) * dy) / L, 0, 1)
        d = np.sqrt((U - fx - dx * t * L) ** 2 + (V - fy - dy * t * L) ** 2)
        m |= d < r
    return m


def painting_hands():
    c = Canvas(512, 512, 41)
    spots = [(0.28, 0.32, 0.17, 0.2), (0.62, 0.27, 0.16, -0.25), (0.45, 0.62, 0.18, 0.05), (0.78, 0.6, 0.16, -0.4),
             (0.2, 0.7, 0.11, 0.3)]  # the last one a child's
    for cx, cy, s, ang in spots:
        m = hand_mask(c.w, c.h, cx * c.w, cy * c.h, s, ang, c.rng)
        # blown pigment round the hand: dense at its edge, thinning out
        dist = np.full(m.shape, 99.0)
        cur = m.copy()
        for k in range(1, 40):
            nxt = cur.copy()
            nxt[1:] |= cur[:-1]
            nxt[:-1] |= cur[1:]
            nxt[:, 1:] |= cur[:, :-1]
            nxt[:, :-1] |= cur[:, 1:]
            dist = np.where(nxt & ~cur, k, dist)
            cur = nxt
        spray = np.clip(1.0 - dist / 36.0, 0, 1) ** 1.3
        spray *= (c.rng.random(m.shape) < (0.25 + 0.75 * spray)) * c.grain
        spray[m] = 0.0
        col = RED if cx < 0.7 else OCHRE
        a = c.a
        new_a = a + spray * 0.9 * (1 - a)
        w = np.where(new_a > 1e-4, spray * 0.9 * (1 - a) / np.maximum(new_a, 1e-4), 0)
        c.rgb = c.rgb * (1 - w[..., None]) + col * w[..., None]
        c.a = new_a
    return c.image()


def painting_dots():
    c = Canvas(512, 256, 53)
    for i in range(6):
        c.stamp(0.14 + i * 0.12, 0.5 + 0.03 * math.sin(i), 0.03, RED, 0.95, 0.35)
    c.stroke([(0.82, 0.3), (0.93, 0.5), (0.82, 0.7)], 0.012, 0.012, RED, 0.9)
    return c.image()


def painting_arrow():
    c = Canvas(512, 256, 59)
    c.stroke([(0.12, 0.52), (0.78, 0.5)], 0.012, 0.01, BLACK, 0.9)
    c.stroke([(0.62, 0.25), (0.86, 0.5), (0.62, 0.75)], 0.014, 0.012, BLACK, 0.9)
    c.stamp(0.12, 0.52, 0.03, RED, 0.9, 0.4)
    return c.image()


def painting_claws():
    c = Canvas(512, 512, 61)
    for i in range(4):
        x0 = 0.3 + i * 0.12
        pts = [(x0 + 0.04 * t * t, 0.15 + 0.7 * t) for t in np.linspace(0, 1, 14)]
        c.stroke(pts, 0.004, 0.012, BROWN, 0.9, 0.001)
        c.stroke(pts[3:11], 0.009, 0.009, BLACK, 0.5, 0.001)
    return c.image()


def main():
    os.makedirs(OUT, exist_ok=True)
    for name, fn in (("signal", painting_signal), ("flight", painting_flight), ("herd", painting_herd),
                     ("hands", painting_hands), ("dots", painting_dots), ("arrow", painting_arrow), ("claws", painting_claws)):
        png(os.path.join(OUT, "T_Painting_%s.png" % name), fn())
        print("painting", name)


if __name__ == "__main__":
    main()
