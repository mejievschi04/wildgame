"""Reads the user's world concept C3 (tools/reference/harta_c3.png, 'WILDBOUND - World Concept C3') into landscape
inputs for tools/bake_reference_world.py:

  mass    0..1  how mountainous each spot is painted (bare rock and snow 1, mesas of the badlands and the canyon
                about half, forest a little, meadow, steppe, sand and water 0)
  snow, water, forest, meadow, steppe, red (badlands and canyon rock), sand (the Arun basin)  0..1 class shares

The concept is a painting of the whole playable square, seen from a little south of overhead: its width spans
x -4000..4000 and its height z -4000..4000 (north up). Labels, clan emblems and the compass are not landscape: they
are masked and filled from the ground around them; so are the clouds round the edges (outside the snowy plateau,
where white is snow).
"""
from pathlib import Path

import numpy as np

from concept_relief import read_png, soft_blur, box_blur, fill_unknown

ROOT = Path(__file__).resolve().parent.parent
MAP = ROOT / "tools/reference/harta_c3.png"
PLAYABLE = 4000.0

# Painted text and emblems on the 1448 x 1086 concept: (x0, y0, x1, y1) in pixels.
OVERLAYS = [
    (0, 0, 375, 112),        # title
    (1318, 0, 1448, 118),    # compass
    (712, 22, 852, 118),     # Frosttusk Clan + emblem
    (905, 55, 1052, 115),    # Snowy Alpine Plateau
    (1255, 160, 1372, 212),  # Dry Badlands
    (228, 190, 372, 248),    # Ancient Dense Forest
    (532, 262, 652, 306),    # North Pass
    (828, 264, 972, 310),    # Swamp Basin
    (58, 352, 205, 462),     # Temperate Valley + campfire
    (298, 425, 352, 456),    # Cave
    (362, 380, 502, 456),    # The Stone Spine
    (712, 415, 812, 492),    # Great Freshwater Lake
    (1128, 392, 1252, 470),  # Eastern Steppe Basin
    (1298, 382, 1402, 476),  # Skyrang Clan + emblem
    (488, 568, 592, 606),    # South Pass
    (298, 678, 346, 716),    # Arun Gate
    (718, 694, 826, 762),    # Rocky Canyon Corridor
    (968, 678, 1016, 706),   # Cave
    (238, 758, 342, 842),    # Ruins of Arun + emblem
    (1138, 774, 1272, 832),  # Southeastern Jungle Basin
    (1282, 848, 1408, 942),  # Bloodleaf Clan + emblem
    (438, 928, 556, 988),    # Sunken Pass
]
SNOW_BOX = (430, 0, 1180, 215)   # the snowy plateau: only here white means snow (elsewhere it is cloud)
# Where each warm colour means what it shows (elsewhere warm tan is sunlit rock): (x0, y0, x1, y1) boxes
STEPPE_BOXES = [(990, 290, 1448, 600)]
SAND_ELLIPSE = (282, 848, 168, 92)   # the Arun basin floor: centre x, y, radius x, y (its rim is cliffs)
SWAMP_BOX = (790, 280, 1010, 360)
JUNGLE_BOX = (860, 610, 1448, 1086)
RED_BOXES = [(1090, 100, 1448, 300), (560, 610, 1010, 940)]
# Named places, in pixels (the world positions are derived from these: px_to_world)
PLACES = {
    "player_camp": (132, 452),   # the campfire in the Temperate Valley
    "frosttusk": (790, 135),     # on the snowy plateau, below the clan emblem
    "skyrang": (1318, 448),      # the east of the steppe basin
    "bloodleaf": (1300, 905),    # deep in the south-eastern jungle
    "arun": (292, 878),          # the ruins' great arch
    "cave_west": (325, 440),     # in the Stone Spine, east of the valley
    "cave_east": (992, 715),     # above the canyon, at the jungle's edge
    "north_pass": (590, 300),
    "south_pass": (540, 610),
    "arun_gate": (318, 712),
    "sunken_pass": (470, 960),
}


def px_to_world(px, py, w=1448, h=1086):
    return (px / w * 2 - 1) * PLAYABLE, (py / h * 2 - 1) * PLAYABLE


def classify(img):
    r, g, b = img[..., 0], img[..., 1], img[..., 2]
    mx, mn = img.max(-1), img.min(-1)
    sat = (mx - mn) / np.maximum(mx, 1e-3)
    H, W = r.shape
    yy, xx = np.mgrid[0:H, 0:W]
    x0, y0, x1, y1 = SNOW_BOX
    in_snow = (xx >= x0) & (xx < x1) & (yy >= y0) & (yy < y1)
    def boxes(lst):
        m = np.zeros((H, W), bool)
        for bx0, by0, bx1, by1 in lst:
            m |= (xx >= bx0) & (xx < bx1) & (yy >= by0) & (yy < by1)
        return m
    # lake, rivers, pools: saturated teal-blue (the shaded mountain faces are blue-grey and far less saturated)
    water = (b > r + 0.1) & (g > r + 0.05) & (sat > 0.45) & (mx > 0.2)
    snow = in_snow & (mx > 0.62) & (sat < 0.22) & ~water
    cloud = ~in_snow & (mx > 0.52) & (sat < 0.18)
    dark = mx < 0.08
    overlay = np.zeros_like(water)
    for ox0, oy0, ox1, oy1 in OVERLAYS:
        overlay[oy0:oy1, ox0:ox1] = True
    greenish = (g > r + 0.005) & (g > b + 0.02)
    forest = greenish & (mx < 0.42) & ~water
    meadow = greenish & ~forest & ~water
    # warm saturated: yellow-ochre steppe (g close to r), orange-red rock (g well under r), pale tan sand (low sat)
    warm = (r > b + 0.12) & ~greenish & ~water
    red = warm & (g < r * 0.72) & (sat > 0.42) & boxes(RED_BOXES)
    steppe = warm & ~red & (sat > 0.42) & (g > r * 0.72) & boxes(STEPPE_BOXES)
    ex, ey, erx, ery = SAND_ELLIPSE
    sand = warm & ~red & ~steppe & (mx > 0.42) & (((xx - ex) / erx) ** 2 + ((yy - ey) / ery) ** 2 < 1.0)
    rock = ~water & ~forest & ~meadow & ~red & ~steppe & ~sand & ~snow & (mx > 0.1)
    known = (rock | snow | forest | meadow | water | red | steppe | sand) & ~(cloud | dark | overlay)
    classes = {"rock": rock, "snow": snow, "forest": forest, "meadow": meadow, "water": water, "red": red,
               "steppe": steppe, "sand": sand}
    return {k: v.astype(np.float32) for k, v in classes.items()}, known


def load(debug_png=None):
    """Returns sampler(x, z) -> dict of arrays in world metres (class shares, mass, core, range, wide, painted)."""
    img = read_png(MAP)
    classes, known = classify(img)
    H, W = known.shape
    filled = {k: fill_unknown(v, known) for k, v in classes.items()}
    mass = filled["rock"] + filled["snow"] + 0.45 * filled["red"] + 0.15 * filled["forest"]
    lum = img.mean(-1)
    clean = soft_blur(known.astype(np.float32), 3) > .98
    grids = {
        "core": soft_blur(mass, 6),
        "range": soft_blur(mass, 16),
        "wide": soft_blur(mass, 34),
        "painted": np.clip((lum - soft_blur(lum, 5)) * 4.0, -1, 1) * (mass > .5) * clean,
    }
    for k, v in filled.items():
        grids[k] = soft_blur(v, 4 if k == "water" else 8)
    for k in ("snow", "red", "sand", "water", "steppe", "forest"):
        grids[k + "_wide"] = soft_blur(filled[k], 26)
    low = filled["forest"] + filled["meadow"] + filled["steppe"] + filled["sand"] + filled["water"]
    grids["lowland"] = soft_blur(low, 14)
    grids["lowland_wide"] = soft_blur(low, 30)
    # very wide versions: the massifs' broad foot slopes (a few hundred metres of rise instead of a step)
    grids["range_xl"] = soft_blur(mass, 55)
    grids["lowland_xl"] = soft_blur(low, 55)
    # the Swamp Basin north of the lake: low wet ground (by place: on the painting it is forest and meadow)
    sx0, sy0, sx1, sy1 = SWAMP_BOX
    swamp = np.zeros((H, W), np.float32)
    swamp[sy0:sy1, sx0:sx1] = 1.0
    grids["swamp"] = soft_blur(swamp, 20)
    # the south-eastern jungle basin: its forest and meadow are jungle (by place: painted like any forest)
    jx0, jy0, jx1, jy1 = JUNGLE_BOX
    jbox = np.zeros((H, W), np.float32)
    jbox[jy0:jy1, jx0:jx1] = 1.0
    grids["jungle"] = soft_blur(soft_blur(jbox, 30) * (filled["forest"] + filled["meadow"]), 16)
    if debug_png:
        _debug(img, classes, known, debug_png)

    def sample(grid, x, z):
        px = np.clip((x + PLAYABLE) / (2 * PLAYABLE) * W - 0.5, 0, W - 1.001)
        py = np.clip((z + PLAYABLE) / (2 * PLAYABLE) * H - 0.5, 0, H - 1.001)
        ix, iy = px.astype(int), py.astype(int)
        fx, fy = px - ix, py - iy
        a = grid[iy, ix] * (1 - fx) + grid[iy, ix + 1] * fx
        c = grid[iy + 1, ix] * (1 - fx) + grid[iy + 1, ix + 1] * fx
        return a * (1 - fy) + c * fy

    return lambda x, z: {k: sample(g, x, z) for k, g in grids.items()}


def _debug(img, classes, known, path):
    from gen_backdrop import write_png
    colours = {"rock": (.5, .45, .4), "snow": (1, 1, 1), "forest": (.05, .35, .1), "meadow": (.45, .75, .3),
               "water": (.1, .4, .9), "red": (.8, .3, .1), "steppe": (.9, .78, .3), "sand": (.95, .85, .6)}
    out = np.zeros(img.shape, np.float32) + np.array([1, 0, 1], np.float32) * 0.6
    for k, c in colours.items():
        out[classes[k] > 0] = c
    out[~known] = out[~known] * 0.25 + np.array([1, 0, 1]) * 0.5
    rgba = np.dstack([np.clip(out * 255, 0, 255).astype(np.uint8), np.full(known.shape, 255, np.uint8)])
    write_png(path, rgba)


if __name__ == "__main__":
    import sys
    load(sys.argv[1] if len(sys.argv) > 1 else "/tmp/c3_classes.png")
