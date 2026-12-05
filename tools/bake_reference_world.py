#!/usr/bin/env python3
"""Bake the geography in data/world_layout.json. Run with Python and NumPy."""
import json
from pathlib import Path
import zlib

import numpy as np

from gen_backdrop import Noise, fbm, ridged, smoothstep, write_png
import gen_backdrop
import gen_terrain
import concept_c3 as concept_relief   # the C3 world concept (tools/reference/harta_c3.png)

ROOT = Path(__file__).resolve().parent.parent
LAYOUT = json.loads((ROOT / "data/world_layout.json").read_text())
OUT = ROOT / "assets/terrain/world_layout"
HALF, PLAYABLE, COARSE = 4200.0, 4000.0, 2049


def river_x(river, z):
    points = np.asarray(river["points"], dtype=float)
    i = np.clip(np.searchsorted(points[:, 0], z), 1, len(points) - 1)
    a, b = points[i - 1], points[i]
    prev = points[np.maximum(i - 2, 0)]
    nxt = points[np.minimum(i + 1, len(points) - 1)]
    span = b[..., 0] - a[..., 0]
    t = np.clip((z - a[..., 0]) / span, 0.0, 1.0)
    da = (b[..., 1] - prev[..., 1]) / (b[..., 0] - prev[..., 0])
    db = (nxt[..., 1] - a[..., 1]) / (nxt[..., 0] - a[..., 0])
    return a[..., 1] + (b[..., 1] - a[..., 1]) * t*t*(3-2*t) + span*t*(1-t)*(da*(1-t)-db*t)


COAST_POINTS = None  # [(x, z)] traced from the painted sea (painted_coast); None = the analytic coast


def painted_coast():
    """The shoreline as drawn on the concept map: for each x, the northmost point of the open sea (the sea lies to
    the south-west). Smoothed a little; written to coast.json for the game (WorldLayout.coast_z)."""
    sampler = concept_relief.load()
    xs = np.arange(-4400.0, 1201.0, 50.0)
    zs = np.arange(-600.0, 4400.0, 8.0)
    out = []
    for x in xs:
        sea = sampler(np.full_like(zs, x), zs)["sea"] > .5
        run = np.convolve(sea, np.ones(6), "valid") >= 6           # solid sea, not a speck
        hit = np.flatnonzero(run)
        out.append(zs[hit[0]] if hit.size else np.nan)
    z = np.array(out)
    ok = ~np.isnan(z)
    # beyond the painted sea (east of the bottom edge) the shore keeps running south-east off the map
    first, last = np.flatnonzero(ok)[[0, -1]]
    z[:first] = z[first] - (xs[first] - xs[:first]) * .6
    z[last + 1:] = z[last] + (xs[last + 1:] - xs[last]) * 1.2
    z = np.convolve(np.pad(z, 3, mode="edge"), np.ones(7) / 7, "valid")
    return [(float(a), float(b)) for a, b in zip(xs, z)]


def coast_z(x):
    if COAST_POINTS is not None:
        px, pz = np.array(COAST_POINTS).T
        x = np.asarray(x, dtype=float)
        lo = pz[0] + (x - px[0]) * (pz[1] - pz[0]) / (px[1] - px[0])
        hi = pz[-1] + (x - px[-1]) * (pz[-1] - pz[-2]) / (px[-1] - px[-2])
        return np.where(x < px[0], lo, np.where(x > px[-1], hi, np.interp(x, px, pz)))
    coast = LAYOUT["coast"]
    dx = x - coast["center_x"]
    return coast["center_z"] + dx * coast["slope"] + 110*np.sin(dx*.0033) + 54*np.sin(dx*.0103+.55)


def mound(x, z, cx, cz, rx, rz):
    return np.exp(-2.0 * (((x - cx) / rx)**2 + ((z - cz) / rz)**2))


# Settlements: (layout key, flat radius, ramp). Mountains fade out around each one, so every town sits on
# level ground with gentle slopes around it (the concept map: ruins in an open central plain, the clans in
# their valleys).
SITES = [("player_camp", 45, 160), ("aruun", 90, 200), ("stone", 75, 220), ("north", 75, 240), ("red", 80, 200)]


def site_clearance(x, z):
    """0 on and right around a settlement, 1 well away from all of them."""
    keep = np.ones_like(x)
    for name, radius, ramp in SITES:
        cx, cz = LAYOUT[name]
        d = np.hypot(x - cx, z - cz)
        keep = np.minimum(keep, smoothstep(radius + 20.0, radius + 20.0 + ramp, d))
    return keep


def river_distance(x, z):
    return np.minimum.reduce([river_band(x, z, r) for r in LAYOUT["rivers"]])


_CONCEPT = None


def relief(x, z):
    """The landforms painted on the world concept C3 (tools/reference/harta_c3.png, read by concept_c3.py): mountains
    wherever it shows bare rock or snow, as high as the painted mass is broad; the snowy plateau in the north lifted
    as a whole; the badlands and the canyon corridor stepped mesas, not peaks; the Arun basin a level floor inside
    its cliffs; the swamp basin low, wet ground; forest and meadow low rolling ground; and a ring of mountains
    closing the world at its edge. Ridged noise shapes the crests; near rivers and towns they drop to foothills."""
    global _CONCEPT
    if _CONCEPT is None:
        _CONCEPT = concept_relief.load()
    c = _CONCEPT(x, z)
    wx = x + fbm(Noise(202), x/1250, z/1250, 3)*260
    wz = z + fbm(Noise(203), x/1250, z/1250, 3)*260
    detail = fbm(Noise(204), x/115, z/115, 4)
    broad = fbm(Noise(205), x/900, z/900, 5)
    rolling = fbm(Noise(207), x/340, z/340, 3)
    # long ridge lines (few octaves: the high ones crumpled the ranges like paper); the hydraulic erosion in main()
    # cuts the valleys and spurs into them, as water does
    # A structural grain links summits along the Stone Spine. The northern chain turns
    # across the plateau, with shorter oblique spurs draining its flanks.
    strike = .32 + 1.04 * smoothstep(-1550, -3150, z)
    along = wx*np.sin(strike) + wz*np.cos(strike)
    across = wx*np.cos(strike) - wz*np.sin(strike)
    ridge = ridged(Noise(206), across/520, along/1500, 3, gain=.38)
    crest = np.clip((ridge - .2)/.7, 0, 1)
    fine = np.clip((ridged(Noise(210), (across + .4*along)/300, along/640, 2) - .25)/.7, 0, 1)   # secondary ridges
    snowy = smoothstep(.12, .45, c["snow_wide"])
    redw = smoothstep(.22, .55, c["red_wide"])
    sandw = smoothstep(.25, .6, c["sand_wide"])
    # the world's rim: mountains close it beyond the painting's edge
    # Offset the foothills along each border to give the horizon saddles and headlands.
    edge = np.maximum(np.abs(x), np.abs(z)) + 180*broad
    rim = smoothstep(3550.0, 4150.0, edge)
    # where the painting is mostly forest, meadow, steppe, sand or water the land stays low
    lowland = smoothstep(.45, .72, c["lowland"]) * (1 - snowy)
    lowland_wide = smoothstep(.4, .7, c["lowland_wide"]) * (1 - snowy)
    mountain = np.maximum(smoothstep(.3, .58, c["range"]) * (1 - .85*redw) * (1 - lowland), rim)
    core = smoothstep(.4, .8, c["core"]) * (1 - .85*redw) * (1 - lowland)
    uplift = np.maximum(smoothstep(.3, .9, c["wide"]) * (1 - lowland_wide), rim) * (45 + 110*snowy)
    plateau = snowy * 150.0                                    # the snowy alpine plateau stands high
    # a massif: one broad mass rising out of long, concave foot slopes (where the forest climbs), steepening toward
    # its crest; the jagged ridges and spires only on its upper part (the old peaks rose like spikes from the plain)
    # the mass follows a wider mask than the painted rock, so its foot slopes run out over a few hundred metres;
    # ordinary ranges stay ~130 m high (a range 600 m across can't be 350 m high without walls), the snowy plateau
    # and the rim keep their height
    soft = smoothstep(.2, .95, .3*c["range"] + .3*c["wide"] + .4*c["range_xl"]) * (1 - .85*redw) \
        * (1 - smoothstep(.45, .8, c["lowland_xl"]) * (1 - snowy))
    dome = np.clip(np.maximum(soft, rim), 0, 1)
    massif = dome ** 1.35 * (90 + 210*snowy + 110*rim)
    spires = dome ** 1.65 * crest * (.78 + .22*fine) * (135 + 255*snowy + 145*rim)
    peaks = massif + spires
    # mesas: flat tops in steps, cut by gullies (badlands, canyon corridor)
    t4 = (fbm(Noise(212), x/420, z/420, 3) + .5) * 4.0 + fbm(Noise(213), x/90, z/90, 2) * .35
    step = (np.floor(t4) + smoothstep(.62, 1.0, t4 - np.floor(t4))) / 4.0   # terraces with sloping risers
    mesa = redw * (30 + 70*np.clip(step, 0, 1)) * (.75 + .25*smoothstep(.2, .6, c["core"]))
    hills = (uplift + 25) * (.25*rolling + .1*detail) + 6*detail*core
    valleys = smoothstep(50.0, 260.0, river_distance(x, z))   # the rivers wind through valleys
    open_ground = site_clearance(x, z)
    keep = .3 + .7 * valleys * open_ground
    woods = smoothstep(.06, .2, c["forest"]) * (1 - mountain)
    plain = 18 + broad*8 + rolling*4 + detail*1.5 + woods * (10 + 8*rolling) * open_ground
    h = plain + uplift + plateau + hills + (peaks + mesa) * keep
    # the Arun basin: a level sandy floor ringed by its cliffs
    floor = 24 + detail*1.2 + rolling*1.5
    h = h + sandw * (floor - h)
    # the swamp: wet lowland just above the water, pools where it dips under
    swamp = smoothstep(.3, .7, c["swamp"]) * (1 - mountain)
    h = h + swamp * ((1.2 + 2.2*rolling + 1.2*detail) - h)
    return h


def erode(h, cell, seed=31):
    """Gullies and spurs on the mountain slopes (an erosion filter: stripes that run downhill, the way water cuts a
    slope). Per octave every point sums cosine stripes from the jittered points of a grid around it, each stripe
    turned to run along the local downhill direction and faded with distance; the result deepens the slope's
    valleys and sharpens the spurs between them, as much as the slope is steep. Coarse grid `h`, `cell` m apart."""
    rng = np.random.default_rng(seed)
    n = h.shape[0]
    yy, xx = np.mgrid[0:n, 0:n].astype(np.float32)
    total = np.zeros_like(h)
    for spacing, amp in ((34.0, 28.0), (16.0, 11.0), (7.0, 4.0)):    # grid spacing in cells, depth in metres
        gz, gx = np.gradient(h + total, cell)
        mag = np.sqrt(gx * gx + gz * gz)
        sx, sz = gx / np.maximum(mag, 1e-4), gz / np.maximum(mag, 1e-4)
        steep = np.clip((mag - 0.12) / 0.5, 0, 1)            # flat ground keeps its shape
        gi, gj = np.floor(xx / spacing), np.floor(yy / spacing)
        acc = np.zeros_like(h)
        wsum = np.zeros_like(h)
        jitter = rng.random((64, 64, 2)).astype(np.float32)
        freq = 2.0 * np.pi / spacing * 1.15
        for di in (-1, 0, 1):
            for dj in (-1, 0, 1):
                ci, cj = gi + di, gj + dj
                jx = jitter[(ci.astype(int)) % 64, (cj.astype(int)) % 64, 0]
                jz = jitter[(ci.astype(int)) % 64, (cj.astype(int)) % 64, 1]
                px, pz = (ci + jx) * spacing, (cj + jz) * spacing
                dx, dz = xx - px, yy - pz
                along_perp = dx * -sz + dz * sx              # across the slope: the stripes run downhill
                w = np.exp(-(dx * dx + dz * dz) / (spacing * spacing) * 1.6)
                acc += np.cos(along_perp * freq) * w
                wsum += w
        g = acc / np.maximum(wsum, 1e-4)                     # -1..1: valleys negative, spurs positive
        total += g * amp * steep
    return h + total


def hydraulic(h, cell):
    """Real erosion for the ranges: droplets (gen_backdrop.erode, Sebastian Lague's method) run downhill, dig
    channels and drop their load where they slow, so the slopes get a branching network of valleys with sharp spurs
    and ridges between them, the way water shapes real mountains (the old stripe filter left a crumpled-paper field
    of cones). Run at half resolution (~8 m cells, 1.6 M drops, ~1-2 min); its change is upsampled and added. Then a
    thermal pass lets material too steep to stand slide down: needle peaks become rock faces and scree aprons."""
    half = h[::2, ::2].astype(np.float64)
    eroded, _flow, _dep = gen_backdrop.erode(half, np.zeros(half.shape, bool), cell * 2.0, drops=1_600_000,
                                             batch=100_000, steps=80, seed=41)
    eroded = gen_backdrop.thermal(eroded, cell * 2.0, talus_deg=42.0, iters=5)
    delta = gen_terrain.upsample2(eroded - half)
    return h + delta.astype(np.float32)


def river_band(x, z, river):
    points = river["points"]
    sector = np.clip(z, points[0][0], points[-1][0])
    center = river_x(river, sector)
    gradient = (river_x(river, sector+1) - river_x(river, sector-1))*.5
    gradient *= smoothstep(points[0][0], points[0][0]+85, sector)
    gradient *= smoothstep(points[-1][0], points[-1][0]-85, sector)
    nearest = np.hypot((x-center)/np.sqrt(1+gradient**2), z-sector)
    return nearest


def cut_features(h, x, z):
    for river in LAYOUT["rivers"]:
        d = river_band(x, z, river)
        width = river["width"]
        # The source lies in the mountains: there the valley is a narrow gorge that opens out downstream
        # (a 380 m valley all the way up left flat round plates at the river heads).
        z0 = river["points"][0][0]
        opening = smoothstep(z0 - 60.0, z0 + 900.0, z)
        # A low alluvial bench follows the channel. Through high country the
        # floodplain pinches out and the valley sides meet the mountain flanks.
        upland = smoothstep(35, 180, h)
        rough = fbm(Noise(208), x/240, z/240, 3)
        bank = np.maximum(0, d - width*.44 + 1.6*np.sin(z*.052 + x*.032))
        bench = (20 + 75*opening) * (1 - .82*upland) * (1 + .4*rough)
        foot = np.maximum(0, bank - bench)
        side_slope = (.12 + .46*upland + .16*(1 - opening)) * (1 + .35*rough)
        # Smoothly roll off the bank, then steepen from the bench into the flank.
        profile = -1.65 + 4.5*(1 - np.exp(-bank/16)) + .035*bank
        profile += side_slope * foot**2 / (foot + 32)
        h = np.minimum(h, profile)
    # the Great Freshwater Lake (and the other big painted water): its shore follows the painting
    c = _CONCEPT(x, z)
    # big bodies only (the painted rivers are thin; the game's rivers cut their own beds); not on the plateau
    big = smoothstep(.22, .4, c["water_wide"]) * (1 - smoothstep(.3, .6, c["snow_wide"]))
    lake = smoothstep(.3, .6, c["water"]) * big
    if np.any(big > 0):
        depth = -1.2 - 5.5 * smoothstep(.45, .85, c["water_wide"])   # a clear, shallow-looking lake
        shore = 0.8 + smoothstep(.5, .0, c["water"]) * 28.0   # the shore rises gently away from the water
        h = np.minimum(h, (1 - big)*h + big*shore + smoothstep(.15, .85, lake)*(depth - shore))
    return h


def flatten_sites(h, x, z, sample):
    for name, radius, ramp in SITES:
        cx, cz = LAYOUT[name]
        distance = np.hypot(x-cx, z-cz)
        flat = 1 - smoothstep(radius*.6, radius+ramp*.6, distance)
        flat *= smoothstep(.3, 2.5, h)  # never lift a river bed, ford or the shore
        h = h + flat * (max(sample(cx, cz), 3.0) - h)
    return h


def bake_streams(h, axis):
    if LAYOUT.get("version", 2) >= 3:
        # C3: brooks off the hills into the rivers (the last point is moved onto the river)
        R = LAYOUT["rivers"]
        courses = [
            # down from the western hills, past the player's camp (~150 m north of it) into the valley's river
            ("valley_brook", [(-3650,-1250),(-3520,-1080),(-3390,-930),(-3250,-820),(-3110,-770),(-2980,-760)],
             R[1], .45),
            # off the Stone Spine's western foot into the same river
            ("spine_brook", [(-2480,-430),(-2620,-330),(-2760,-240),(-2900,-170),(-3040,-150)], R[1], .35),
            # from the steppe's north-eastern hills into the steppe river
            ("steppe_brook", [(3550,-1750),(3420,-1560),(3280,-1380),(3100,-1180),(2880,-1000)], R[2], .40),
            # through the jungle basin into its river
            ("jungle_brook", [(3550,1450),(3380,1620),(3150,1780),(2900,1900),(2600,2000)], R[2], .45),
        ]
    else:
        courses = [
            ("western_run", [(-3100,-780),(-2900,-620),(-2610,-470),(-2250,-350),(-1710,-220),(-1120,-120)],
             LAYOUT["rivers"][2], .55),
            ("red_hills_brook", [(2800,760),(2480,660),(2110,500),(1700,370),(1290,255),(620,140)],
             LAYOUT["rivers"][0], .40),
            ("coastal_brook", [(-3250,610),(-3080,780),(-2920,1050),(-2680,1240),(-2250,1400)],
             LAYOUT["rivers"][0], .25),
        ]
    mask = np.zeros_like(h)
    streams = []
    for name, course, parent, width in courses:
        last_z = course[-1][1]
        course[-1] = (float(river_x(parent, last_z)), last_z)
        points = gen_terrain.resample(gen_terrain.chaikin(np.array(course, dtype=float), 3), 12.0)
        levels = np.maximum(0.0, np.minimum.accumulate(gen_terrain.sample(h, axis, points[:,0], points[:,1])-.9))
        levels[-1] = 0.0
        for i in range(len(levels)-2, -1, -1):
            levels[i] = min(levels[i], levels[i+1] + np.linalg.norm(points[i+1]-points[i])*.075)
        gen_terrain.carve_creek(h, axis, points, levels, width, mask)
        streams.append({"id":name,"width":width,"points":np.column_stack((points, levels)).round(2).tolist()})
    (OUT / "streams.json").write_text(json.dumps({"streams":streams}, separators=(",", ":")))
    channels = np.zeros((COARSE,COARSE,4), np.uint8)
    channels[...,0] = (mask[::2,::2]*255).astype(np.uint8)
    # G gullies (the ground lies below its surroundings), B ridges and spurs (above): the slope's form for the shader
    # (darker, scree- and snow-filled gullies; pale, wind-scoured crests), from the eroded relief ~25 m around
    coarse = h[::2, ::2].astype(np.float32)
    around = concept_relief.soft_blur(coarse, 9)
    lap = concept_relief.soft_blur(around - concept_relief.soft_blur(coarse, 2), 2)
    channels[...,1] = (np.clip(lap / 16.0, 0, 1) * 255).astype(np.uint8)
    channels[...,2] = (np.clip(-lap / 16.0, 0, 1) * 255).astype(np.uint8)
    channels[...,3] = 255
    write_png(OUT / "masks.png", channels)


def add_volcano(h, axis):
    cx, cz = LAYOUT["volcano"]
    ix = np.flatnonzero(np.abs(axis - cx) <= 265)
    iz = np.flatnonzero(np.abs(axis - cz) <= 265)
    x, z = np.meshgrid(axis[ix] - cx, axis[iz] - cz)
    r = np.hypot(x, z)
    angle = np.arctan2(z, x)
    foot = 240 + 14 * np.sin(3 * angle) + 8 * np.sin(7 * angle)
    rim = 32 + 3 * np.sin(5 * angle)
    cone = 175 * np.clip((foot - r) / (foot - rim), 0, 1) ** 1.6
    bowl = 145 + 30 * smoothstep(15, rim, r)
    h[np.ix_(iz, ix)] += np.minimum(cone, bowl)


def _bilinear(img, fx, fz):
    """Sample img[z, x] (or img[z, x, c]) at fractional indices."""
    h, w = img.shape[:2]
    fx = np.clip(fx, 0, w - 1.001)
    fz = np.clip(fz, 0, h - 1.001)
    x0 = np.floor(fx).astype(np.int32)
    z0 = np.floor(fz).astype(np.int32)
    x1 = x0 + 1
    z1 = z0 + 1
    tx = (fx - x0)[..., None]
    tz = (fz - z0)[..., None]
    return (img[z0, x0] * (1 - tx) + img[z0, x1] * tx) * (1 - tz) + (img[z1, x0] * (1 - tx) + img[z1, x1] * tx) * tz


def bake_map(h, file):
    """The in-game map, seen from above the way a lit model is: the real ground, biome by biome, with the sun on
    one face of each ridge. Not a flat painted diagram."""
    n = 2048
    px = 2 * PLAYABLE / n
    coords = -PLAYABLE + (np.arange(n) + .5) * px
    cell = (2 * HALF) / (h.shape[0] - 1)
    f = np.clip((coords + HALF) / cell, 0, h.shape[0] - 1.001)
    x, z = np.meshgrid(coords, coords)
    fx, fz = np.meshgrid(f, f)
    terrain = _bilinear(h[..., None], fx, fz)[..., 0]
    # A few metres of blur, so a 2 m sample does not speckle, and the ridges stay.
    shade_h = concept_relief.soft_blur(terrain, 3)
    gz, gx = np.gradient(shade_h, px)
    ex = 1.35  # enough slope to read from above, not so much that a ridge burns out
    light = np.array([-0.48, 0.80, -0.36], np.float32)
    light /= np.linalg.norm(light)
    nx, ny, nz = -gx * ex, np.ones_like(gx), -gz * ex
    ndl = np.clip((nx * light[0] + ny * light[1] + nz * light[2]) / np.sqrt(nx * nx + ny * ny + nz * nz), 0, 1)
    broad = concept_relief.soft_blur(terrain, 8)
    ao = np.clip(0.72 + (terrain - broad) * 0.018, 0.55, 1.0)
    global _CONCEPT
    if _CONCEPT is None:
        _CONCEPT = concept_relief.load()
    c = _CONCEPT(x, z)
    meadow = np.array([0.34, 0.44, 0.22], np.float32)
    tint = np.broadcast_to(meadow, terrain.shape + (3,)).copy()

    def lay(color, weight):
        nonlocal tint
        tint = tint * (1 - weight[..., None]) + color * weight[..., None]

    lay(np.array([0.15, 0.26, 0.13]), np.clip(c["forest"] * 1.15, 0, 1) * 0.82)
    lay(np.array([0.11, 0.30, 0.14]), smoothstep(0.25, 0.55, c["jungle"]) * 0.9)
    lay(np.array([0.55, 0.46, 0.22]), smoothstep(0.15, 0.42, c["steppe_wide"]) * 0.8)
    lay(np.array([0.58, 0.32, 0.20]), smoothstep(0.15, 0.42, c["red_wide"]) * 0.88)
    lay(np.array([0.48, 0.50, 0.38]), smoothstep(0.02, 0.12, c["snow_wide"]) * 0.7)
    lay(np.array([0.72, 0.64, 0.42]), smoothstep(0.2, 0.5, c["sand_wide"]) * 0.85)
    lay(np.array([0.18, 0.24, 0.15]), smoothstep(0.3, 0.7, c["swamp"]) * 0.75)
    taiga = smoothstep(0.1, 0.32, c["snow_wide"])
    lay(np.array([0.28, 0.36, 0.28]), taiga * 0.55)
    slope = np.hypot(gx, gz)
    lay(np.array([0.46, 0.43, 0.38]), np.clip((slope - 0.38) / 0.45, 0, 1))
    snow = np.maximum(smoothstep(150, 240, terrain) * np.clip(taiga * 1.3, 0, 1), smoothstep(250, 340, terrain))
    lay(np.array([0.86, 0.88, 0.90]), snow)
    # A flat meadow stays near its colour. A slope only leans lighter or darker, so a ridge
    # does not burn white or drop to a black stripe.
    shade = (0.74 + 0.38 * ndl) * (0.9 + 0.1 * ao)
    tint = tint * shade[..., None]
    water_mask = terrain < 0.18
    shore = (~water_mask) & (concept_relief.soft_blur(water_mask.astype(np.float32), 1) > 0.08)
    tint = np.where(shore[..., None], tint * 0.9, tint)
    depth = np.clip((0.18 - terrain) / 7.0, 0, 1)
    water = np.array([0.10, 0.28, 0.36]) * (1 - depth[..., None]) + np.array([0.04, 0.13, 0.22]) * depth[..., None]
    tint = np.where(water_mask[..., None], water, tint)
    img = np.empty((n, n, 4), np.uint8)
    img[..., :3] = np.clip(tint * 255, 0, 255)
    img[..., 3] = 255
    write_png(file, img)


def bake_biomes(h, axis):
    """Climate and ground cover for the game and its shaders, read from the concept (ForestWorld.*_at,
    biome.gdshaderinc), over the whole baked square (x, z -HALF..HALF), 512 px:
      biome_a.png  R snowy taiga (the alpine plateau)  G jungle  B steppe  A red rock (badlands, canyon)
      biome_b.png  R tundra (the cold open fringe round the plateau)  G sand (the Arun basin)  B swamp
                   A forest (how wooded the concept paints the ground)"""
    n = 512
    coords = np.linspace(-HALF, HALF, n)
    x, z = np.meshgrid(coords, coords)
    c = _CONCEPT(x, z)
    taiga = smoothstep(.1, .32, c["snow_wide"])
    tundra = smoothstep(.02, .1, c["snow_wide"]) * (1 - taiga)
    jungle = smoothstep(.25, .55, c["jungle"])
    steppe = smoothstep(.15, .42, c["steppe_wide"]) * (1 - jungle)
    red = smoothstep(.15, .42, c["red_wide"])
    sand = smoothstep(.2, .5, c["sand_wide"])
    swamp = smoothstep(.3, .7, c["swamp"])
    forest = np.clip(c["forest"] * 1.6, 0, 1)
    for name, chans in (("biome_a.png", (taiga, jungle, steppe, red)), ("biome_b.png", (tundra, sand, swamp, forest))):
        img = np.dstack([np.clip(ch * 255, 0, 255).astype(np.uint8) for ch in chans])
        write_png(OUT / name, img)


def bake_lakes():
    """Standing water outside the rivers: ellipses round the Great Freshwater Lake (the painted big water) and the
    swamp's pools, for the game's water surfaces and swimming volumes (lakes.json, ForestWorld.LAKES). The surface
    lies at the water level; the terrain hides it wherever the ground stands above."""
    n = 800
    coords = np.linspace(-PLAYABLE, PLAYABLE, n)
    x, z = np.meshgrid(coords, coords)
    c = _CONCEPT(x, z)
    lakes = []
    big = (c["water_wide"] > .22) & (c["snow_wide"] < .3) & (c["water"] > .3)
    if big.any():
        xs, zs = x[big], z[big]
        lakes.append([float((xs.min() + xs.max()) / 2), float((zs.min() + zs.max()) / 2),
                      float((xs.max() - xs.min()) / 2 * 1.45 + 60), float((zs.max() - zs.min()) / 2 * 1.45 + 60)])
    swamp = c["swamp"] > .5
    if swamp.any():
        xs, zs = x[swamp], z[swamp]
        lakes.append([float((xs.min() + xs.max()) / 2), float((zs.min() + zs.max()) / 2),
                      float((xs.max() - xs.min()) / 2 * 1.42), float((zs.max() - zs.min()) / 2 * 1.42)])
    (OUT / "lakes.json").write_text(json.dumps({"lakes": [[round(v, 1) for v in lk] for lk in lakes]}))
    return lakes


def main():
    global COAST_POINTS
    OUT.mkdir(parents=True, exist_ok=True)
    COAST_POINTS = [(-6000.0, 99999.0), (6000.0, 99999.0)]   # no sea on C3
    (OUT / "coast.json").write_text(json.dumps({"points": [[round(a, 1), round(b, 1)] for a, b in COAST_POINTS]},
                                               separators=(",", ":")))
    axis = np.linspace(-HALF, HALF, COARSE, dtype=np.float32)
    x, z = np.meshgrid(axis, axis)
    coarse = relief(x, z).astype(np.float32)
    cell0 = float(axis[1] - axis[0])
    mountains = smoothstep(40.0, 120.0, coarse)                # erosion on the ranges, not on the plains
    coarse = coarse + (hydraulic(coarse, cell0) - coarse) * mountains
    h = gen_terrain.upsample2(coarse)
    size = h.shape[0]
    axis = np.linspace(-HALF, HALF, size, dtype=np.float32)
    cell = float(axis[1]-axis[0])
    # Each town's level: the median of the finished ground (after the coast and river cuts) over its flat disc,
    # so the levelling neither builds a mound nor digs a pit.
    reference = {}
    for name, radius, _ramp in SITES:
        cx, cz = LAYOUT[name]
        ix = np.flatnonzero(np.abs(axis - cx) <= radius)
        iz = np.flatnonzero(np.abs(axis - cz) <= radius)
        px, pz = np.meshgrid(axis[ix], axis[iz])
        inside = np.hypot(px - cx, pz - cz) <= radius
        ground = cut_features(h[np.ix_(iz, ix)].copy(), px, pz)
        reference[name] = float(np.median(ground[inside]))
    height_by_point = {tuple(LAYOUT[name]): value for name,value in reference.items()}
    for start in range(0, size, 180):
        end = min(start+180, size)
        x, z = np.meshgrid(axis, axis[start:end])
        part = cut_features(h[start:end], x, z)
        h[start:end] = flatten_sites(part, x, z, lambda px,pz: height_by_point[px,pz])
    bake_streams(h, axis)
    cave_specs = [{"id": c["id"], "entry": tuple(float(v) for v in c["at"]), "dir": float(c["dir"]),
                   "length": 68. if i == 0 else 28., "hw": 3. if i == 0 else 2.6, "height": 4.2 if i == 0 else 3.6,
                   "chamber": 9. if i == 0 else 5.5, "chamber_height": 7.5 if i == 0 else 4.8}
                  for i, c in enumerate(LAYOUT["caves"])]
    caves = []
    for cave in cave_specs:
        cx, cz = cave["entry"]
        ix = np.flatnonzero(np.abs(axis-cx) < 175)
        iz = np.flatnonzero(np.abs(axis-cz) < 175)
        patch = h[np.ix_(iz, ix)].copy()
        # The cave helper uses one shared square axis, so apply it in translated
        # coordinates and put the saved set of roof rings back in world space.
        count = min(len(iz), len(ix))
        local_axis = np.arange(count)*cell
        px, pz = np.meshgrid(local_axis, local_axis)
        ox, oz = float(axis[ix[0]]), float(axis[iz[0]])
        local = dict(cave, entry=(cx-ox, cz-oz))
        gen_terrain.CAVES = [local]
        patch = patch[:count,:count]
        result = gen_terrain.carve_caves(patch, px, pz, local_axis, np.zeros_like(patch))[0]
        result["entry"] = [cx, cz]
        for ring in result["rings"]:
            ring["x"] += ox
            ring["z"] += oz
        caves.append(result)
        h[np.ix_(iz[:count], ix[:count])] = patch
    (OUT / "caves.json").write_text(json.dumps({"caves":caves}, separators=(",", ":")))
    if LAYOUT.get("version", 2) < 3:
        add_volcano(h, axis)
    h = (np.round(h*100)/100).astype("<f4")
    (OUT / "height.bin").write_bytes(zlib.compress(h.tobytes(), 6))
    bake_map(h, OUT / "relief.png")
    bake_biomes(h, axis)
    print("lakes", bake_lakes())
    for name, center in height_by_point.items():
        print(name, round(center,1))
    print(f"Baked {size}² terrain and 1600² map from the same geography.")


if __name__ == "__main__":
    main()
