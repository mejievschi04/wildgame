"""Puts the hero's arms generated in Tripo on the first-person arm skeleton.

  blender -b --factory-startup -P tools/blender/rig_fp_arm.py -- [arm ...]

Reads  art_source/tripo/<arm>.glb (a straight right arm, fingers up, spread; git-ignored) and SM_FP_Hand_R.gltf
(gen_fp_hand.py), whose skeleton, rest pose (the grip) and finger poses are kept as they are: every hold, the arm's IK
and the finger adjustments go on working.
Writes assets/models/humans/SM_FP_Arm_<Name>.gltf/.bin and textures/T_FP_Arm_<Name>_{color,normal,rough}.jpg.

The joints are read off the sculpt's front view; each bone of the skeleton is laid on them (its length stretched to the
sculpt's in the bind matrix), so nothing is baked: the hand can open again to the pose it was made in.
"""
import json
import math
import os
import sys

import bpy
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import rig_sapiens as rs  # noqa: E402
import rig_tripo_people as tp  # noqa: E402

BASE = os.path.join(tp.OUT, "SM_FP_Hand_R.gltf")
FINGERS = ("index", "middle", "ring", "pinky", "thumb")
# Joints on the front view (x to the little finger's side, y up; the sculpt 1 high): knuckle, middle, end joint, tip.
ARMS = {
    "arm": dict(name="Hero", wrist=(.028, .582), elbow=(.030, .200),
                index=((-.029, .766), (-.052, .867), (-.066, .919), (-.073, .960)),
                middle=((.024, .771), (.024, .880), (.026, .945), (.027, .990)),
                ring=((.071, .758), (.091, .850), (.106, .910), (.115, .954)),
                pinky=((.117, .736), (.140, .801), (.163, .837), (.178, .872)),
                thumb=((-.052, .629), (-.107, .674), (-.146, .728), (-.180, .762))),
}
# the armours' arms are the same hand with a bracer: made by editing the first picture, so the joints are where they were
ARMS["arm_hide"] = dict(ARMS["arm"], name="HeroHide", wrist=(.028, .600), cuff=.012, thick=.05)
ARMS["arm_bone"] = dict(ARMS["arm"], name="HeroBone", wrist=(.028, .600), cuff=.012, thick=.0)
FIST = 0.62      # how far past the grip the fingers close in a fist (all the way they came out through the hand)
# The old hand had a long palm and short fingers: nearer the sculpt's proportions, not all the way, or the fingers
# would no longer close on the hafts. Bone: its distance from the one before it, times this.
LONGER = {"_01_r": 0.95, "_02_r": 1.2, "_03_r": 1.1}
# Round a haft (the Y axis, 19 mm) the thumb went into the wood and out between the fingers: now it passes in front and
# lies on the fingertips. Its middle joint, end joint and tip (glTF axes, metres), started from the half-open pose.
THUMB = ((.018, .006, .038), (-.013, .015, .035), (-.036, .003, .022))
HAFT = 0.0175                    # HandModels.HAND_HOLE_R: the wood the grip closes on
FLESH = (0.0105, 0.0095, 0.0085)  # half a finger's thickness, knuckle to tip
CLOSE = (1.0, 1.0, 1.15)
LEAST = (18, 36, 14)              # of 60 steps: no joint stays straight, wherever the wood is first felt
HAND = 0.2       # wrist to the middle fingertip, metres


def unit(v):
    return v / np.linalg.norm(v)


def turn(a, b):
    """The smallest rotation taking a to b."""
    a, b = unit(a), unit(b)
    v, c = np.cross(a, b), float(a @ b)
    K = np.array([[0, -v[2], v[1]], [v[2], 0, -v[0]], [-v[1], v[0], 0]])
    return np.eye(3) + K + K @ K / (1 + c)


def quat(m):
    from mathutils import Matrix
    q = Matrix(m.tolist()).to_quaternion()
    return np.array([q.x, q.y, q.z, q.w])


def slerp(a, b, w):
    b = b * np.sign(a @ b)
    q = a + (b - a) * w
    t = math.acos(min(1.0, float(a @ b)))
    if t > 1e-4:
        q = (a * math.sin((1 - w) * t) + b * math.sin(w * t)) / math.sin(t)
    return unit(q)


def crisp(im, by=1.1, r=9):
    """The lines of the skin brought out: under the game's sun the generated colour looked like plastic."""
    w, h = im.size
    px = np.empty(w * h * 4, np.float32)
    im.pixels.foreach_get(px)
    px = px.reshape(h, w, 4)
    for size, k in ((r, by), (r * 4, by * 0.35)):
        soft = px[..., :3].mean(2)
        flat = soft
        for axis in (0, 1):
            for _ in range(2):
                c = np.cumsum(np.concatenate([np.take(flat, range(-size, 0), axis), flat,
                                              np.take(flat, range(size + 1), axis)], axis), axis)
                n = flat.shape[axis]
                flat = (np.take(c, range(2 * size, 2 * size + n), axis) - np.take(c, range(0, n), axis)) / (2 * size)
        d = np.clip((soft - flat) * k, -.16, .08)
        px[..., :3] = np.clip(px[..., :3] * (1 + d / np.maximum(soft, .05))[..., None], 0, 1)
    im.pixels.foreach_set(px.ravel())
    im.update()


def sculpt(path, tris):
    """Welded and thinned (the hand keeps more); glTF axes, 1 high."""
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
    g = o.vertex_groups.new(name="thin")
    for v in me.vertices:
        g.add([v.index], 1.0 if v.co.z < 0.5 else 0.25, "REPLACE")
    m = o.modifiers.new("d", "DECIMATE")
    m.ratio = min(1.0, tris / sum(len(f.vertices) - 2 for f in me.polygons))
    m.vertex_group = "thin"
    m.use_collapse_triangulate = True
    bpy.ops.object.modifier_apply(modifier="d")
    me = o.data
    me.polygons.foreach_set("use_smooth", [True] * len(me.polygons))
    me.update()
    me.calc_loop_triangles()
    nv, nt = len(me.vertices), len(me.loop_triangles)
    V, N = np.empty(nv * 3), np.empty(nv * 3)
    me.vertices.foreach_get("co", V)
    me.vertex_normals.foreach_get("vector", N)
    T, L = np.empty(nt * 3, np.int32), np.empty(nt * 3, np.int32)
    me.loop_triangles.foreach_get("vertices", T)
    me.loop_triangles.foreach_get("loops", L)
    UV = np.empty(len(me.loops) * 2)
    me.uv_layers[0].data.foreach_get("uv", UV)
    UV = UV.reshape(-1, 2)[L]
    UV[:, 1] = 1 - UV[:, 1]
    ax = lambda A: np.c_[A.reshape(-1, 3)[:, 0], A.reshape(-1, 3)[:, 2], -A.reshape(-1, 3)[:, 1]]
    V = ax(V)
    V[:, 1] -= V[:, 1].min()
    return V, ax(N), T.reshape(-1, 3), UV


def middle(V, p, r=0.014):
    """The joint in depth: halfway through the flesh at that place of the front view."""
    near = V[np.hypot(V[:, 0] - p[0], V[:, 1] - p[1]) < r]
    return np.array([p[0], p[1], (near[:, 2].min() + near[:, 2].max()) / 2])


def build(key):
    a = ARMS[key]
    j, b = rs.load(BASE)
    names = [n.get("name") for n in j["nodes"]]
    par = {c: i for i, n in enumerate(j["nodes"]) for c in n.get("children", [])}
    joints = j["skins"][0]["joints"]
    idx = {names[i]: i for i in joints}
    longer = {n: LONGER[n[-5:]] for n in idx if n[:-5] in FINGERS[:4]}
    for n, f in longer.items():
        j["nodes"][idx[n]]["translation"] = [x * f for x in j["nodes"][idx[n]]["translation"]]
    openq = {}
    clip = {n["name"]: n for n in j["animations"]}
    key_of = lambda c: names[c["target"]["node"]]
    for c in clip["Open"]["channels"]:
        if c["target"]["path"] == "rotation":
            openq[key_of(c)] = rs.acc(j, b, clip["Open"]["samplers"][c["sampler"]]["output"])[0]

    def world(over):
        out = {}

        def at(i):
            if i not in out:
                n = dict(j["nodes"][i])
                if names[i] in over:
                    n["rotation"] = over[names[i]]
                out[i] = (at(par[i]) if i in par else np.eye(4)) @ rs.local(n)
            return out[i]
        return {n: at(i) for n, i in idx.items()}

    pose_of = lambda name: {key_of(c): rs.acc(j, b, clip[name]["samplers"][c["sampler"]]["output"])[0]
                            for c in clip[name]["channels"] if c["target"]["path"] == "rotation"}
    held = {n: q for n, q in pose_of("Partial").items() if n.startswith("thumb")}
    # each finger closed on the haft from the open hand, joint by joint, until its flesh touches the wood
    fist = pose_of("Fist")
    for f in FINGERS[:4]:
        for q in range(3):
            n = "%s_0%d_r" % (f, q + 1)
            held.update({"%s_0%d_r" % (f, x + 1): openq["%s_0%d_r" % (f, x + 1)] for x in range(q, 3)})
            for step in range(LEAST[q], 61):
                held[n] = slerp(openq[n], fist[n], step / 60 * CLOSE[q])
                now = world(held)
                a0 = now[n][:3, 3]
                a1 = now["%s_0%d_r" % (f, q + 2)][:3, 3] if q < 2 else a0 + now[n][:3, 1] * 0.02
                seg_ = a0 + (a1 - a0) * np.linspace(.6, 1, 5)[:, None]
                if np.hypot(seg_[:, 0], seg_[:, 2]).min() < HAFT + FLESH[q]:
                    break
            print("CLOSE", n, step, np.hypot(seg_[:, 0], seg_[:, 2]).round(3)[[0, -1]])
    for q, goal in enumerate(THUMB):
        n = "thumb_0%d_r" % (q + 1)
        now = world(held)
        up = now[names[par[idx[n]]]][:3, :3]
        up = up / np.linalg.norm(up, axis=0)
        m = now[n][:3, :3] / np.linalg.norm(now[n][:3, :3], axis=0)
        held[n] = quat(up.T @ turn(m[:, 1], np.array(goal) - now[n][:3, 3]) @ m)
    for n, q in held.items():
        j["nodes"][idx[n]]["rotation"] = [float(x) for x in q]
    rest = world({})
    opened = world({n: q for n, q in openq.items() if n[:-5] in FINGERS})

    V, N, T, UV = sculpt(os.path.join(tp.RAW, key + ".glb"), 16000)
    P = {"hand_r": middle(V, a["wrist"], .02), "lowerarm_r": middle(V, a["elbow"], .02)}
    tips = {}
    for f in FINGERS:
        for q in range(3):
            P["%s_0%d_r" % (f, q + 1)] = middle(V, a[f][q])
        tips[f] = middle(V, a[f][3])
    k = HAND / np.linalg.norm(tips["middle"] - P["hand_r"])
    V *= k
    for d in (P, tips):
        for n in d:
            d[n] = d[n] * k

    # the generated forearm is short and thin: drawn out to the skeleton's, the wrist and its straps left alone
    w, e = P["hand_r"].copy(), P["lowerarm_r"].copy()
    want = np.linalg.norm(rest["lowerarm_r"][:3, 3] - rest["hand_r"][:3, 3])
    have = np.linalg.norm(w - e)
    keep = 0.045
    more = (want - keep) / (have - keep)

    # and past the elbow, where the sculpt stops short, up to the shoulder: a long thrust showed the stump
    upper = np.linalg.norm(rest["upperarm_r"][:3, 3] - rest["lowerarm_r"][:3, 3])
    beyond = upper / (w[1] - V[:, 1].min() - have)

    def stretch(X):
        d = w[1] - X[:, 1]
        far = np.maximum(d - keep, 0.0)
        t = tp.ramp(d, keep, have)
        out = X.copy()
        out[:, 1] -= far * (more - 1) + np.maximum(d - have, 0.0) * (beyond - more)
        c = w + (e - w) * np.clip(d / have, 0, 1.4)[:, None]
        out[:, 0] = c[:, 0] + (X[:, 0] - c[:, 0]) * (1 + a.get("thick", 0.16) * t)
        out[:, 2] = c[:, 2] + (X[:, 2] - c[:, 2]) * (1 + a.get("thick", 0.16) * t)
        return out
    V = stretch(V)
    P["lowerarm_r"] = stretch(e[None])[0]
    down = unit(P["lowerarm_r"] - w)
    P["upperarm_r"] = P["lowerarm_r"] + down * np.linalg.norm(rest["upperarm_r"][:3, 3] - rest["lowerarm_r"][:3, 3])

    # the open hand of the skeleton laid on the sculpt's: turn (and only turn) from wrist and knuckles
    ks = ["%s_01_r" % f for f in FINGERS[:4]]
    A0 = np.stack([opened[n][:3, 3] - opened["hand_r"][:3, 3] for n in ks])
    A1 = np.stack([P[n] - w for n in ks])
    u, s, vt = np.linalg.svd(A0.T @ A1)
    A = vt.T @ np.diag([1, 1, np.sign(np.linalg.det(vt.T @ u.T))]) @ u.T
    grow = np.linalg.norm(A1) / np.linalg.norm(A0)
    for f in FINGERS[:4]:
        n = "palm_%s_r" % f
        P[n] = w + A @ (opened[n][:3, 3] - opened["hand_r"][:3, 3]) * grow

    nxt = {"upperarm_r": "lowerarm_r", "lowerarm_r": "hand_r", "hand_r": "palm_middle_r"}
    for f in FINGERS:
        if f != "thumb":
            nxt["palm_%s_r" % f] = f + "_01_r"
        nxt[f + "_01_r"], nxt[f + "_02_r"] = f + "_02_r", f + "_03_r"
    ibm, seg = {}, {}
    for n in idx:
        o = opened[n]
        if n in nxt:
            d0, d1 = opened[nxt[n]][:3, 3] - o[:3, 3], P[nxt[n]] - P[n]
            if n == "hand_r":
                d0, d1 = opened["middle_01_r"][:3, 3] - o[:3, 3], P["middle_01_r"] - P[n]
            size = np.linalg.norm(d0) / np.linalg.norm(d1)
            end = P[nxt[n]] if n != "hand_r" else P["middle_01_r"] * .5 + P[n] * .5
        else:
            d0, d1, size, end = o[:3, 1], tips[n[:-5]] - P[n], None, tips[n[:-5]]
        R = o[:3, :3] / np.linalg.norm(o[:3, :3], axis=0)
        F = turn(A @ d0, d1) @ A @ R
        M = np.eye(4)
        M[:3, :3], M[:3, 3] = F, P[n]
        if size is None:
            size = last       # the end joint as the one before it
        last = size
        D = np.eye(4)
        D[1, 1] = size        # the bones run along their Y
        ibm[n] = D @ np.linalg.inv(M)
        seg[n] = (P[n], end)
        print("BONE %-14s stretch %.2f" % (n, size))

    tp.VOX = 0.0032
    body, lo = tp.solid(V, T)
    order = [names[i] for i in joints]
    D = tp.through(body, lo, [seg[n] for n in order], V)
    W = 1.0 / (D + 0.0025) ** 5
    for i, n in enumerate(order):
        if n == "hand_r":
            W[:, i] *= 0.4
    W /= W.sum(1, keepdims=True)
    E = np.concatenate([T[:, [0, 1]], T[:, [1, 2]], T[:, [2, 0]]])
    E = np.concatenate([E, E[:, ::-1]])
    deg = np.maximum(np.bincount(E[:, 0], minlength=len(V)), 1)[:, None]
    for _ in range(5):
        acc = np.zeros_like(W)
        np.add.at(acc, E[:, 0], W[E[:, 1]])
        W = 0.5 * W + 0.5 * acc / deg
    # the straps on the wrist go with the forearm
    fore = tp.ramp(w[1] + a.get("cuff", 0.004) - V[:, 1], 0.0, 0.012)
    arm = np.isin(order, ["lowerarm_r", "upperarm_r"])
    W[:, ~arm] *= (1 - fore)[:, None]
    W[:, order.index("lowerarm_r")] += 1e-6
    W /= W.sum(1, keepdims=True)
    J, Wt = rs.top4(W)

    o = rs.Out()
    sV, sN, sUV, sJ, sW, sT = tp.split(V, N, T, UV, J, Wt)
    at = {"POSITION": o.add(sV.astype(np.float32), "VEC3", 34962, minmax=True),
          "NORMAL": o.add(sN.astype(np.float32), "VEC3", 34962), "TEXCOORD_0": o.add(sUV, "VEC2", 34962),
          "JOINTS_0": o.add(sJ, "VEC4", 34962), "WEIGHTS_0": o.add(sW, "VEC4", 34962)}
    ind = o.add(sT.reshape(-1), "SCALAR", 34963)
    ib = o.add(np.stack([ibm[n].T.reshape(-1) for n in order]).astype(np.float32), "MAT4")
    grip = {key_of(c): rs.acc(j, b, clip["Grip"]["samplers"][c["sampler"]]["output"]) for c in clip["Grip"]["channels"]
            if c["target"]["path"] == "rotation"}
    anims = []
    for an in j["animations"]:
        smp, ch = [], []
        for c in an["channels"]:
            sm = an["samplers"][c["sampler"]]
            val = rs.acc(j, b, sm["output"]).astype(np.float32)
            n = key_of(c)
            if c["target"]["path"] == "translation":
                val = val * longer.get(n, 1.0)
            elif an["name"] == "Grip" and n in held and c["target"]["path"] == "rotation":
                val = np.repeat(held[n][None], len(val), 0)
            if an["name"] == "Fist" and c["target"]["path"] == "rotation" and n[:-5] in FINGERS[:4]:
                g = grip[n]
                val = val * np.sign((val * g).sum(1, keepdims=True))
                val = g + (val - g) * FIST
                val = (val / np.linalg.norm(val, axis=1, keepdims=True)).astype(np.float32)
            smp.append({"input": o.add(rs.acc(j, b, sm["input"]).astype(np.float32).reshape(-1), "SCALAR", minmax=True),
                        "output": o.add(val.astype(np.float32), {"translation": "VEC3", "scale": "VEC3", "rotation": "VEC4"}[c["target"]["path"]]),
                        "interpolation": sm.get("interpolation", "LINEAR")})
            ch.append({"sampler": len(smp) - 1, "target": dict(c["target"])})
        anims.append({"name": an["name"], "samplers": smp, "channels": ch})
    # the skeleton's nodes come first in the file, then the skin, the old sleeves (not kept) and the root
    skin = names.index("SM_FP_Hand_R")
    root = names.index("FP_Arm_R")
    nodes = json.loads(json.dumps(j["nodes"][:skin + 1]))
    nodes[skin] = {"name": "SM_FP_Hand_R", "mesh": 0, "skin": 0}
    r = json.loads(json.dumps(j["nodes"][root]))
    r["children"] = [skin, idx["upperarm_r"]]
    nodes.append(r)
    t = "textures/T_FP_Arm_%s_" % a["name"]
    tex = lambda q: {"index": q}
    g = {"scene": 0, "scenes": [{"name": "Scene", "nodes": [len(nodes) - 1]}], "nodes": nodes,
         "skins": [{"name": "FP_Arm_R", "joints": joints, "inverseBindMatrices": ib}], "animations": anims,
         "meshes": [{"name": "SM_FP_Arm_" + a["name"], "primitives": [{"attributes": at, "indices": ind, "material": 0}]}],
         "materials": [{"name": "M_FP_Arm_%s_Skin" % a["name"], "normalTexture": dict(tex(1), scale=1.5), "pbrMetallicRoughness": {
             "baseColorTexture": tex(0), "metallicFactor": 0.0, "metallicRoughnessTexture": tex(2)}}],
         "textures": [{"source": q, "sampler": 0} for q in range(3)],
         "samplers": [{"magFilter": 9729, "minFilter": 9987, "wrapS": 10497, "wrapT": 10497}],
         "images": [{"name": "T_FP_Arm_%s_%s" % (a["name"], q), "mimeType": "image/jpeg", "uri": t + q + ".jpg"}
                    for q in ("color", "normal", "rough")]}
    tp.write(g, o, os.path.join(tp.OUT, "SM_FP_Arm_%s.gltf" % a["name"]))
    for im in list(bpy.data.images):
        for tag, q, size in (("basecolor", "color", 2048), ("normal", "normal", 2048), ("rm", "rough", 1024)):
            if im.name.rsplit(".", 1)[0].endswith("_" + tag):
                if q == "color":
                    im.scale(2048, 2048)
                    tp.warm(im)
                    crisp(im)
                tp.save_image(im, os.path.join(tp.OUT, t + q + ".jpg"), size, 94)
    print("ARM", a["name"], len(sV), "verts", len(sT), "tris")


if __name__ == "__main__":
    args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    for one in args or ARMS:
        build(one)
