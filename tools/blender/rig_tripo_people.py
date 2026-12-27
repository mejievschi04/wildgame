"""Puts the people generated in Tripo on the game's human skeleton.

  blender -b --factory-startup -P tools/blender/rig_tripo_people.py -- [name ...]

Reads  art_source/tripo/<name>.glb (raw exports, ~38k triangles, 4K maps; git-ignored).
Writes assets/models/humans/SK_Human_<Body>.gltf/.bin, textures/T_Human_<Body>_{body,normal}.*, and the severed
parts parts/SM_Part_<Body>_<region>.gltf.

The skeleton and its clips come from SK_Human_SapiensM (see rig_sapiens.py, whose pose P is used here too). Each
body has its own joint places, measured on the sculpt in metres; the whole rig is scaled to the person's size, so the
clips stay in proportion. Skin weights follow the distance *through the body* (a voxel solid) to each bone, so a hand
hanging beside a skirt never takes the skirt along; cloth below the hips then goes part of the way with the legs.
"""
import hashlib
import heapq
import json
import math
import os
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import rig_sapiens as rs  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(HERE))
RAW = os.path.join(ROOT, "art_source", "tripo")
OUT = os.path.join(ROOT, "assets", "models", "humans")
BASE = os.path.join(OUT, "SK_Human_SapiensM.gltf")

# height: top of the sculpt (hair, horns). scale: the person against the 1.82 m skeleton.
# Joints: (x to the side, y up, z forward), metres on the sculpt, left side mirrored. trunk: hip, neck, head.
# cloth: how far the cloth below the hips goes with the legs. tris: triangles kept.
PEOPLE = {
    "ura": dict(body="Ura", height=1.60, scale=0.845, tris=20000, cloth=0.85, joints=dict(
        upperarm=(.155, 1.270, .035), lowerarm=(.250, 1.035, .060), hand=(.295, .826, .095), calf=(.150, .440, .000),
        foot=(.190, .080, -.040), ball=(.205, .012, .095)),
        trunk=((.095, .870, .000), (1.330, .045), (1.420, .075))),
    "seya": dict(body="SapiensF", height=1.70, scale=0.870, tris=20000, cloth=0.6, joints=dict(
        upperarm=(.155, 1.325, .005), lowerarm=(.245, 1.080, -.020), hand=(.300, .875, .025), calf=(.150, .460, -.030),
        foot=(.205, .085, -.055), ball=(.225, .012, .085)),
        trunk=((.095, .900, .000), (1.390, .010), (1.480, .025))),
    "nua": dict(body="Nua", height=1.22, scale=0.600, tris=16000, cloth=0.7, joints=dict(
        upperarm=(.125, .925, .010), lowerarm=(.194, .777, .025), hand=(.245, .615, .060), calf=(.085, .320, -.010),
        foot=(.100, .065, -.050), ball=(.115, .010, .040)),
        trunk=((.068, .600, .000), (.970, .000), (1.040, .020))),
    "neander_f": dict(body="NeanderthalF", height=1.58, scale=0.800, tris=17000, cloth=0.75, joints=dict(
        upperarm=(.165, 1.210, .020), lowerarm=(.278, .990, .035), hand=(.350, .813, .080), calf=(.145, .420, -.045),
        foot=(.185, .080, -.095), ball=(.205, .012, .040)),
        trunk=((.095, .820, -.010), (1.270, .020), (1.360, .050))),
    "neander_m": dict(body="NeanderthalM", height=1.66, scale=0.846, tris=17000, cloth=0.6, joints=dict(
        upperarm=(.180, 1.290, -.020), lowerarm=(.275, 1.060, .005), hand=(.325, .865, .070), calf=(.118, .430, -.030),
        foot=(.160, .080, -.055), ball=(.190, .012, .070)),
        trunk=((.095, .860, .000), (1.360, .010), (1.460, .035))),
    "grey": dict(body="Grey", height=1.72, scale=0.872, tris=17000, cloth=0.6, joints=dict(
        upperarm=(.200, 1.335, .025), lowerarm=(.300, 1.100, .050), hand=(.380, .900, .140), calf=(.155, .430, -.015),
        foot=(.200, .085, -.040), ball=(.225, .012, .115)),
        trunk=((.100, .900, .000), (1.410, .045), (1.490, .075))),
    "chief": dict(body="Chief", height=2.12, scale=1.045, tris=22000, cloth=0.7, joints=dict(
        upperarm=(.250, 1.600, .020), lowerarm=(.430, 1.260, .055), hand=(.520, 1.060, .110), calf=(.195, .500, .015),
        foot=(.250, .100, -.050), ball=(.285, .014, .130)),
        trunk=((.130, 1.060, .000), (1.690, .040), (1.800, .090))),
    # the people of the story, each with a body of their own ("seya" above became the common woman of the camps)
    "borg": dict(body="Borg", height=1.80, scale=0.925, tris=20000, cloth=0.6, joints=dict(
        upperarm=(.190, 1.415, -.030), lowerarm=(.325, 1.150, -.015), hand=(.380, .925, .045), calf=(.165, .480, -.050),
        foot=(.205, .085, -.080), ball=(.220, .012, .070)),
        trunk=((.100, .950, -.010), (1.490, -.005), (1.585, .010))),
    "seya2": dict(body="Seya", height=1.70, scale=0.870, tris=20000, cloth=0.6, joints=dict(
        upperarm=(.160, 1.330, -.025), lowerarm=(.265, 1.100, -.030), hand=(.360, .895, .025), calf=(.155, .475, -.055),
        foot=(.195, .085, -.090), ball=(.215, .012, .050)),
        trunk=((.095, .910, -.005), (1.400, .000), (1.480, .010))),
    "tikh": dict(body="Tikh", height=1.68, scale=0.850, tris=20000, cloth=0.6, joints=dict(
        upperarm=(.180, 1.315, .005), lowerarm=(.260, 1.065, -.010), hand=(.305, .840, .045), calf=(.137, .450, -.035),
        foot=(.160, .080, -.065), ball=(.190, .012, .070)),
        trunk=((.095, .870, -.005), (1.370, .010), (1.460, .030))),
    "holm": dict(body="Holm", height=1.86, scale=0.950, tris=20000, cloth=0.7, joints=dict(
        upperarm=(.210, 1.460, -.015), lowerarm=(.350, 1.165, .005), hand=(.410, .930, .060), calf=(.170, .490, -.025),
        foot=(.205, .090, -.040), ball=(.220, .012, .110)),
        trunk=((.100, .970, .000), (1.530, .015), (1.630, .045))),
    "irsa": dict(body="Irsa", height=1.60, scale=0.810, tris=20000, cloth=0.8, joints=dict(
        upperarm=(.180, 1.240, .025), lowerarm=(.288, .980, .015), hand=(.350, .770, .062), calf=(.155, .420, -.035),
        foot=(.190, .080, -.055), ball=(.205, .012, .080)),
        trunk=((.095, .830, -.010), (1.285, .035), (1.380, .060))),
    # the player: the same man in what he starts with and in each thing he can wear; these keep the player_* clips
    "hero": dict(body="Hero", height=1.82, scale=0.935, tris=20000, cloth=0.6, player=True, joints=dict(
        upperarm=(.205, 1.440, -0.040), lowerarm=(.305, 1.180, -0.045), hand=(.385, .960, 0.035), calf=(.155, .490, -0.050),
        foot=(.185, .090, -0.090), ball=(.215, .012, 0.060)),
        trunk=((.100, .955, -0.020), (1.510, -0.030), (1.605, -0.010))),
    "hero_hide": dict(body="HeroHide", height=1.82, scale=0.935, tris=20000, cloth=0.7, player=True, joints=dict(
        upperarm=(.205, 1.440, -0.030), lowerarm=(.305, 1.180, -0.035), hand=(.385, .960, 0.040), calf=(.155, .490, -0.040),
        foot=(.185, .090, -0.085), ball=(.215, .012, 0.065)),
        trunk=((.100, .955, -0.010), (1.510, -0.020), (1.605, 0.000))),
    "hero_bone": dict(body="HeroBone", height=1.82, scale=0.935, tris=20000, cloth=0.6, player=True, joints=dict(
        upperarm=(.205, 1.440, -0.015), lowerarm=(.305, 1.180, -0.020), hand=(.385, .960, 0.048), calf=(.155, .490, -0.025),
        foot=(.185, .090, -0.082), ball=(.215, .012, 0.068)),
        trunk=((.100, .955, 0.005), (1.510, -0.005), (1.605, 0.015))),
    "hero_fur": dict(body="HeroFur", height=1.82, scale=0.935, tris=20000, cloth=0.45, player=True, cape=True, joints=dict(
        upperarm=(.205, 1.440, 0.040), lowerarm=(.305, 1.180, 0.030), hand=(.385, .960, 0.073), calf=(.155, .490, 0.025),
        foot=(.185, .090, -0.050), ball=(.215, .012, 0.100)),
        trunk=((.100, .955, 0.055), (1.510, 0.050), (1.605, 0.070))),
}
SPINE = ("spine_01", "spine_02", "spine_03")
VOX = 0.0125          # metres at the 1.82 m scale
DROP_CLIPS = "player_"  # only the player's own bodies need these
REGIONS = {"head": ("neck_01", "head"), "arm_l": ("upperarm_l",), "arm_r": ("upperarm_r",),
           "leg_l": ("calf_l",), "leg_r": ("calf_r",)}


def targets(p):
    """Joint places at the skeleton's own scale: what rig_sapiens.build_pose asks for."""
    k = p["scale"]
    j, b = rs.load(BASE)
    _, rg, _, joints, names = rs.build_pose(j)
    rest = {names[i]: rg(i)[:3, 3] for i in joints}
    hip, neck, head = (np.array(v) / k for v in p["trunk"])
    ys = [0.0, rest["pelvis"][1], rest["neck_01"][1], rest["head"][1], 2.2]
    to = [0.0, hip[1], neck[0], head[0], head[0] + 2.2 - rest["head"][1]]
    dz = [hip[2] - rest["pelvis"][2]] * 2 + [neck[1] - rest["neck_01"][2], head[1] - rest["head"][2]] + \
         [head[1] - rest["head"][2]]
    out = {}
    for n, r in rest.items():
        if n in ("pelvis", "neck_01", "head", "clavicle_l", "clavicle_r") + SPINE:
            out[n] = np.array([r[0], np.interp(r[1], ys, to), r[2] + np.interp(r[1], ys, dz)])
    for s, m in (("_l", 1), ("_r", -1)):
        out["thigh" + s] = np.array([m * hip[0], hip[1], hip[2]])
        for n, v in p["joints"].items():
            out[n + s] = np.array([m * v[0], v[1], v[2]]) / k
    return out


# --------------------------------------------------------------------------------------------- mesh

def sculpt(path, height, scale, tris, hands):
    """The export, welded, stood on the ground at the skeleton's scale and thinned; hands and face keep more."""
    import bpy
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=path)
    o = [x for x in bpy.context.scene.objects if x.type == "MESH"][0]
    bpy.context.view_layer.objects.active = o
    o.select_set(True)
    bpy.ops.object.parent_clear(type="CLEAR_KEEP_TRANSFORM")
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    me = o.data
    if me.has_custom_normals:
        bpy.ops.mesh.customdata_custom_splitnormals_clear()
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.mesh.remove_doubles(threshold=1e-5)
    bpy.ops.object.mode_set(mode="OBJECT")
    V = np.empty(len(me.vertices) * 3)
    me.vertices.foreach_get("co", V)
    V = V.reshape(-1, 3)
    k = height / scale / np.ptp(V[:, 2])
    V *= k
    V[:, 2] -= V[:, 2].min()
    me.vertices.foreach_set("co", V.ravel())
    # weight 0: thinned freely, 1: kept
    keep = np.zeros(len(V))
    head = hands["head"]
    face = (V[:, 2] > head[1] - 0.10) & (V[:, 2] < head[1] + 0.13) & (np.abs(V[:, 0]) < 0.085) & (-V[:, 1] > head[2])
    keep[face] = 1.0
    for s in ("_l", "_r"):
        h = hands["hand" + s]
        near = np.linalg.norm(V - np.array([h[0], -h[2], h[1] - 0.09]), axis=1) < 0.13
        keep[near] = np.maximum(keep[near], 0.7)
    g = o.vertex_groups.new(name="thin")
    for i, w in enumerate(keep):
        g.add([i], 1.0 - w, "REPLACE")
    n = sum(len(f.vertices) - 2 for f in me.polygons)
    m = o.modifiers.new("d", "DECIMATE")
    m.ratio = min(1.0, tris / n)
    m.vertex_group = "thin"
    m.vertex_group_factor = 1.0
    m.use_collapse_triangulate = True
    bpy.ops.object.modifier_apply(modifier="d")
    me = o.data
    me.polygons.foreach_set("use_smooth", [True] * len(me.polygons))
    me.update()
    me.calc_loop_triangles()
    nv, nt = len(me.vertices), len(me.loop_triangles)
    V = np.empty(nv * 3)
    me.vertices.foreach_get("co", V)
    V = V.reshape(-1, 3)
    N = np.empty(nv * 3)
    me.vertex_normals.foreach_get("vector", N)
    N = N.reshape(-1, 3)
    T = np.empty(nt * 3, np.int32)
    me.loop_triangles.foreach_get("vertices", T)
    L = np.empty(nt * 3, np.int32)
    me.loop_triangles.foreach_get("loops", L)
    UV = np.empty(len(me.loops) * 2)
    me.uv_layers[0].data.foreach_get("uv", UV)
    UV = UV.reshape(-1, 2)[L]
    UV[:, 1] = 1 - UV[:, 1]
    g = lambda A: np.c_[A[:, 0], A[:, 2], -A[:, 1]]      # Blender -> glTF axes
    images = {}
    for im in bpy.data.images:
        for tag in ("basecolor", "normal", "rm"):
            if im.name.rsplit(".", 1)[0].endswith("_" + tag):
                images[tag] = im
    return g(V), g(N), T.reshape(-1, 3), UV, images


def warm(im):
    """The generated skin is a shade too pink beside the hides and the other bodies: some blue out of it. Skin is the
    only pink on the sheet; chalk and cloth stay."""
    px = np.empty(len(im.pixels), np.float32)
    im.pixels.foreach_get(px)
    px = px.reshape(-1, 4)
    r, g, b = px[:, 0], px[:, 1], px[:, 2]
    m = ramp(r - np.maximum(g, b) - .35 * (g - b), .03, .09) * ramp(r, .25, .38)
    px[:, 0] *= 1 - .02 * m
    px[:, 2] *= 1 - .08 * m
    im.pixels.foreach_set(px.ravel())
    im.update()


def save_image(im, path, size, quality=93):
    """Through a fresh image: the imported one keeps writing its own packed format whatever it is told."""
    import bpy
    im.scale(size, size)
    px = np.empty(size * size * 4, np.float32)
    im.pixels.foreach_get(px)
    px[3::4] = 1.0
    out = bpy.data.images.new("out", size, size, alpha=False)
    out.colorspace_settings.name = "Non-Color"      # bytes as they are; the sRGB header Blender adds breaks Godot
    out.pixels.foreach_set(px)
    out.file_format = "JPEG"
    out.save(filepath=path, quality=quality)


# --------------------------------------------------------------------------------------------- weights

def solid(V, T):
    """Voxels inside the body: the surface plus everything the outside can't reach."""
    lo = V.min(0) - 3 * VOX
    dim = np.ceil((V.max(0) - lo) / VOX).astype(int) + 3
    surf = np.zeros(dim, bool)
    a, b, c = V[T[:, 0]], V[T[:, 1]], V[T[:, 2]]
    size = max(np.linalg.norm(b - a, axis=1).max(), np.linalg.norm(c - a, axis=1).max())
    n = int(np.ceil(size / (VOX * 0.6)))
    big = np.maximum(np.linalg.norm(b - a, axis=1), np.linalg.norm(c - a, axis=1))
    for i in range(n + 1):
        for k in range(n + 1 - i):
            use = big > (max(i, k, 1) - 1) / n * size * 0  # every triangle, coarse ones need all samples
            u, v = i / n, k / n
            p = a[use] + u * (b - a)[use] + v * (c - a)[use]
            q = ((p - lo) / VOX).astype(int)
            surf[q[:, 0], q[:, 1], q[:, 2]] = True
    out = np.zeros(dim, bool)
    out[0], out[-1], out[:, 0], out[:, -1], out[:, :, 0], out[:, :, -1] = (True,) * 6
    out &= ~surf
    while True:
        g = out.copy()
        g[1:] |= out[:-1]
        g[:-1] |= out[1:]
        g[:, 1:] |= out[:, :-1]
        g[:, :-1] |= out[:, 1:]
        g[:, :, 1:] |= out[:, :, :-1]
        g[:, :, :-1] |= out[:, :, 1:]
        g &= ~surf
        if (g == out).all():
            break
        out = g
    return ~out, lo


def through(body, lo, segs, V):
    """Distance from each vertex to each bone, walked inside the body."""
    cells = np.argwhere(body)
    idx = -np.ones(body.shape, int)
    idx[tuple(cells.T)] = np.arange(len(cells))
    centre = lo + (cells + 0.5) * VOX
    steps = [(x, y, z) for x in (-1, 0, 1) for y in (-1, 0, 1) for z in (-1, 0, 1) if (x, y, z) != (0, 0, 0)]
    nb = np.stack([idx[tuple((cells + s).T)] for s in steps], 1).tolist()
    ln = [VOX * math.sqrt(x * x + y * y + z * z) for x, y, z in steps]
    at = idx[tuple(((V - lo) / VOX).astype(int).T)]
    lost = np.where(at < 0)[0]
    for i in lost:
        at[i] = np.argmin(((centre - V[i]) ** 2).sum(1))
    D = np.empty((len(V), len(segs)))
    for s, (p, q) in enumerate(segs):
        e = rs.seg_dist(centre, p, q)
        near = e < max(e.min() + VOX * 0.6, VOX)
        dist = np.full(len(cells), 9.0)
        dist[near] = e[near]
        heap = [(d, i) for d, i in zip(e[near].tolist(), np.where(near)[0].tolist())]
        heapq.heapify(heap)
        dl = dist.tolist()
        while heap:
            d, i = heapq.heappop(heap)
            if d > dl[i]:
                continue
            for j, w in zip(nb[i], ln):
                if j >= 0 and d + w < dl[j]:
                    dl[j] = d + w
                    heapq.heappush(heap, (d + w, j))
        D[:, s] = np.array(dl)[at]
        # grid steps overestimate a straight line a little: never report less than the straight distance
        D[:, s] = np.maximum(D[:, s] * 0.95, rs.seg_dist(V, p, q))
    return D


def ramp(x, a, b):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def weigh(V, T, G, names, joints, cloth, cape=False):
    by = {v: k for k, v in names.items()}
    col = {names[i]: k for k, i in enumerate(joints)}
    pos = lambda n: G[by[n]][:3, 3]
    segs, bones = [], []

    def bone(n, a, b):
        bones.append(n)
        segs.append((np.asarray(a, float), np.asarray(b, float)))

    bone("pelvis", pos("thigh_l"), pos("thigh_r"))
    bone("spine_01", pos("spine_01"), pos("spine_02"))
    bone("spine_02", pos("spine_02"), pos("spine_03"))
    bone("spine_03", pos("spine_03"), pos("neck_01") - [0, .05, 0])
    bone("neck_01", pos("neck_01"), pos("head"))
    bone("head", pos("head") + [0, .03, 0], pos("head") + [0, .16, .02])
    for s in ("_l", "_r"):
        up, el, wr = pos("upperarm" + s), pos("lowerarm" + s), pos("hand" + s)
        bone("clavicle" + s, pos("clavicle" + s) * .5 + up * .5, up * .9 + pos("clavicle" + s) * .1)
        bone("upperarm" + s, up * .9 + el * .1, el)
        bone("lowerarm" + s, el, wr)
        bone("hand" + s, wr, pos("middle_03" + s))
        hp, kn, an, ba = pos("thigh" + s), pos("calf" + s), pos("foot" + s), pos("ball" + s)
        bone("thigh" + s, hp * .85 + kn * .15, kn)
        bone("calf" + s, kn, an)
        bone("foot" + s, an, ba)
        bone("ball" + s, ba, ba + [0, 0, .07])
    body, lo = solid(V, T)
    D = through(body, lo, segs, V)
    B = {n: i for i, n in enumerate(bones)}
    W4 = 1.0 / (D + 0.012) ** 4
    W4[:, B["neck_01"]] *= 0.7
    W4 /= W4.sum(1, keepdims=True)

    # cloth hanging free below the hips: near a leg in space, far from it through the body
    hip = pos("pelvis")[1]
    legs = {s: np.minimum(rs.seg_dist(V, pos("thigh" + s), pos("calf" + s)),
                          rs.seg_dist(V, pos("calf" + s), pos("foot" + s))) for s in ("_l", "_r")}
    leg_e = np.minimum(legs["_l"], legs["_r"])
    leg_d = D[:, [B[n + s] for n in ("thigh", "calf", "foot") for s in ("_l", "_r")]].min(1)
    arm_d = D[:, [B[n + s] for n in ("lowerarm", "hand") for s in ("_l", "_r")]].min(1)
    knee, ankle = pos("calf_l")[1], pos("foot_l")[1]
    free = ramp(leg_d - leg_e, 0.03, 0.10) * ramp(hip + 0.02 - V[:, 1], 0.0, 0.06) * ramp(V[:, 1], ankle, ankle + .08)
    free *= ramp(arm_d / D[:, [B["pelvis"], B["thigh_l"], B["thigh_r"]]].min(1), 0.5, 1.0)   # fingertips aren't cloth
    side = ramp(V[:, 0], -0.10, 0.10)                       # 1: the left leg's half
    down = ramp(hip + 0.04 - V[:, 1], 0.0, 0.26) * cloth
    down *= 1 - 0.35 * ramp(-(V[:, 2] - pos("pelvis")[2]), 0.16, 0.26)   # a cloak hangs behind, off the legs
    low = ramp(knee + 0.10 - V[:, 1], 0.0, 0.30) * 0.45     # and below the knee some of the shin's swing
    C = np.zeros_like(W4)
    C[:, B["pelvis"]] = 1 - down
    for s, half in (("_l", side), ("_r", 1 - side)):
        C[:, B["thigh" + s]] = down * half * (1 - low)
        C[:, B["calf" + s]] = down * half * low
    W4 = W4 * (1 - free)[:, None] + C * free[:, None]

    if cape:
        # one sheet hanging down the back: it goes with the spine and the hips, and only leans after the legs, so it
        # never parts down the middle nor spreads with the elbows
        y, back = V[:, 1], pos("pelvis")[2] - V[:, 2]
        top = pos("spine_03")[1] + 0.08
        arm_e = np.min([rs.seg_dist(V, pos(p + s), pos(q + s)) for s in ("_l", "_r") for p, q in
                        (("upperarm", "lowerarm"), ("lowerarm", "hand"), ("hand", "middle_03"))], axis=0)
        tips = np.min([rs.seg_dist(V, pos(f + "_01" + s), 2.2 * pos(f + "_03" + s) - 1.2 * pos(f + "_02" + s))
                       for s in ("_l", "_r") for f in ("thumb", "index", "middle", "ring", "pinky")], axis=0)
        arm_e = np.minimum(arm_e, tips + 0.015)
        edge = ramp(back, -0.02, 0.02) * ramp(arm_e, 0.05, 0.075) * ramp(np.abs(V[:, 0]), 0.19, 0.23)  # beside the hands
        m = np.maximum(ramp(back, 0.09, 0.14), edge) * ramp(top + 0.06 - y, 0.0, 0.14) * ramp(y, ankle + .12, ankle + .2)
        m *= np.where(y < hip, ramp(leg_e, 0.085, 0.11), 1.0)
        C = np.zeros_like(W4)
        ys = [hip, pos("spine_01")[1], pos("spine_02")[1], pos("spine_03")[1]]
        for i, n in enumerate(("pelvis",) + SPINE):
            C[:, B[n]] = np.interp(y, ys, np.eye(4)[i])
        pull = ramp(hip - y, 0.0, 0.5) * 0.65
        half = ramp(V[:, 0], -0.32, 0.32)
        C *= (1 - pull)[:, None]
        C[:, B["thigh_l"]] += pull * half
        C[:, B["thigh_r"]] += pull * (1 - half)
        W4 = W4 * (1 - m)[:, None] + C * m[:, None]

    W = np.zeros((len(V), len(joints)))
    for n, i in B.items():
        W[:, col[n]] = W4[:, i]
    for i in range(3):                                       # along the surface
        E = np.concatenate([T[:, [0, 1]], T[:, [1, 2]], T[:, [2, 0]]])
        E = np.concatenate([E, E[:, ::-1]])
        acc = np.zeros_like(W)
        np.add.at(acc, E[:, 0], W[E[:, 1]])
        W = 0.5 * W + 0.5 * acc / np.maximum(np.bincount(E[:, 0], minlength=len(V)), 1)[:, None]

    for s in ("_l", "_r"):
        # the forearm's turn is shared with its twist bone
        a, b = pos("lowerarm" + s), pos("hand" + s)
        t = np.clip(((V - a) @ (b - a)) / ((b - a) @ (b - a)), 0, 1)
        f = W[:, col["lowerarm" + s]].copy()
        tw = ramp(t, 0.15, 0.85)
        W[:, col["lowerarm" + s]] = f * (1 - tw)
        W[:, col["lowerarm_twist_01" + s]] = f * tw
        # the hand's share goes to palm and fingers, by plain distance
        h = W[:, col["hand" + s]].copy()
        on = np.where(h > 0.01)[0]
        chain, cn = [], []
        for finger in ("index", "middle", "ring", "pinky", "thumb"):
            j3 = [pos("%s_0%d%s" % (finger, q, s)) for q in (1, 2, 3)]
            j3.append(j3[2] + (j3[2] - j3[1]) * 0.9)
            if finger != "thumb":
                chain.append((b, j3[0]))
                cn.append("hand" + s)
            for q in range(3):
                chain.append((j3[q], j3[q + 1]))
                cn.append("%s_0%d%s" % (finger, q + 1, s))
        d = np.stack([rs.seg_dist(V[on], p, q) for p, q in chain], 1)
        w = 1.0 / (d + 0.004) ** 5
        w /= w.sum(1, keepdims=True)
        W[on, col["hand" + s]] = 0
        for q, n in enumerate(cn):
            W[on, col[n]] += h[on] * w[:, q]
    return W


# --------------------------------------------------------------------------------------------- files

def write(gltf, o, path):
    base = os.path.splitext(os.path.basename(path))[0]
    gltf["buffers"] = [{"byteLength": len(o.buf), "uri": base + ".bin"}]
    gltf["accessors"], gltf["bufferViews"] = o.accs, o.views
    gltf["asset"] = {"version": "2.0", "generator": "WILDBOUND rig_tripo_people.py",
                     "extras": {"bin": hashlib.md5(o.buf).hexdigest()}}   # Godot reimports on a changed .gltf only
    open(os.path.join(os.path.dirname(path), base + ".bin"), "wb").write(o.buf)
    json.dump(gltf, open(path, "w", newline="\n"), indent=1)


def split(V, N, T, UV, *more):
    """Vertices split where the texture is cut."""
    key = np.c_[T.reshape(-1), np.round(UV * 65535).astype(np.int64)]
    _, first, inv = np.unique(key, axis=0, return_index=True, return_inverse=True)
    v = T.reshape(-1)[first]
    return [V[v], N[v], UV[first].astype(np.float32)] + [m[v] for m in more] + [inv.reshape(-1, 3).astype(np.uint32)]


def material(body, up):
    t = up + "textures/T_Human_%s_" % body
    return {"materials": [{"name": "M_Human_%s_Body" % body, "doubleSided": True,
                           "pbrMetallicRoughness": {"baseColorTexture": {"index": 0}, "metallicFactor": 0.0,
                                                    "roughnessFactor": 0.88},
                           "normalTexture": {"index": 1}}],
            "textures": [{"source": 0, "sampler": 0}, {"source": 1, "sampler": 0}],
            "samplers": [{"magFilter": 9729, "minFilter": 9987, "wrapS": 10497, "wrapT": 10497}],
            "images": [{"name": "T_Human_%s_body" % body, "mimeType": "image/jpeg", "uri": t + "body.jpg"},
                       {"name": "T_Human_%s_normal" % body, "mimeType": "image/jpeg", "uri": t + "normal.jpg"}]}


def build(name):
    p = PEOPLE[name]
    k, body = p["scale"], p["body"]
    goal = targets(p)
    rs.target = lambda n: goal.get(n)
    jo, bo = rs.load(BASE)
    G, rg, par, joints, names = rs.build_pose(jo)
    V, N, T, UV, images = sculpt(os.path.join(RAW, name + ".glb"), p["height"], k, p["tris"], goal)
    W = weigh(V, T, G, names, joints, p["cloth"], p.get("cape", False))
    dom = np.array([names[i] for i in joints])[np.argmax(W, 1)]

    j = json.loads(json.dumps(jo))
    delta = {}
    for i in joints:
        n = j["nodes"][i]
        if i in par and par[i] in G and names[i] != "Root":
            t = (np.linalg.inv(G[par[i]]) @ np.r_[G[i][:3, 3], 1])[:3]
            delta[i] = t - np.array(n.get("translation", [0, 0, 0]))
            n["translation"] = (t * k).tolist()
        elif "translation" in n:
            n["translation"] = (np.array(n["translation"]) * k).tolist()
    # no swinging strips on these bodies: the skirt bones go
    kept = [i for i in joints if not names[i].startswith("skirt_")]
    pick = [joints.index(i) for i in kept]
    W = W[:, pick]
    Jw, Ww = rs.top4(W)
    o = rs.Out()
    anims = []
    for an in jo["animations"]:
        if an["name"].startswith(DROP_CLIPS) and not p.get("player"):
            continue
        samplers, chans = [], []
        for c in an["channels"]:
            node = c["target"]["node"]
            if node in joints and node not in kept:
                continue
            s = an["samplers"][c["sampler"]]
            inp = rs.acc(jo, bo, s["input"]).astype(np.float32)
            val = rs.acc(jo, bo, s["output"]).astype(np.float32)
            if c["target"]["path"] == "translation":
                val = ((val + delta.get(node, np.zeros(3))) * k).astype(np.float32)
            typ = {"translation": "VEC3", "scale": "VEC3", "rotation": "VEC4"}[c["target"]["path"]]
            samplers.append({"input": o.add(inp.reshape(-1), "SCALAR", minmax=True), "output": o.add(val, typ),
                             "interpolation": s.get("interpolation", "LINEAR")})
            chans.append({"sampler": len(samplers) - 1, "target": dict(c["target"])})
        anims.append({"name": an["name"], "samplers": samplers, "channels": chans})
    ibm = []
    for i in kept:
        M = G[i].copy()
        M[:3, 3] *= k
        ibm.append(np.linalg.inv(M).T.reshape(-1))
    ibm_acc = o.add(np.stack(ibm).astype(np.float32), "MAT4")
    sV, sN, sUV, sJ, sW, sT = split(V, N, T, UV, Jw, Ww)
    attrs = {"POSITION": o.add((sV * k).astype(np.float32), "VEC3", 34962, minmax=True),
             "NORMAL": o.add(sN.astype(np.float32), "VEC3", 34962), "TEXCOORD_0": o.add(sUV, "VEC2", 34962),
             "JOINTS_0": o.add(sJ, "VEC4", 34962), "WEIGHTS_0": o.add(sW, "VEC4", 34962)}
    ind = o.add(sT.reshape(-1), "SCALAR", 34963)
    arm = [i for i, n in enumerate(j["nodes"]) if n.get("name") == "Human.rig"][0]
    nodes, remap = [], {}
    for i, n in enumerate(j["nodes"]):
        if i in kept or i == arm:
            remap[i] = len(nodes)
            nodes.append(n)
    for n in nodes:
        if "children" in n:
            n["children"] = [remap[c] for c in n["children"] if c in remap]
            if not n["children"]:
                del n["children"]
    nodes.append({"name": "Body", "mesh": 0, "skin": 0})
    nodes[remap[arm]].setdefault("children", []).append(len(nodes) - 1)
    for an in anims:
        for c in an["channels"]:
            c["target"]["node"] = remap[c["target"]["node"]]
    gltf = {"scene": 0, "scenes": [{"name": "Scene", "nodes": [remap[arm]]}], "nodes": nodes,
            "skins": [{"name": "Human.rig", "joints": [remap[i] for i in kept], "inverseBindMatrices": ibm_acc}],
            "animations": anims,
            "meshes": [{"name": "Body", "primitives": [{"attributes": attrs, "indices": ind, "material": 0}]}]}
    gltf.update(material(body, ""))
    write(gltf, o, os.path.join(OUT, "SK_Human_%s.gltf" % body))

    # severed parts: the region's own triangles, stood in the skeleton's rest pose
    S = np.stack([rg(i) @ np.linalg.inv(G[i]) for i in kept])
    # rest offsets moved with the joints: rebuild the rest chain with the new translations
    rest = {}

    def nr(i):
        if i not in rest:
            M = rs.local(j["nodes"][i])
            rest[i] = (nr(par[i]) if i in par else np.eye(4)) @ M
        return rest[i]
    S = np.stack([nr(i) @ ibm[q].reshape(4, 4).T for q, i in enumerate(kept)])
    Vh = np.c_[V * k, np.ones(len(V))]
    R = np.einsum("nc,ncij,nj->ni", Ww, S[Jw], Vh)[:, :3]
    Rn = np.einsum("nc,ncij,nj->ni", Ww, S[Jw][..., :3, :3], N)
    Rn /= np.maximum(np.linalg.norm(Rn, axis=1, keepdims=True), 1e-9)
    knames = {names[i]: q for q, i in enumerate(kept)}
    for region, roots in ({} if p.get("player") else REGIONS).items():   # nobody cuts the player up
        under = set()
        for i in kept:
            c = i
            while True:
                if names[c] in roots:
                    under.add(knames[names[i]])
                    break
                if c not in par or par[c] not in kept:
                    break
                c = par[c]
        inside = W[:, sorted(under)].sum(1) > 0.5
        tri = inside[T].all(1)
        if not tri.any():
            continue
        po = rs.Out()
        a, b, u, t = split(R, Rn, T[tri], UV.reshape(-1, 3, 2)[tri].reshape(-1, 2))
        at = {"POSITION": po.add(a.astype(np.float32), "VEC3", 34962, minmax=True),
              "NORMAL": po.add(b.astype(np.float32), "VEC3", 34962), "TEXCOORD_0": po.add(u, "VEC2", 34962)}
        pi = po.add(t.reshape(-1), "SCALAR", 34963)
        part = {"scene": 0, "scenes": [{"nodes": [0]}], "nodes": [{"name": "SM_Part_%s_%s" % (body, region), "mesh": 0}],
                "meshes": [{"name": "Part", "primitives": [{"attributes": at, "indices": pi, "material": 0}]}]}
        part.update(material(body, "../"))
        write(part, po, os.path.join(OUT, "parts", "SM_Part_%s_%s.gltf" % (body, region)))
    tex = os.path.join(OUT, "textures", "T_Human_%s_" % body)
    images["basecolor"].scale(2048, 2048)
    warm(images["basecolor"])
    save_image(images["basecolor"], tex + "body.jpg", 2048)
    save_image(images["normal"], tex + "normal.jpg", 1024 if p["tris"] < 20000 else 2048, 95)
    print("PEOPLE", name, body, len(V), "verts", len(T), "tris", dict(zip(*np.unique(dom, return_counts=True))))


if __name__ == "__main__":
    args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    for who in args or PEOPLE:
        build(who)
