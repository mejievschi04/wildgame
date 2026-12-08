#!/usr/bin/env python3
"""Fill the trenches of the first two caves (kharum_cave, varkai_grotto) back into the shipped heightmap.

Those caves were a trench cut into height.bin by bake_reference_world.py / gen_terrain.carve_caves, roofed by a
mesh (world/cave.gd). They are now baked underground caves (tools/gen_cave.py, data/caves/<id>.json) and need the
hill whole. The old bake had also heaped a mound over each roof (up to 12 m over the slope, to cover a chamber):
the rings of caves.json remember that mound, not the hill. So the whole cut, mound included, is filled as a
membrane stretched from the untouched ground round it (solved by relaxation); the new caves bring their own rock
cover (outcrops in their plan). Nothing outside the cut changes.

    python3 tools/fill_old_cave_cuts.py            # writes height.bin, keeps height.bin.pre_cave_fill
"""
import json
import os
import shutil
import zlib

import numpy as np

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DIR = os.path.join(ROOT, "assets", "terrain", "world_layout")
N = 4097
HALF = 4200.0
CELL = 2 * HALF / (N - 1)
APPROACH = 14.0


def main():
    path = os.path.join(DIR, "height.bin")
    H = np.frombuffer(zlib.decompress(open(path, "rb").read()), np.float32).reshape(N, N).copy()
    caves = json.load(open(os.path.join(DIR, "caves.json")))["caves"]
    for c in caves:
        fill(H, c)
    backup = path + ".pre_cave_fill"
    if not os.path.exists(backup):
        shutil.copyfile(path, backup)
    open(path, "wb").write(zlib.compress(H.astype(np.float32).tobytes(), 6))
    print("wrote", path)


def fill(H, c):
    rings = c["rings"]
    entry = np.array(c["entry"], float)
    d = np.array(c["dir"], float)
    d /= np.linalg.norm(d)
    side = np.array([-d[1], d[0]])
    t_end = float(rings[-1]["t"])
    reach = max(float(r["r"]) for r in rings)
    # the cells of the cut: the roofed part (within each ring's reach) and the open approach, with a margin
    lo = entry + np.minimum(0, d * (t_end + 12)) - abs(side) * (reach + 12) - abs(d) * (APPROACH + 12)
    hi = entry + np.maximum(0, d * (t_end + 12)) + abs(side) * (reach + 12) + abs(d) * (APPROACH + 12)
    i0, i1 = [int(np.clip((v + HALF) / CELL, 0, N - 1)) for v in (lo[0], hi[0])]
    k0, k1 = [int(np.clip((v + HALF) / CELL, 0, N - 1)) for v in (lo[1], hi[1])]
    i0, i1 = min(i0, i1), max(i0, i1) + 1
    k0, k1 = min(k0, k1), max(k0, k1) + 1
    xs = -HALF + np.arange(i0, i1 + 1) * CELL
    zs = -HALF + np.arange(k0, k1 + 1) * CELL
    X, Z = np.meshgrid(xs, zs)  # rows z, cols x (height.bin is [z, x])
    P = np.stack([X - entry[0], Z - entry[1]], -1)
    t = P @ d
    lat = P @ side
    sub = H[k0:k1 + 1, i0:i1 + 1]
    # the cut and the mound round it: the trench (hw + 7), the heaped cover (hw + 14 from the axis), the approach
    hw = max(float(r["hw"]) for r in rings)
    chamber = 16.0
    cut = (t > -APPROACH - 10.0) & (t < t_end + chamber) & (np.abs(lat) < max(hw + 15.0, reach + 2.0))
    target = sub.astype(np.float64).copy()
    # start from a plane through the rim, then relax: a smooth membrane from the ground held all round
    rim = ~cut
    target[cut] = float(np.mean(target[rim & np.roll(cut, 1, 0) | rim & np.roll(cut, -1, 0)]))
    for _ in range(3000):
        avg = 0.25 * (np.roll(target, 1, 0) + np.roll(target, -1, 0) + np.roll(target, 1, 1) + np.roll(target, -1, 1))
        target[cut] = avg[cut]
    raised = target
    diff = raised - sub
    print("%s: %d cells, raised up to %.1f m, lowered up to %.1f m (the mound)" % (c["id"], int(cut.sum()),
          float(diff.max()), float(-diff.min())))
    H[k0:k1 + 1, i0:i1 + 1] = raised.astype(np.float32)


if __name__ == "__main__":
    main()
