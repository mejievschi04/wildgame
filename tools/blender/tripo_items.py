"""Things generated in Tripo, thinned, stood at their real size and written for the game.

  blender -b --factory-startup -P tools/blender/tripo_items.py -- [item | set ...]

Three kinds:
  ITEMS  one thing in one export, lying on the ground (origin under its middle);
  TOOLS  held in the hand: the handle along +Y, the fist round the origin (or HAND above it), the working edge toward
         -X like every other tool of the game (the sickle's hook toward +X, the shovel's blade across Z);
  SETS   four things in one export (one Tripo price): cut apart, they share one texture.

Reads  art_source/tripo/item_<id>.glb (raw exports, git-ignored).
Writes assets/models/items/SM_Item_<id>.gltf/.bin and textures/T_Item_<id>_{color,normal,rm}.jpg.
"""
import json
import os
import sys

import bmesh
import bpy
import numpy as np
from mathutils.kdtree import KDTree

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import rig_sapiens as rs  # noqa: E402
import rig_tripo_people as tp  # noqa: E402

OUT = os.path.join(tp.ROOT, "assets", "models", "items")
# item: (longest side in metres, triangles, roughness)
ITEMS = {"hide_armor": (0.50, 5000, 0.85), "bone_armor": (0.66, 6000, 0.7), "fur_cloak": (0.56, 5000, 0.95)}
# tool: height (m), where the fist sits (share of the height), model Y of that point, turn round the handle (degrees),
# triangles, colour factor
METAL = (0.86, 0.74, 0.66)
TOOLS = {
    "copper_axe": (0.70, 0.27, 0.0, 0, 6000, METAL),
    "copper_pick": (0.74, 0.27, 0.0, 0, 6000, METAL),
    "stone_pick": (0.74, 0.27, 0.0, 0, 6000, (1, 1, 1)),
    "copper_knife": (0.27, 0.20, 0.0, 0, 4500, METAL),
    "flint_knife": (0.25, 0.20, 0.0, 0, 4500, (1, 1, 1)),
    "bone_knife": (0.25, 0.21, 0.02, 0, 4500, (1, 1, 1)),
    "sickle": (0.44, 0.17, 0.0, 0, 6000, (1, 1, 1)),
    "shovel": (1.05, 0.34, 0.0, 90, 6000, (1, 1, 1)),
    "torch": (0.62, 0.17, 0.0, 0, 5000, (1, 1, 1)),
}
# the copper spear is the flint one with another head: the cut in the shaft (model Y), the head's height
SPEAR = {"copper_spear": ("spearhead", 0.62, 0.58, METAL)}
# set: {thing: (where it is in the sheet: left/right, top/bottom; longest side m; triangles; lay = 1 flat, its thinnest way up,
# 2 standing on its thick end, as it is held)}
SETS = {
    "stones": {"stone": ("LT", 0.17, 900, 0), "flint": ("RT", 0.13, 1400, 0), "clay": ("LB", 0.19, 1000, 0),
               "bone": ("RB", 0.33, 1500, 0)},
    "meat": {"meat_raw": ("LT", 0.24, 1400, 0), "meat_cooked": ("RT", 0.23, 1400, 0), "meat_dried": ("LB", 0.20, 1800, 0),
             "fish_cooked": ("RB", 0.38, 1500, 0)},
    "plants": {"berries": ("LT", 0.13, 2000, 0), "mushroom": ("RT", 0.11, 1000, 0), "hazelnuts": ("LB", 0.12, 2000, 0),
               "wild_carrot": ("RB", 0.30, 1300, 1)},
    "cloth": {"bandage": ("LT", 0.13, 3000, 1), "rope": ("RT", 0.21, 5000, 1), "poultice": ("LB", 0.14, 2000, 1),
              "pouch": ("RB", 0.17, 1400, 0)},
    "pots": {"clay_pot": ("LT", 0.23, 1800, 0), "stew": ("RT", 0.23, 2200, 0), "waterskin_raw": ("LB", 0.33, 1800, 0),
             "flatbread": ("RB", 0.20, 900, 0)},
    "ores": {"copper": ("LT", 0.17, 1200, 0), "copper_ingot": ("RT", 0.17, 700, 0), "coal": ("LB", 0.16, 900, 0),
             "gold": ("RB", 0.15, 1400, 0)},
    "hides": {"hide": ("LT", 0.42, 2000, 0), "leather": ("RT", 0.36, 1500, 1), "wood": ("LB", 0.42, 1500, 0),
              "bone_needle": ("RB", 0.17, 1600, 2)},
    "herbs": {"amulet": ("LT", 0.22, 2600, 1), "herb": ("RT", 0.30, 3000, 1), "grain": ("LB", 0.34, 3000, 1),
              "fiber": ("RB", 0.34, 3000, 1)},
    "straps": {"leather_strips": ("LT", 0.20, 5000, 1), "sinew": ("RT", 0.18, 3000, 1), "splint": ("LB", 0.36, 2000, 1),
               "meat_skewer": ("RB", 0.32, 2000, 1)},
    "crystals": {"diamond": ("LT", 0.11, 1200, 0), "calcite": ("RT", 0.14, 1200, 0), "ochre": ("LB", 0.15, 1200, 0),
                 "silver": ("RB", 0.15, 1400, 0)},
    "odds": {"reeds": ("LT", 0.55, 3500, 1), "meat_spoiled": ("RT", 0.24, 1400, 0), "charcoal": ("LB", 0.20, 1600, 0),
             "nut_cake": ("RB", 0.15, 1200, 0)},
}
UPRIGHT = ("meat", "plants", "cloth", "herbs", "straps")      # the sheet stands; the others lie on the ground
# the same shape in another colour: thing: (whose shape, colour factor, scale)
VARIANTS = {
    "mushroom_cooked": ("mushroom", (0.50, 0.40, 0.33), 0.92), "nuts_roasted": ("hazelnuts", (0.55, 0.42, 0.32), 1.0),
    "carrot_roasted": ("wild_carrot", (0.62, 0.42, 0.26), 0.92), "porridge": ("stew", (1.0, 0.95, 0.80), 1.0),
    "bone_broth": ("stew", (0.95, 0.88, 0.70), 1.0), "fish_stew": ("stew", (0.85, 0.92, 0.95), 1.0),
    "root_soup": ("stew", (1.0, 0.80, 0.60), 1.0), "herbal_tonic": ("clay_pot", (0.75, 0.90, 0.70), 0.62),
    "stitched_bandage": ("bandage", (1.0, 0.86, 0.76), 1.15), "sinew_cord": ("sinew", (0.85, 0.72, 0.55), 1.1),
    "seeds_grain": ("pouch", (1.0, 0.95, 0.80), 1.0), "seeds_flax": ("pouch", (0.80, 0.86, 1.0), 1.0),
    "seeds_carrot": ("pouch", (1.0, 0.76, 0.60), 1.0), "trail_mix": ("pouch", (0.80, 0.95, 0.70), 0.9),
    "waterskin_empty": ("waterskin_raw", (1.0, 0.92, 0.82), 0.9), "waterskin_boiled": ("waterskin_raw", (0.82, 0.76, 0.72), 1.0),
    "soil": ("clay", (0.55, 0.50, 0.46), 1.0), "reed_bundle": ("reeds", (0.95, 0.85, 0.60), 1.1),
    "hunter_ration": ("meat_dried", (0.90, 0.80, 0.62), 1.25), "fish_skewer": ("meat_skewer", (1.15, 1.05, 0.80), 1.0),
}


def load(raw):
    """The export as one welded mesh in Blender."""
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=os.path.join(tp.RAW, "item_%s.glb" % raw))
    o = [x for x in bpy.context.scene.objects if x.type == "MESH"][0]
    bpy.context.view_layer.objects.active = o
    o.select_set(True)
    bpy.ops.object.parent_clear(type="CLEAR_KEEP_TRANSFORM")
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    if o.data.has_custom_normals:
        bpy.ops.mesh.customdata_custom_splitnormals_clear()
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.mesh.remove_doubles(threshold=1e-5)
    bpy.ops.object.mode_set(mode="OBJECT")
    return o


def thin(o, tris):
    """Decimated; returns positions, normals, triangles, uv of every corner, in the game's axes (Y up)."""
    bpy.context.view_layer.objects.active = o
    m = o.modifiers.new("d", "DECIMATE")
    m.ratio = min(1.0, tris / sum(len(f.vertices) - 2 for f in o.data.polygons))
    m.use_collapse_triangulate = True
    bpy.ops.object.modifier_apply(modifier="d")
    me = o.data
    me.polygons.foreach_set("use_smooth", [True] * len(me.polygons))
    me.update()
    me.calc_loop_triangles()
    V = np.empty(len(me.vertices) * 3)
    me.vertices.foreach_get("co", V)
    N = np.empty(len(V))
    me.vertex_normals.foreach_get("vector", N)
    T = np.empty(len(me.loop_triangles) * 3, np.int32)
    me.loop_triangles.foreach_get("vertices", T)
    L = np.empty(len(T), np.int32)
    me.loop_triangles.foreach_get("loops", L)
    UV = np.empty(len(me.loops) * 2)
    me.uv_layers[0].data.foreach_get("uv", UV)
    UV = UV.reshape(-1, 2)[L]
    UV[:, 1] = 1 - UV[:, 1]
    V, N = V.reshape(-1, 3), N.reshape(-1, 3)
    return np.c_[V[:, 0], V[:, 2], -V[:, 1]], np.c_[N[:, 0], N[:, 2], -N[:, 1]], T.reshape(-1, 3), UV


def material(name, tex, rough, rm, tint):
    g = json.loads(json.dumps(tp.material("x", "")))
    g["materials"][0].update(name="M_Item_" + name)
    pbr = g["materials"][0]["pbrMetallicRoughness"]
    pbr["roughnessFactor"] = rough
    if tuple(tint) != (1, 1, 1):
        pbr["baseColorFactor"] = [min(1.0, c) for c in tint] + [1.0]
    kinds = ["color", "normal"]
    if rm:
        pbr.update(metallicFactor=1.0, roughnessFactor=1.0, metallicRoughnessTexture={"index": 2})
        g["textures"].append({"source": 2, "sampler": 0})
        g["images"].append({"mimeType": "image/jpeg"})
        kinds.append("rm")
    for i, kind in enumerate(kinds):
        g["images"][i].update(name="T_Item_%s_%s" % (tex, kind), uri="textures/T_Item_%s_%s.jpg" % (tex, kind))
    return g


def put(name, parts):
    """parts: [(V, N, T, UV, material gltf)]; more than one = one surface each."""
    buf, prims = rs.Out(), []
    g = {"scene": 0, "scenes": [{"nodes": [0]}], "nodes": [{"name": "SM_Item_" + name, "mesh": 0}],
         "materials": [], "textures": [], "images": [], "samplers": parts[0][4]["samplers"]}
    for V, N, T, UV, mat in parts:
        a, b, u, t = tp.split(V, N, T, UV)
        prims.append({"attributes": {"POSITION": buf.add(a.astype(np.float32), "VEC3", 34962, minmax=True),
                                     "NORMAL": buf.add(b.astype(np.float32), "VEC3", 34962),
                                     "TEXCOORD_0": buf.add(u, "VEC2", 34962)},
                      "indices": buf.add(t.reshape(-1), "SCALAR", 34963), "material": len(g["materials"])})
        base = len(g["textures"])
        text = json.dumps(mat["materials"][0])
        m = json.loads(text)
        for slot in (m.get("normalTexture"), m["pbrMetallicRoughness"].get("baseColorTexture"),
                     m["pbrMetallicRoughness"].get("metallicRoughnessTexture")):
            if slot:
                slot["index"] += base
        g["materials"].append(m)
        g["textures"] += [dict(x, source=x["source"] + base) for x in mat["textures"]]
        g["images"] += mat["images"]
    g["meshes"] = [{"name": "SM_Item_" + name, "primitives": prims}]
    tp.write(g, buf, os.path.join(OUT, "SM_Item_%s.gltf" % name))
    V = np.concatenate([p[0] for p in parts])
    print("ITEM", name, V.min(0).round(3), V.max(0).round(3), sum(len(p[2]) for p in parts), "tris")


def textures(tex, size, rm=False):
    for im in list(bpy.data.images):
        for tag, kind in (("basecolor", "color"), ("normal", "normal"), ("rm", "rm")):
            if im.name.rsplit(".", 1)[0].endswith("_" + tag) and (kind != "rm" or rm):
                tp.save_image(im, os.path.join(OUT, "textures", "T_Item_%s_%s.jpg" % (tex, kind)), size)


def ground(V):
    return V - [(V[:, 0].min() + V[:, 0].max()) / 2, V[:, 1].min(), (V[:, 2].min() + V[:, 2].max()) / 2]


def build(name):
    size, tris, rough = ITEMS[name]
    V, N, T, UV = thin(load(name), tris)
    V = ground(V * size / np.ptp(V, axis=0).max())
    put(name, [(V, N, T, UV, material(name, name, rough, False, (1, 1, 1)))])
    textures(name, 1024)


def build_tool(name):
    high, fist, at, turn, tris, tint = TOOLS[name]
    V, N, T, UV = thin(load(name), tris)
    V[:, 1] -= V[:, 1].min()
    V *= high / V[:, 1].max()
    low, top = V[V[:, 1] < high * 0.45], V[V[:, 1] > high * 0.7]
    head = top[np.argmax(abs(top[:, 0] - low[:, 0].mean())), 0] - low[:, 0].mean()
    if name not in ("torch", "shovel") and (head > 0) != (name == "sickle"):
        turn += 180
    c, s = np.cos(np.radians(turn)), np.sin(np.radians(turn))
    R = np.array([[c, 0, s], [0, 1, 0], [-s, 0, c]])
    V, N = V @ R.T, N @ R.T
    y = high * fist
    ring = V[abs(V[:, 1] - y) < 0.04]
    V -= [(ring[:, 0].min() + ring[:, 0].max()) / 2, y - at, (ring[:, 2].min() + ring[:, 2].max()) / 2]
    print("GRIP", name, "thick", np.ptp(ring, axis=0)[[0, 2]].round(3), "turn", turn)
    if "axe" in name:
        edge = V[V[:, 0] < V[:, 0].min() + 0.012]
        print("EDGE", name, edge.mean(0).round(3))
    put(name, [(V, N, T, UV, material(name, name, 1.0, True, tint))])
    textures(name, 2048, True)


def build_spear(name):
    raw, cut, high, tint = SPEAR[name]
    V, N, T, UV = thin(load(raw), 4500)
    textures(name, 2048, True)
    V[:, 1] -= V[:, 1].min()
    V *= high / V[:, 1].max()
    head = [V, N, T, UV]
    j, data = json.load(open(os.path.join(OUT, "SM_Item_spear.gltf"))), open(os.path.join(OUT, "SM_Item_spear.bin"), "rb").read()

    def read(i):
        a = j["accessors"][i]
        v = j["bufferViews"][a["bufferView"]]
        kind = {5126: np.float32, 5123: np.uint16, 5125: np.uint32}[a["componentType"]]
        wide = {"VEC3": 3, "VEC2": 2, "SCALAR": 1}[a["type"]]
        return np.frombuffer(data, kind, a["count"] * wide, v.get("byteOffset", 0)).reshape(-1, wide)
    p = j["meshes"][0]["primitives"][0]
    sv, sn, su = [read(p["attributes"][k]).astype(np.float64) for k in ("POSITION", "NORMAL", "TEXCOORD_0")]
    st = read(p["indices"]).reshape(-1, 3).astype(np.int64)
    st = st[sv[st][:, :, 1].max(1) < cut + 0.03]
    end = sv[(sv[:, 1] > cut - 0.05) & (sv[:, 1] < cut + 0.02)]
    stub = V[V[:, 1] < 0.05]
    print("SPEAR shaft", np.ptp(end, axis=0)[[0, 2]].round(4), "stub", np.ptp(stub, axis=0)[[0, 2]].round(4))
    mid = lambda a: (a.min(0) + a.max(0)) / 2
    V += [mid(end)[0] - mid(stub)[0], cut, mid(end)[2] - mid(stub)[2]]
    old = {"materials": j["materials"], "textures": j["textures"], "images": j["images"], "samplers": j["samplers"]}
    put(name, [(head[0], N, T, UV, material(name, name, 1.0, True, tint)), (sv, sn, st, su[st.reshape(-1)], old)])


def apart(o):
    """The loose pieces of the mesh gathered into four things: the nearest pieces first."""
    me = o.data
    par = np.arange(len(me.vertices))

    def root(i):
        while par[i] != i:
            par[i] = par[par[i]]
            i = par[i]
        return i
    for e in me.edges:
        a, b = root(e.vertices[0]), root(e.vertices[1])
        if a != b:
            par[a] = b
    label = np.array([root(i) for i in range(len(par))])
    V = np.empty(len(par) * 3)
    me.vertices.foreach_get("co", V)
    V = V.reshape(-1, 3)
    names, count = np.unique(label, return_counts=True)
    names = names[np.argsort(-count)]
    groups = [[n] for n in names]
    pts = [V[label == n] for n in names]
    grow = lambda a, b: np.linalg.norm(np.ptp(np.concatenate([a, b]), axis=0)) - np.linalg.norm(np.ptp(b, axis=0))
    while len(groups) > 4:
        # the piece that sticks out of its neighbour the least joins it; one hanging in the air is dropped
        wide = [np.linalg.norm(np.ptp(p, axis=0)) for p in pts]
        k, q = min(((i, j) for i in range(len(pts)) for j in range(len(pts)) if i != j and wide[i] <= wide[j]),
                   key=lambda ij: grow(pts[ij[0]], pts[ij[1]]))
        t = KDTree(len(pts[q]))
        for i, p in enumerate(pts[q]):
            t.insert(p, i)
        t.balance()
        if min(t.find(p)[2] for p in pts[k]) < 0.03:
            groups[q] += groups[k]
            pts[q] = np.concatenate([pts[q], pts[k]])
        del groups[k], pts[k]
    return [np.isin(label, g) for g in groups], pts


def build_set(name):
    sheet = SETS[name]
    o = load("set_" + name)
    masks, pts = apart(o)
    up = 2 if name in UPRIGHT else 1
    mid = np.array([(p.min(0) + p.max(0)) / 2 for p in pts])
    order = np.argsort(-mid[:, up])
    spot = {}
    for row, pair in (("T", order[:2]), ("B", order[2:])):
        pair = sorted(pair, key=lambda i: mid[i, 0])
        spot["L" + row], spot["R" + row] = pair
    rm = name in ("ores", "crystals")
    for thing, (where, size, tris, lay) in sheet.items():
        k = spot[where]
        c = o.copy()
        c.data = o.data.copy()
        bpy.context.scene.collection.objects.link(c)
        bpy.ops.object.select_all(action="DESELECT")
        bpy.context.view_layer.objects.active = c
        c.select_set(True)
        bm = bmesh.new()
        bm.from_mesh(c.data)
        bm.verts.ensure_lookup_table()
        bmesh.ops.delete(bm, geom=[bm.verts[i] for i in np.flatnonzero(~masks[k])], context="VERTS")
        bm.to_mesh(c.data)
        bm.free()
        V, N, T, UV = thin(c, tris)
        if lay:                                  # flat on the ground: the thinnest way is up, what was up stays up
            X = V - V.mean(0)
            _, _, R = np.linalg.svd(X[:: max(1, len(X) // 4000)], full_matrices=False)
            up3 = R[2] * (1 if R[2] @ (0.0, 0.7, 0.7) > 0 else -1)
            R = np.array([R[0], up3, np.cross(R[0], up3)])
            if lay == 2:
                a = X @ R[0]
                thick = [np.ptp((X @ R[1])[m]) for m in (a < np.quantile(a, 0.2), a > np.quantile(a, 0.8))]
                R = np.array([-R[1], R[0], R[2]]) if thick[0] > thick[1] else np.array([R[1], -R[0], R[2]])
            V, N = X @ R.T, N @ R.T
        V = ground(V * size / np.ptp(V, axis=0).max())
        print("SPOT", name, where, mid[k].round(2), "up", "yz"[up - 1])
        put(thing, [(V, N, T, UV, material(thing, "set_" + name, 0.85, rm, (1, 1, 1)))])
        for v, (of, tint, scale) in VARIANTS.items():
            if of == thing:
                put(v, [(V * scale, N, T, UV, material(v, "set_" + name, 0.85, rm, tint))])
    textures("set_" + name, 2048, rm)


if __name__ == "__main__":
    args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    for n in args or list(ITEMS) + list(TOOLS) + list(SPEAR) + list(SETS):
        {n in ITEMS: build, n in TOOLS: build_tool, n in SPEAR: build_spear, n in SETS: build_set}[True](n)
