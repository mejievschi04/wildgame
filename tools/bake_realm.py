#!/usr/bin/env python3
"""Bake the Stone Bowl: the one world of the game, a realm shut in by mountains.

Run with Blender's Python (NumPy):
  "/c/Program Files/Blender Foundation/Blender 5.3/5.3/python/bin/python.exe" -u tools/bake_realm.py [--preview out.png]

Writes data/world_layout.json (anchors, rivers, regions, trails) and assets/terrain/realm/ (height.bin, masks.png,
biome_a/b.png, relief.png, streams.json, lakes.json). x east, z south, metres. Water stands at 0.

The land is not one valley: eight basins, each with its own climate, stand behind their own ridges and open into one
another only through passes and gorges (LINKS). Round them the mountains close, higher the further out they stand.
Rivers rise under falls at the foot of the snow, cross the basins through gorges and go under the southern mountain.
The three caves keep the hillsides they were carved in: tools/move_caves.py, tools/reference/cave_hills.npz.
"""
import json
import sys
import zlib
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))
from gen_backdrop import Noise, fbm, ridged, smoothstep, write_png
import gen_backdrop
import gen_terrain

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "assets/terrain/realm"
HALF, N, PLAY = 4200.0, 4097, 1650.0
CELL = 2 * HALF / (N - 1)
CORE = 2700.0            # shaped with erosion; past it the ranges run on to the border relief
CAMP = (-650.0, 620.0)
#          x, z, reach east, reach south, floor, roughness
BASINS = {
    "camp": (-650, 620, 430, 400, 8, 1.0),
    "lake": (150, 90, 470, 400, 8, .8),
    "oldwood": (-1020, -260, 430, 430, 34, 1.6),
    "snow": (-120, -1010, 480, 360, 150, 1.5),
    "stone": (1010, -330, 370, 380, 66, 1.2),
    "red": (930, -1130, 390, 300, 92, 2.0),
    "steppe": (170, 1010, 430, 330, 20, .8),
    "jungle": (1110, 800, 410, 440, 14, 1.1),
    "ruin": (-1090, 1190, 230, 200, 26, .6),
}
#        from, to, half width, bend (metres to the left of the line at its middle)
LINKS = [("camp", "lake", 46, -70), ("camp", "oldwood", 26, 60), ("camp", "ruin", 24, 40), ("camp", "steppe", 34, 90),
         ("oldwood", "snow", 17, -120), ("lake", "snow", 15, 170), ("lake", "stone", 20, 90), ("lake", "steppe", 50, -60),
         ("steppe", "jungle", 22, -190), ("stone", "red", 18, 80), ("snow", "red", 16, -60), ("stone", "jungle", 16, -90),
         ("lake", "oldwood", 18, -110)]
LAKE = (150.0, 80.0, 330.0, 225.0)
SWAMP = (1230.0, 930.0, 170.0, 150.0)
RIVERS = [   # [z, x], north to south
    {"name": "MainRiver", "width": 20,
     "points": [[-330, 20], [-190, 75], [70, 130], [330, 170], [560, 95], [800, -40], [1010, -15], [1210, 60], [1420, 40], [1560, 75]]},
    {"name": "WestRiver", "width": 17,
     "points": [[40, -860], [220, -880], [420, -700], [620, -545], [800, -520], [980, -400], [1140, -190], [1290, 20]]},
    {"name": "EastRiver", "width": 15,
     "points": [[-330, 690], [-230, 640], [-110, 560], [0, 400], [70, 250]]},
]
HEAD_D = [58.0, 90.0, 130.0, 175.0, 220.0]
HEAD_LEVEL = {"MainRiver": 24.0, "WestRiver": 14.0, "EastRiver": 17.0}
SITES = {   # name: x, z, flattened radius (settlement_layout.gd clearing_radius + the high ground of its houses)
    "north": (-150.0, -1000.0, 0.0, -32.0, 100.0), "stone": (1030.0, -330.0, 0.0, 0.0, 108.0),
    "red": (1080.0, 690.0, 0.0, 0.0, 114.0), "aruun": (-1090.0, 1190.0, 0.0, 0.0, 74.0)}
CAVES = {"three_fires": "belly", "kharum_cave": "bear_cave", "varkai_grotto": "fang_cave"}


def river_x(river, z):
    p = np.asarray(river["points"], dtype=float)
    i = np.clip(np.searchsorted(p[:, 0], z), 1, len(p) - 1)
    a, b, prev, nxt = p[i - 1], p[i], p[np.maximum(i - 2, 0)], p[np.minimum(i + 1, len(p) - 1)]
    span = b[..., 0] - a[..., 0]
    t = np.clip((z - a[..., 0]) / span, 0, 1)
    da = (b[..., 1] - prev[..., 1]) / (b[..., 0] - prev[..., 0])
    db = (nxt[..., 1] - a[..., 1]) / (nxt[..., 0] - a[..., 0])
    return a[..., 1] + (b[..., 1] - a[..., 1]) * t * t * (3 - 2 * t) + span * t * (1 - t) * (da * (1 - t) - db * t)


def river_dist(x, z, r):
    p = r["points"]
    s = np.clip(z, p[0][0], p[-1][0])
    g = (river_x(r, s + 1) - river_x(r, s - 1)) * .5
    return np.hypot((x - river_x(r, s)) / np.sqrt(1 + g * g), z - s)


def bump(x, z, cx, cz, rx, rz):
    return np.exp(-1.6 * (((x - cx) / rx) ** 2 + ((z - cz) / rz) ** 2))


def blend_to(h, target, w):
    return h + (target - h) * w


def nearness(x, z):
    """How far into the walls a point stands: per basin 0 at its middle, 1 at its rim; the nearest two."""
    wx = 95 * fbm(Noise(601), x / 330, z / 330, 4) + 26 * fbm(Noise(602), x / 90, z / 90, 3)
    wz = 95 * fbm(Noise(603), x / 330, z / 330, 4) + 26 * fbm(Noise(604), x / 90, z / 90, 3)
    d = np.stack([np.hypot((x + wx - b[0]) / b[2], (z + wz - b[1]) / b[3]) for b in BASINS.values()])
    return d


def shape(x, z):
    d = nearness(x, z)
    m = d.min(0)
    w = np.maximum(m[None] + .35 - d, 0) ** 2
    w /= w.sum(0)
    floors = np.array([b[4] for b in BASINS.values()])[:, None, None]
    rough = np.array([b[5] for b in BASINS.values()])[:, None, None]
    floor, rg = (w * floors).sum(0), (w * rough).sum(0)
    roll = fbm(Noise(605), x / 150, z / 150, 3)
    fine = fbm(Noise(606), x / 45, z / 45, 3)
    broad = fbm(Noise(607), x / 420, z / 420, 4)
    h = floor + rg * (6.5 * roll + 1.3 * fine) + 17 * smoothstep(.45, .92, m) ** 1.5
    crest = np.clip((ridged(Noise(608), x / 360, z / 360, 5, gain=.45) - .15) / .75, 0, 1)
    wall = smoothstep(.8, 1.34, m)
    out = smoothstep(1.2, 3.0, m)
    # the inner ridges: 90 to 260 m over the floors; the ring outside climbs on to the snows
    h += wall * (62 + 150 * crest + 38 * broad) + out * (190 + 330 * crest + 120 * broad)
    # the far ranges lose height again before the terrain's edge, where the border relief takes over
    edge = np.maximum(np.abs(x), np.abs(z))
    return h, m, 1 - .45 * smoothstep(3000, 4150, edge)


def link_line(a, b, bend):
    p, q = np.array(BASINS[a][:2], float), np.array(BASINS[b][:2], float)
    t = np.linspace(0, 1, max(int(np.hypot(*(q - p)) / 4), 8))[:, None]
    n = np.array([(q - p)[1], -(q - p)[0]]) / np.hypot(*(q - p))
    wob = 24 * np.sin(t * 9.0 + len(a)) * np.sin(np.pi * t)
    return p + (q - p) * t + n * (np.sin(np.pi * t) * bend + wob)


def cut_links(h, x, z, axis):
    """The passes: each basin opens into its neighbour along one walkable floor, between walls."""
    trails, lo = [], axis[0]
    for a, b, half, bend in LINKS:
        pts = link_line(a, b, bend)
        run = np.concatenate([[0], np.cumsum(np.hypot(*np.diff(pts, axis=0).T))])
        t = smoothstep(.16, .84, run / run[-1])
        level = BASINS[a][4] + (BASINS[b][4] - BASINS[a][4]) * t + 7 * np.sin(np.pi * run / run[-1])
        i0 = np.maximum(((pts.min(0) - 170 - lo) / CELL).astype(int), 0)
        i1 = np.minimum(((pts.max(0) + 170 - lo) / CELL).astype(int), len(axis) - 1)
        box = np.s_[i0[1]:i1[1], i0[0]:i1[0]]
        bx, bz = x[box], z[box]
        near, lev = np.full(bx.shape, 1e9), np.zeros(bx.shape)
        for k in range(0, len(pts), 2):
            r = np.s_[max(int((pts[k, 1] - 160 - lo) / CELL) - i0[1], 0):int((pts[k, 1] + 160 - lo) / CELL) - i0[1],
                      max(int((pts[k, 0] - 160 - lo) / CELL) - i0[0], 0):int((pts[k, 0] + 160 - lo) / CELL) - i0[0]]
            d = np.hypot(bx[r] - pts[k, 0], bz[r] - pts[k, 1])
            hit = d < near[r]
            near[r] = np.where(hit, d, near[r])
            lev[r] = np.where(hit, level[k], lev[r])
        width = half * (1 + .35 * fbm(Noise(609), bx / 70, bz / 70, 2))
        off = np.maximum(near - width, 0)
        lev = lev + 1.6 * fbm(Noise(610), bx / 28, bz / 28, 3)
        ceiling = lev + .12 * off + 1.35 * off ** 2 / (off + 26)
        cut = np.minimum(h[box], np.where(near < 1e8, ceiling, 1e9))
        # hollows on the way are filled to the path
        h[box] = np.where(near < 1e8, np.maximum(cut, lev - .9 * off - .3), h[box])
        trails.append((pts, level))
    return h, trails


def flatten(h, x, z):
    for name, (cx, cz, ox, oz, r) in SITES.items():
        d = np.hypot(x - cx - ox, z - cz - oz)
        base = {"north": 152.0, "stone": 68.0, "red": 15.0, "aruun": 27.0}[name]
        lay = base + 1.1 * fbm(Noise(611), x / 60, z / 60, 2)
        h = blend_to(h, lay, 1 - smoothstep(r, r + 75, d))
    d = np.hypot(x - CAMP[0], z - CAMP[1])
    return blend_to(h, 7.4 + 1.3 * fbm(Noise(605), x / 150, z / 150, 3) + .4 * fbm(Noise(606), x / 45, z / 45, 3), 1 - smoothstep(62, 190, d))


def water(h, x, z):
    roll = fbm(Noise(605), x / 150, z / 150, 3)
    fine = fbm(Noise(612), x / 38, z / 38, 3)
    s = np.hypot((x - SWAMP[0]) / SWAMP[2], (z - SWAMP[1]) / SWAMP[3]) + .4 * roll
    h = blend_to(h, .5 + 2.6 * fbm(Noise(613), x / 46, z / 46, 3) + .5 * fine, 1 - smoothstep(.66, 1.25, s))
    lk = np.hypot((x - LAKE[0]) / LAKE[2], (z - LAKE[1]) / LAKE[3]) + .62 * roll + .07 * fine
    shore = 1.3 + 34 * np.maximum(lk - .8, 0) ** 1.6 + 260 * np.maximum(lk - 1.6, 0) ** 2
    bed = -7.5 * smoothstep(.8, .2, lk) - .4 + 1.7 * smoothstep(.72, .8, lk)
    h = np.where(lk < 2.2, np.minimum(h, np.where(lk < .8, bed, shore)), h)
    for r in RIVERS:
        dist = river_dist(x, z, r)
        z0, z1 = r["points"][0][0], r["points"][-1][0]
        opening = smoothstep(z0 - 40, z0 + 300, z) * smoothstep(1380, 1240, z)
        bank = np.maximum(0, dist - r["width"] * .44 + 1.6 * np.sin(z * .052 + x * .032))
        foot = np.maximum(0, bank - (9 + 34 * opening) * (1 + .5 * roll))
        profile = -1.65 + 4.5 * (1 - np.exp(-bank / 16)) + .035 * bank + (.8 - .42 * opening) * foot ** 2 / (foot + 26)
        sides = 3.2 * np.maximum(dist - 75 - 40 * opening * (1 + roll), 0)      # the ranges it crosses stay whole
        end = 420 * smoothstep(z1 - 26, z1 - 6, z) if r["name"] == "MainRiver" else 0     # it goes under the mountain
        h = np.where(z > z0 - 14, np.minimum(h, profile + sides + 420 * smoothstep(z0 + 4, z0 - 14, z) + end), h)
    return h


def cave_grids(cave):
    """From the cave's bake: where the hillside is cut open, and the highest rock ceiling, per 0.5 m column."""
    raw = (ROOT / "assets/caves" / cave / "grids.bin").read_bytes()
    raw = zlib.decompress(raw[4:])
    nx, nz, levels = np.frombuffer(raw, "<u4", 3, 4)
    x0, z0, vox = np.frombuffer(raw, "<f4", 3, 16)
    n = int(nx) * int(nz)
    ceil = np.frombuffer(raw, "<f4", n * levels, 28 + n * levels * 4).reshape(nz, nx, levels)
    hole = np.frombuffer(raw, "u1", n, 28 + n * levels * 8).reshape(nz, nx)
    return x0 + np.arange(nx) * vox, z0 + np.arange(nz) * vox, hole > 0, np.where(ceil < 9000, ceil, -999).max(2)


def transplant(h, axis):
    """The hillsides the caves were carved in: whole round every opening, and rock enough over every room."""
    hills = np.load(ROOT / "tools/reference/cave_hills.npz")
    first = int(round((axis[0] + HALF) / CELL))
    for cave in CAVES:
        patch = hills[cave].astype(float)
        z0, x0 = hills[cave + "_at"] - first
        box = np.s_[z0:z0 + patch.shape[0], x0:x0 + patch.shape[1]]
        bx, bz = np.meshgrid(axis[box[1]], axis[box[0]])
        gx, gz, hole, ceil = cave_grids(cave)
        d = np.full(patch.shape, 1e9)
        iz, ix = np.nonzero(hole)
        for a, c in zip(gx[ix[::3]], gz[iz[::3]]):
            d = np.minimum(d, np.hypot(bx - a, bz - c))
        rows, cols = np.arange(patch.shape[0])[:, None], np.arange(patch.shape[1])[None]
        rim = np.minimum(np.minimum(rows, patch.shape[0] - 1 - rows), np.minimum(cols, patch.shape[1] - 1 - cols)) * CELL
        cover = np.full(patch.shape, -999.0)
        qx = np.round((gx - axis[box[1]][0]) / CELL).astype(int)
        qz = np.round((gz - axis[box[0]][0]) / CELL).astype(int)
        keep = ~hole & (ceil > 0)
        zz, xx = np.nonzero(keep)
        np.maximum.at(cover, (qz[zz], qx[xx]), ceil[zz, xx] + 6)
        for _ in range(45):
            q = np.pad(cover, 1, constant_values=-999)
            cover = np.maximum.reduce([cover, q[:-2, 1:-1] - 1.3, q[2:, 1:-1] - 1.3, q[1:-1, :-2] - 1.3, q[1:-1, 2:] - 1.3])
        near = 1 - smoothstep(16, 95, d)
        near = near * smoothstep(0, 40, rim)
        lay = np.maximum(h[box], cover)
        h[box] = blend_to(lay, patch, near)
    return h


def soft(a, k):
    for ax in (0, 1):
        for _ in range(2):
            c = np.cumsum(np.concatenate([np.repeat(a.take([0], ax), k + 1, ax), a, np.repeat(a.take([-1], ax), k, ax)], ax), ax)
            hi, lo = np.arange(2 * k + 1, c.shape[ax]), np.arange(0, c.shape[ax] - 2 * k - 1)
            a = (c.take(hi, ax) - c.take(lo, ax)) / (2 * k + 1)
    return a


def at(h, x, z):
    return float(h[int(round((z + HALF) / CELL)), int(round((x + HALF) / CELL))])


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    axis = np.linspace(-HALF, HALF, N)
    # the outer ranges, coarse and smooth
    xo, zo = np.meshgrid(axis[::4], axis[::4])
    outer, _, fall = shape(xo, zo)
    h = gen_terrain.upsample2(gen_terrain.upsample2(outer * fall))
    sel = np.flatnonzero(np.abs(axis) <= CORE)
    sel = sel[: len(sel) // 2 * 2 - 1]
    core = axis[sel]
    x, z = np.meshgrid(core[::2], core[::2])
    coarse, m, fall = shape(x, z)
    print("shape", coarse.max())
    mask = smoothstep(.72, 1.05, m)
    kept = Path(sys.argv[sys.argv.index("--keep") + 1]) if "--keep" in sys.argv else None      # tuning runs: skip the rain
    er = np.load(kept) if kept and kept.exists() else gen_backdrop.erode(coarse.copy(), np.zeros(coarse.shape, bool), CELL * 2, drops=1_300_000, steps=70, seed=77)[0]
    if kept:
        np.save(kept, er)
    er = gen_backdrop.thermal(er, CELL * 2, talus_deg=46.0, iters=5)
    coarse = coarse + (er - coarse) * mask
    f = gen_terrain.upsample2(coarse)
    x, z = np.meshgrid(core, core)
    for cx, cz, rx, rz, up in ((650, 735, 150, 150, 135), (-560, -320, 130, 110, 80), (-1080, 690, 110, 100, 70)):   # a hill over each cave
        f += up * bump(x, z, cx, cz, rx, rz) * (.8 + .5 * fbm(Noise(615), x / 60, z / 60, 4))
    f, trails = cut_links(f, x, z, core)
    f = flatten(f, x, z)
    f = water(f, x, z)
    f = transplant(f, core)
    edge = np.maximum(np.abs(x), np.abs(z))
    outer_core = h[np.ix_(sel, sel)]
    h[np.ix_(sel, sel)] = blend_to(f, outer_core, smoothstep(CORE - 330, CORE - 20, edge))
    # great massifs and low saddles take turns around the ring, or its skyline is one even fence
    gx, gz = np.meshgrid(axis[::8], axis[::8])
    swell = np.clip(1.05 + 1.5 * fbm(Noise(631), gx / 1150, gz / 1150, 3), .5, 1.75)
    swell = gen_terrain.upsample2(gen_terrain.upsample2(gen_terrain.upsample2(swell)))
    ring = np.maximum(np.abs(axis)[None, :], np.abs(axis)[:, None])
    h *= 1 + (swell - 1) * smoothstep(1720, 2500, ring)
    for r in RIVERS:                    # follow the ground up from the source, always climbing, always in the rock
        z0, x0 = r["points"][0]
        levels, prev = [], 0.0
        for i, d in enumerate(HEAD_D):
            ground = min(at(h, x0 + o, z0 - d) for o in (-12, -6, 0, 6, 12)) - 2.5
            lv = min(max(ground, prev + .5), prev + .5 * (d - HEAD_D[i - 1])) if i else \
                min(HEAD_LEVEL[r["name"]], max(ground, 5.0))
            levels.append([d, round(lv, 1)])
            prev = lv
        r["head"] = levels
        print(r["name"], levels, "ground", [round(at(h, x0, z0 - d)) for d in HEAD_D])
    h = (np.round(h * 100) / 100).astype("<f4")
    (OUT / "height.bin").write_bytes(zlib.compress(h.tobytes(), 6))
    (OUT / "streams.json").write_text('{"streams":[]}')
    (OUT / "lakes.json").write_text(json.dumps({"lakes": [
        [LAKE[0], LAKE[1], LAKE[2] * 1.4, LAKE[3] * 1.4], [SWAMP[0], SWAMP[1], SWAMP[2] * 1.15, SWAMP[3] * 1.15]]}))
    c = h[::2, ::2].astype(float)
    lap = soft(soft(c, 9) - soft(c, 2), 2)
    mk = np.zeros(c.shape + (4,), np.uint8)
    mk[..., 1] = np.clip(lap / 16, 0, 1) * 255
    mk[..., 2] = np.clip(-lap / 16, 0, 1) * 255
    mk[..., 3] = 255
    write_png(OUT / "masks.png", mk)
    # climate and cover
    coords = np.linspace(-HALF, HALF, 512)
    bx, bz = np.meshgrid(coords, coords)
    i = np.clip(np.round((coords + HALF) / CELL).astype(int), 0, N - 1)
    sm = soft(h.astype(float), 3)
    bh = sm[np.ix_(i, i)]
    d = nearness(bx, bz)
    own = dict(zip(BASINS, d))
    patch = fbm(Noise(614), bx / 230, bz / 230, 3)

    def zone(name, a=.75, b=1.5):       # inside a basin and up its walls, giving way at its neighbours
        others = np.min([v for k, v in own.items() if k != name], 0)
        return (1 - smoothstep(a, b, own[name])) * smoothstep(-.12, .3, others - own[name])
    high = smoothstep(235, 330, bh + 45 * patch)
    taiga = np.maximum(zone("snow", .95, 1.7), high)
    tundra = np.maximum(zone("snow", 1.2, 2.2), smoothstep(150, 235, bh + 40 * patch)) * (1 - taiga)
    jungle = zone("jungle", .9, 1.6) * (1 - taiga) * (1 - tundra)
    red = zone("red", .85, 1.5) * (1 - taiga)
    steppe = np.maximum(zone("steppe", .8, 1.3), .7 * zone("stone", .7, 1.2)) * (1 - taiga)
    swamp = np.clip(1.5 * (1.25 - np.hypot((bx - SWAMP[0]) / SWAMP[2], (bz - SWAMP[1]) / SWAMP[3])), 0, 1)
    lk = np.hypot((bx - LAKE[0]) / LAKE[2], (bz - LAKE[1]) / LAKE[3])
    sand = smoothstep(-3, -.5, bh) * (1 - smoothstep(1.4, 2.6, bh)) * (1 - smoothstep(1.2, 1.5, lk)) * .55
    sand = np.maximum(sand, .8 * zone("ruin", .3, .8))
    meadow = np.maximum(bump(bx, bz, *CAMP, 190, 170), .8 * bump(bx, bz, 60, 330, 170, 110))
    forest = np.clip(.72 + .9 * patch, 0, 1) * (1 - meadow) * (1 - .85 * steppe) * (1 - red * .8) * (1 - sand)
    forest = np.maximum(forest, .97 * zone("oldwood", .8, 1.4)) * smoothstep(2, 6, bh) * (1 - taiga * .45) * (1 - .5 * swamp)
    for name, ch in (("biome_a.png", (taiga, jungle, steppe, red)), ("biome_b.png", (tundra, sand, swamp, forest))):
        write_png(OUT / name, np.dstack([(np.clip(v, 0, 1) * 255).astype(np.uint8) for v in ch]))
    # the map picture, over the playable square
    n = 2048
    pc = -PLAY + (np.arange(n) + .5) * 2 * PLAY / n
    j = np.clip(np.round((pc + HALF) / CELL).astype(int), 0, N - 1)
    fr = (pc + HALF) / (2 * HALF) * 511
    k = fr.astype(int)
    fr -= k

    def spread(cover):
        rows = cover[k] * (1 - fr)[:, None] + cover[k + 1] * fr[:, None]
        return rows[:, k] * (1 - fr) + rows[:, k + 1] * fr
    t = soft(h[np.ix_(j, j)].astype(float), 2)
    g1, g0 = np.gradient(t, 2 * PLAY / n)
    ndl = np.clip((.48 * g0 + .8 + .36 * g1) / np.sqrt(g0 ** 2 + g1 ** 2 + 1), 0, 1)
    tint = np.broadcast_to(np.array([.36, .45, .23]), (n, n, 3)).copy()
    for col, w in (([.15, .26, .13], spread(forest) * .8), ([.55, .47, .25], spread(steppe) * .8),
                   ([.12, .30, .12], spread(jungle) * .7), ([.56, .33, .2], spread(red) * .85),
                   ([.74, .67, .47], spread(sand)), ([.20, .26, .16], spread(swamp) * .7),
                   ([.46, .43, .38], smoothstep(.5, 1.0, np.hypot(g0, g1))), ([.87, .89, .92], spread(taiga) * .9)):
        tint = tint * (1 - w[..., None]) + np.array(col) * w[..., None]
    tint *= (.72 + .4 * ndl)[..., None]
    deep = np.clip(-t / 9, 0, 1)[..., None]
    tint = np.where((t < .05)[..., None], np.array([.16, .38, .43]) * (1 - deep) + np.array([.05, .16, .25]) * deep, tint)
    img = np.full((n, n, 4), 255, np.uint8)
    img[..., :3] = np.clip(tint * 255, 0, 255)
    write_png(OUT / "relief.png", img)
    if "--preview" in sys.argv:
        write_png(Path(sys.argv[sys.argv.index("--preview") + 1]), img[::2, ::2])
    P = lambda a, b: [a, b]
    site = lambda s: P(*SITES[s][:2])
    walk = []
    for pts, level in trails:           # where the passes climb, nothing may stand in the way
        walk.append([[round(float(q[0]), 1), round(float(q[1]), 1)] for q, y in list(zip(pts, level))[::2]
                     if nearness(q[:1, None], q[1:, None]).min() > .72])
    spots = {
        "player_camp": P(*CAMP), "aruun": site("aruun"), "frosttusk": site("north"), "skyrang": site("stone"), "bloodleaf": site("red"),
        "north_pass": P(*[round(float(v)) for v in link_line("lake", "snow", 170)[95]]),
        "south_pass": P(*[round(float(v)) for v in link_line("steppe", "jungle", -190)[115]]),
        "arun_gate": P(*[round(float(v)) for v in link_line("camp", "oldwood", 60)[110]]),
        "sunken_pass": P(*[round(float(v)) for v in link_line("lake", "stone", 90)[105]])}
    layout = {
        "version": 4, "play_half": PLAY, "coast": {"center_x": 0, "center_z": 99999, "slope": 0.0},
        "player_camp": P(*CAMP), "aruun": site("aruun"), "north": site("north"), "stone": site("stone"), "red": site("red"),
        "places": spots, "trails": [w for w in walk if len(w) > 2], "rivers": RIVERS,
        "regions": {"ossara": P(*CAMP), "tavren": P(-1020, -260), "kharum": P(1010, -330), "meyra": P(150, 90),
                    "swamp": P(1230, 930), "sakhal": P(-120, -1010), "tundra": P(-560, -760), "ilmar": P(930, -1130),
                    "steppe": P(170, 1010), "canyon": P(480, -196), "varkai": P(1080, 640), "aruun": site("aruun")},
        "obsidian": [P(820, -1040), P(1090, -1180), P(760, -480), P(1180, -240), P(520, -130)],
    }
    (ROOT / "data/world_layout.json").write_text(json.dumps(layout, indent=1, ensure_ascii=False), encoding="utf8")
    print("camp", at(h, *CAMP), "peak", h.max(), "edge", h[0].mean(), h[-1].mean(), h[:, 0].mean(), h[:, -1].mean())


if __name__ == "__main__":
    main()
