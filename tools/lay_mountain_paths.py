#!/usr/bin/env python3
"""The ranges were walls. Far Cry Primal's mountains are long slopes with a path across them.

Rewrites assets/terrain/world_layout/height.bin: ground steeper than about 30° slumps into a
longer flank, then a shallow trail is worn up each mountainside at a walking grade, traversing
rather than climbing the fall line. Plains, water and the town flats are left as they were.
"""
import math
import sys
import zlib
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))
import bake_reference_world as bake
import concept_c3 as concept_relief

ROOT = Path(__file__).resolve().parent.parent
HEIGHT = ROOT / "assets/terrain/world_layout/height.bin"
N = 4097
HALF = 4200.0
CELL = (2 * HALF) / (N - 1)
# towns and the camp: don't trench the ground they stand on
SITES = [(-3271, -670, 90), (-2280, -1860, 150), (3282, -700, 120), (3182, 1860, 140), (-2740, 1860, 120)]


def load():
    source = Path("/tmp/height.bin.bak")
    if not source.exists():
        source = HEIGHT
    raw = zlib.decompress(source.read_bytes())
    return np.frombuffer(raw, np.float32).reshape(N, N).copy()


def slope_mag(h, cell):
    gy, gx = np.gradient(h, cell)
    return np.hypot(gx, gy)


def site_mask(h):
    axis = np.linspace(-HALF, HALF, N, dtype=np.float32)
    x, z = np.meshgrid(axis, axis)
    mask = np.zeros(h.shape, bool)
    for cx, cz, radius in SITES:
        mask |= np.hypot(x - cx, z - cz) <= radius
    return mask


def soften(h):
    """No step down a mountain is steeper than about 28°. A cliff band becomes a ramp.

    Only lowers, and a long step reaches the whole flank, so a wall becomes the slope you walk.
    """
    talus = math.tan(math.radians(28.0)) * CELL
    out = h.copy()
    for _ in range(3):
        for s in (128, 64, 32, 16, 8, 4, 2, 1):
            limit = talus * s
            p = np.pad(out, ((s, s), (s, s)), mode="edge")
            cap = np.minimum(
                np.minimum(p[:-2 * s, s:-s], p[2 * s:, s:-s]),
                np.minimum(p[s:-s, :-2 * s], p[s:-s, 2 * s:]),
            ) + limit
            out = np.minimum(out, cap)
    return out


def terrace(h, original):
    """Put each town back on its flat, and walk off it at 28° instead of a wall."""
    axis = np.linspace(-HALF, HALF, N, dtype=np.float32)
    x, z = np.meshgrid(axis, axis)
    grade = math.tan(math.radians(28.0))
    out = h.copy()
    for cx, cz, _radius in SITES:
        ix = int(np.clip((cx + HALF) / CELL, 0, N - 1))
        iz = int(np.clip((cz + HALF) / CELL, 0, N - 1))
        target = float(original[iz, ix])
        d = np.hypot(x - cx, z - cz)
        ramp = target - np.maximum(d - 48.0, 0.0) * grade
        out = np.maximum(out, np.minimum(ramp, target))
    return out


def lay_paths(h):
    """A worn trail up each mountainside: across the slope, gaining height slowly, switchbacking."""
    step = 6
    hc = h[::step, ::step].copy()
    cc = CELL * step
    gy, gx = np.gradient(hc, cc)
    mag = np.hypot(gx, gy)
    base = h.copy()
    nz, nx = hc.shape
    seeds = []
    for iz in range(2, nz - 2, 3):
        for ix in range(2, nx - 2, 3):
            if not (55.0 < hc[iz, ix] < 140.0 and mag[iz, ix] > 0.28):
                continue
            wx = -HALF + ix * cc
            wz = -HALF + iz * cc
            if any((wx - sx) ** 2 + (wz - sz) ** 2 < 520.0 ** 2 for sx, sz in seeds):
                continue
            if any((wx - cx) ** 2 + (wz - cz) ** 2 < (r + 40) ** 2 for cx, cz, r in SITES):
                continue
            seeds.append((wx, wz))
            carve_one(h, base, hc, mag, gx, gy, iz, ix, step)
    return len(seeds)


def carve_one(h, base, hc, mag, gx, gy, iz, ix, step):
    side = 1.0
    run = 0
    nz, nx = hc.shape
    for _ in range(70):
        m = float(mag[iz, ix])
        if m < 0.12 or hc[iz, ix] > 470.0:
            return
        ux, uz = float(gx[iz, ix]) / m, float(gy[iz, ix]) / m
        cx, cz = -uz, ux
        along = min(0.9, 0.15 / m)  # the trail's own grade stays near 15%
        dx = along * ux + side * math.sqrt(max(0.0, 1.0 - along * along)) * cx
        dz = along * uz + side * math.sqrt(max(0.0, 1.0 - along * along)) * cz
        nix = int(np.clip(ix + (1 if dx >= 0 else -1), 1, nx - 2))
        niz = int(np.clip(iz + (1 if dz >= 0 else -1), 1, nz - 2))
        if (nix, niz) == (ix, iz):
            return
        if hc[niz, nix] < hc[iz, ix] - 8.0:
            return  # over the saddle, into the next valley
        tread(h, base, niz * step, nix * step, ux, uz)
        ix, iz = nix, niz
        run += 1
        if run >= 9:
            side = -side
            run = 0


def tread(h, base, iz, ix, _ux, _uz):
    """A shelf cut into the uphill side, flat underfoot, rising back into the hill at 28°."""
    iz = int(np.clip(iz, 1, h.shape[0] - 2))
    ix = int(np.clip(ix, 1, h.shape[1] - 2))
    dx = float(base[iz, ix + 1] - base[iz, ix - 1])
    dz = float(base[iz + 1, ix] - base[iz - 1, ix])
    length = math.hypot(dx, dz)
    if length < 0.4:
        return
    ux, uz = dx / length, dz / length
    radius = 8
    z0, z1 = max(0, iz - radius), min(h.shape[0], iz + radius + 1)
    x0, x1 = max(0, ix - radius), min(h.shape[1], ix + radius + 1)
    zz, xx = np.ogrid[z0:z1, x0:x1]
    oz, ox = zz - iz, xx - ix
    up = oz * uz + ox * ux
    across = oz * (-ux) + ox * uz
    talus = math.tan(math.radians(28.0)) * CELL
    src = base[z0:z1, x0:x1]
    center = float(base[iz, ix])
    wanted = center + np.maximum(up - 2.2, 0.0) * talus
    fade = np.clip((5.8 - np.abs(across)) / 1.3, 0.0, 1.0)
    cut = np.clip(src - wanted, 0.0, 3.2) * fade
    on = (np.abs(across) <= 5.8) & (up >= -0.4) & (up <= 5.5)
    patch = h[z0:z1, x0:x1]
    h[z0:z1, x0:x1] = np.where(on, np.minimum(patch, src - cut), patch)


def main():
    original = load()
    before = slope_mag(original, CELL)
    steep_before = np.mean((before > 1.0) & (original > 40))
    h = terrace(soften(original), original)
    trails = lay_paths(h)
    after = slope_mag(h, CELL)
    steep_after = np.mean((after > 1.0) & (h > 40))
    h = (np.round(h * 100) / 100).astype("<f4")
    HEIGHT.write_bytes(zlib.compress(h.tobytes(), 6))
    bake._CONCEPT = concept_relief.load()
    bake.bake_map(h, bake.OUT / "relief.png")
    print(f"trails {trails}  walls {steep_before:.4f} -> {steep_after:.4f}")


if __name__ == "__main__":
    main()
