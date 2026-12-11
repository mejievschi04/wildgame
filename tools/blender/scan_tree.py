# Turns a Poly Haven scanned tree (millions of modelled needles) into a game tree in the gen_trees.py format:
# the scan's own trunk and boughs (decimated) + foliage cards placed where the scan's needles are, textured with
# an atlas baked from four of the scan's own twig clusters.
#   blender -b --python tools/blender/scan_tree.py -- <scan.gltf> <SM_Name> <trunk texture prefix> [foliage material substring] [texture res] [conifer|broadleaf] [target height m]
# Output: assets/models/trees/<SM_Name>.gltf and <SM_Name>_LOD.gltf, textures T_<SM_Name>Bark_*.png, T_<SM_Name>Card_D.png
# Conventions (as gen_trees.py): Z-up, origin at the trunk base, surface 0 = bark (opaque), 1 = foliage (MASK).
# The pine scans pass three args. A broadleaf scan (island trees) names its leaf material and 1k maps, and can be scaled to a stand height.
import bpy, bmesh, math, os, sys, json, random
import numpy as np
from mathutils import Vector, Matrix

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT = os.path.join(ROOT, "assets", "models", "trees")
TEX = os.path.join(OUT, "textures")
args = sys.argv[sys.argv.index("--") + 1:]
SRC, NAME, TRUNK = args[0], args[1], args[2]
FOLIAGE_MAT = args[3] if len(args) > 3 else "twig"
TEX_RES = args[4] if len(args) > 4 else "2k"
BROADLEAF = len(args) > 5 and args[5] == "broadleaf"
TARGET_H = float(args[6]) if len(args) > 6 else 0.0
SRC_TEX = os.path.join(os.path.dirname(os.path.abspath(SRC)), "textures")
TWIG_MAT = FOLIAGE_MAT
BARK_TRIS = (5200, 800)      # near, far LOD
# Broadleaf crowns want a larger tuft than pine needles, or the cards read as conifer fluff.
CELL = (0.75, 1.4) if BROADLEAF else (0.42, 0.8)
BAKE_R = 0.62 if BROADLEAF else 0.34
CARD_RES = 1024               # atlas: 2 x 2 clusters


def load_scan():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=SRC)
    o = [x for x in bpy.context.scene.objects if x.type == "MESH"][0]
    o.data.transform(o.matrix_world)
    o.matrix_world = Matrix.Identity(4)
    return o


def arrays(me):
    nv, npoly = len(me.vertices), len(me.polygons)
    co = np.empty(nv * 3, np.float32); me.vertices.foreach_get("co", co); co = co.reshape(-1, 3)
    mat = np.empty(npoly, np.int32); me.polygons.foreach_get("material_index", mat)
    tot = np.empty(npoly, np.int32); me.polygons.foreach_get("loop_total", tot)
    assert (tot == 3).all(), "triangulated scan expected"
    lv = np.empty(len(me.loops), np.int32); me.loops.foreach_get("vertex_index", lv)
    uv = np.empty(len(me.loops) * 2, np.float32); me.uv_layers[0].data.foreach_get("uv", uv)
    return co, mat, lv.reshape(-1, 3), uv.reshape(-1, 3, 2)


def mesh_from(name, co, tris, uvs, material):
    """A mesh from a subset of triangles (vertex positions shared, unused ones dropped)."""
    used, inv = np.unique(tris.reshape(-1), return_inverse=True)
    me = bpy.data.meshes.new(name)
    me.vertices.add(len(used)); me.vertices.foreach_set("co", co[used].reshape(-1))
    n = len(tris)
    me.loops.add(n * 3); me.loops.foreach_set("vertex_index", inv.astype(np.int32))
    me.polygons.add(n)
    me.polygons.foreach_set("loop_start", np.arange(0, n * 3, 3, dtype=np.int32))
    me.polygons.foreach_set("loop_total", np.full(n, 3, np.int32))
    uvl = me.uv_layers.new(name="UVMap"); uvl.data.foreach_set("uv", uvs.reshape(-1))
    me.update(); me.validate()
    me.materials.append(material)
    me.polygons.foreach_set("use_smooth", np.ones(n, bool))
    o = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(o)
    return o


# ---------------------------------------------------------------- textures

def save_scaled(src_name, dst_name, size):
    img = bpy.data.images.load(os.path.join(SRC_TEX, src_name))
    img.scale(size, size)
    img.filepath_raw = os.path.join(TEX, dst_name)
    img.file_format = "PNG"  # (Godot 4.7 refused Blender's JPEGs)
    img.save()
    return dst_name


def bark_material(prefix):
    m = bpy.data.materials.new(f"M_{NAME}Bark")
    m.use_nodes = True
    nt = m.node_tree
    bsdf = nt.nodes["Principled BSDF"]
    def tex(kind, color=True):
        n = nt.nodes.new("ShaderNodeTexImage")
        n.image = bpy.data.images.load(os.path.join(TEX, f"{prefix}_{kind}.png"), check_existing=True)
        if not color:
            n.image.colorspace_settings.name = "Non-Color"
        return n
    d, nrm, arm = tex("diff"), tex("nor_gl", False), tex("arm", False)
    nm = nt.nodes.new("ShaderNodeNormalMap"); sep = nt.nodes.new("ShaderNodeSeparateColor")
    nt.links.new(d.outputs["Color"], bsdf.inputs["Base Color"])
    nt.links.new(nrm.outputs["Color"], nm.inputs["Color"]); nt.links.new(nm.outputs["Normal"], bsdf.inputs["Normal"])
    nt.links.new(arm.outputs["Color"], sep.inputs["Color"])
    nt.links.new(sep.outputs["Green"], bsdf.inputs["Roughness"]); nt.links.new(sep.outputs["Blue"], bsdf.inputs["Metallic"])
    return m


def card_material(tex):
    m = bpy.data.materials.new(f"M_{NAME}Foliage")
    m.use_nodes = True
    nt = m.node_tree
    bsdf = nt.nodes["Principled BSDF"]
    t = nt.nodes.new("ShaderNodeTexImage"); t.image = bpy.data.images.load(os.path.join(TEX, tex), check_existing=True)
    nt.links.new(t.outputs["Color"], bsdf.inputs["Base Color"]); nt.links.new(t.outputs["Alpha"], bsdf.inputs["Alpha"])
    bsdf.inputs["Roughness"].default_value = 0.85
    m.use_backface_culling = False
    return m


# ---------------------------------------------------------------- foliage clusters

def pca_frame(p):
    c = p.mean(axis=0)
    w, v = np.linalg.eigh(np.cov((p - c).T))
    order = np.argsort(w)[::-1]
    return c, v[:, order].T, np.sqrt(np.maximum(w[order], 1e-6))  # centre, axes (major, mid, normal), spreads


def clusters(pts, cell, min_pts):
    keys = np.floor(pts / cell).astype(np.int64)
    k = (keys[:, 0] * 73856093) ^ (keys[:, 1] * 19349663) ^ (keys[:, 2] * 83492791)
    order = np.argsort(k)
    ks = k[order]
    cuts = np.flatnonzero(np.diff(ks)) + 1
    out = []
    for grp in np.split(order, cuts):
        if len(grp) >= min_pts:
            out.append(pts[grp] if len(grp) < 4000 else pts[grp[:: len(grp) // 4000 + 1]])
    return out


def bake_atlas(co, twig_tris, twig_uvs, twig_mat):
    """Four tufts at the scan's branch tips (a ball of twigs cut out round a tip), each seen face-on (along its
    thinnest axis), in a 2 x 2 RGBA atlas with clear air round each tuft."""
    centers = co[twig_tris].mean(axis=1)
    radial = np.hypot(centers[:, 0], centers[:, 1])
    tips = np.flatnonzero(radial > np.percentile(radial, 80))
    rng = random.Random(7)
    picks = []
    R = BAKE_R
    tries = 0
    while len(picks) < 4 and tries < 500:
        tries += 1
        s = centers[tips[rng.randrange(len(tips))]]
        sel = np.linalg.norm(centers - s, axis=1) < R
        if sel.sum() > 800 and all(np.linalg.norm(s - q) > 1.0 for q, _ in picks):
            picks.append((s, sel))
    if len(picks) < 4:
        raise RuntimeError(f"foliage atlas: only {len(picks)} tufts")
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"; sc.cycles.samples = 24; sc.cycles.device = "CPU"
    sc.render.film_transparent = True
    sc.render.resolution_x = sc.render.resolution_y = CARD_RES // 2
    sc.render.image_settings.file_format = "PNG"; sc.render.image_settings.color_mode = "RGBA"
    sc.view_settings.view_transform = "Standard"
    # unlit albedo
    nt = twig_mat.node_tree
    bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    out = next(n for n in nt.nodes if n.type == "OUTPUT_MATERIAL")
    emis = nt.nodes.new("ShaderNodeEmission")
    src = bsdf.inputs["Base Color"].links[0].from_socket
    nt.links.new(src, emis.inputs["Color"]); nt.links.new(emis.outputs[0], out.inputs["Surface"])
    tiles = []
    for i, (seed, sel) in enumerate(picks):
        o = mesh_from(f"bake{i}", co, twig_tris[sel], twig_uvs[sel], twig_mat)
        p = co[np.unique(twig_tris[sel])]
        c, ax, sp = pca_frame(p)
        cam_data = bpy.data.cameras.new("cam"); cam_data.type = "ORTHO"
        cam_data.ortho_scale = R * 2.0
        cam = bpy.data.objects.new("cam", cam_data); sc.collection.objects.link(cam)
        z = Vector(ax[2].tolist()); x = Vector(ax[0].tolist()); y = z.cross(x)
        rot = Matrix((x, y, z)).transposed().to_4x4()
        cam.matrix_world = Matrix.Translation(Vector(seed.tolist()) + z * 3.0) @ rot
        sc.camera = cam
        path = os.path.join(bpy.app.tempdir, f"tile{i}.png")
        sc.render.filepath = path
        bpy.ops.render.render(write_still=True)
        tiles.append(path)
        bpy.data.objects.remove(o); bpy.data.objects.remove(cam)
    half = CARD_RES // 2
    atlas = np.zeros((CARD_RES, CARD_RES, 4), np.float32)
    for i, path in enumerate(tiles):
        im = bpy.data.images.load(path)
        px = np.array(im.pixels[:], np.float32).reshape(half, half, 4)
        yy, xx = np.mgrid[0:half, 0:half]
        d = np.hypot(xx - half / 2, yy - half / 2) / (half / 2)
        px[..., 3] *= np.clip((1.0 - d) / 0.12, 0.0, 1.0)  # a round tuft, never a square edge
        lum = px[..., :3] @ np.array([0.3, 0.59, 0.11], np.float32)
        px[..., 3] *= np.clip((lum - 0.035) / 0.05, 0.0, 1.0)  # the black of unlit twig stems and holes: air
        r, cidx = divmod(i, 2)
        atlas[r * half:(r + 1) * half, cidx * half:(cidx + 1) * half] = px
    # bleed colour into the transparent texels (no dark fringe when mipmapped), keep alpha
    a = atlas[..., 3:4]
    col = atlas[..., :3]
    mean = (col * a).sum(axis=(0, 1)) / max(a.sum(), 1.0)
    atlas[..., :3] = np.where(a > 0.02, col, mean)  # (Blender writes straight alpha)
    # Pine needles, lit flat, read darker and browner than the other conifer cards. Broadleaf scans already
    # carry their own green; pushing them the same way turns the jungle crown neon.
    if not BROADLEAF:
        atlas[..., :3] = np.clip(atlas[..., :3] * np.array([1.25, 1.42, 1.2], np.float32), 0.0, 1.0)
    img = bpy.data.images.new("atlas", CARD_RES, CARD_RES, alpha=True)
    img.pixels = atlas.reshape(-1)
    name = f"T_{NAME}Card_D.png"
    img.filepath_raw = os.path.join(TEX, name); img.file_format = "PNG"; img.save()
    return name


def foliage(bm, uvl, normals, pts, cell, crown_center, rng, far):
    groups = clusters(pts, cell, 25 if not far else 60)
    for p in groups:
        c, ax, sp = pca_frame(p)
        major = Vector(ax[0].tolist()); mid = Vector(ax[1].tolist()); nrm = Vector(ax[2].tolist())
        a = float(min(max(sp[0] * 2.8, cell * 0.6), cell * 1.6))
        b = float(min(max(sp[1] * 2.8, cell * 0.55), cell * 1.5))
        quads = [(major, mid, a, b)]
        quads.append((major, nrm, a, b * 0.65))  # a crossed card gives the tuft its depth
        tile = rng.randrange(4)
        u0, v0 = (tile % 2) * 0.5, (1 - tile // 2) * 0.5
        flip = rng.random() < 0.5
        C = Vector(c.tolist())
        for e1, e2, sa, sb in quads:
            corners = [C - e1 * sa - e2 * sb, C + e1 * sa - e2 * sb, C + e1 * sa + e2 * sb, C - e1 * sa + e2 * sb]
            uvs = [(0, 0), (1, 0), (1, 1), (0, 1)]
            if flip:
                uvs = [(1 - u, v) for u, v in uvs]
            vs = [bm.verts.new(q) for q in corners]
            f = bm.faces.new(vs)
            f.material_index = 1
            f.smooth = True
            bm.faces.index_update()
            ns = {}
            for k, loop in enumerate(f.loops):
                loop[uvl].uv = (u0 + uvs[k][0] * 0.5, v0 + uvs[k][1] * 0.5)
                n = loop.vert.co - crown_center
                n = Vector((n.x, n.y, n.z * 0.4)).normalized() * 0.7 + Vector((0, 0, 0.55))
                ns[k] = n.normalized()
            normals[f.index] = ns


# ---------------------------------------------------------------- build

def build(lod, co, mat_idx, tris, uvs, twig_idx, bark_mat, card_mat, twig_pts):
    far = lod == 1
    sel = mat_idx != twig_idx
    if far:  # far off only the stem and the thick of the boughs show: the rest is under the cards
        fc = co[tris].mean(axis=1)
        sel &= np.hypot(fc[:, 0], fc[:, 1]) < 0.55
    wood = mesh_from("wood", co, tris[sel], uvs[sel], bark_mat)
    n0 = len(wood.data.polygons)
    dec = wood.modifiers.new("dec", "DECIMATE")
    dec.ratio = min(1.0, BARK_TRIS[lod] / n0)
    bpy.context.view_layer.objects.active = wood
    bpy.ops.object.modifier_apply(modifier="dec")
    bm = bmesh.new()
    bm.from_mesh(wood.data)
    bmesh.ops.triangulate(bm, faces=bm.faces[:])
    uvl = bm.loops.layers.uv.active
    normals = {}
    zs = twig_pts[:, 2]
    crown_center = Vector((0, 0, float((zs.min() + zs.max()) * 0.5)))
    rng = random.Random(11 + lod)
    foliage(bm, uvl, normals, twig_pts, CELL[lod], crown_center, rng, far)
    bm.faces.index_update()
    name = NAME + ("_LOD" if far else "")
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me); bm.free()
    me.materials.append(bark_mat); me.materials.append(card_mat)
    me.update()
    vnorm = [v.normal.copy() for v in me.vertices]
    out = []
    for poly in me.polygons:
        ns = normals.get(poly.index)
        for k, li in enumerate(poly.loop_indices):
            out.append(ns[k] if ns else vnorm[me.loops[li].vertex_index])
    me.normals_split_custom_set(out)
    # A scanned crumb under the roots (a stone chip, a card below the trunk) would sit in mid-air once the
    # tree is stood on its base. Drop faces that are low and off the trunk axis.
    bm2 = bmesh.new()
    bm2.from_mesh(me)
    crumbs = [f for f in bm2.faces if (c := f.calc_center_median()).z < 0.15 and c.x * c.x + c.y * c.y > 0.2]
    if crumbs:
        bmesh.ops.delete(bm2, geom=crumbs, context="FACES")
        bm2.to_mesh(me)
        print("CRUMBS", name, len(crumbs))
    bm2.free()
    obj = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(obj)
    bpy.data.objects.remove(wood)
    counts = {}
    for p in me.polygons:
        counts[p.material_index] = counts.get(p.material_index, 0) + len(p.vertices) - 2
    print("TREE", name, "bark", counts.get(0, 0), "foliage", counts.get(1, 0))
    return obj


def export(obj, name):
    for o in bpy.context.scene.objects:
        o.select_set(False)
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    path = os.path.join(OUT, name + ".gltf")
    bpy.ops.export_scene.gltf(filepath=path, export_format="GLTF_SEPARATE", export_texture_dir="textures",
                              use_selection=True, export_image_format="AUTO", export_yup=True, export_normals=True)
    g = json.load(open(path))
    for m in g.get("materials", []):
        if m.get("name", "").endswith("Foliage"):
            m["alphaMode"] = "MASK"; m["alphaCutoff"] = 0.4; m["doubleSided"] = True
    json.dump(g, open(path, "w"), indent=1)


def main():
    scan = load_scan()
    me = scan.data
    co, mat_idx, tris, uvs = arrays(me)
    names = [m.name for m in me.materials]
    twig_idx = next(i for i, n in enumerate(names) if TWIG_MAT in n)
    twig_mat = me.materials[twig_idx]
    # trunk base at the origin; the scanned soil clod round the foot goes
    trunk_r = 0.0
    band = co[(co[:, 2] > co[:, 2].min() + 1.0) & (co[:, 2] < co[:, 2].min() + 1.4)]
    r = np.hypot(band[:, 0], band[:, 1])
    trunk_r = float(np.percentile(r[r < 1.0], 90)) if (r < 1.0).any() else 0.25
    cx, cy = float(np.median(band[r < 1.0][:, 0])), float(np.median(band[r < 1.0][:, 1]))
    fc = co[tris].mean(axis=1)
    rr = np.hypot(fc[:, 0] - cx, fc[:, 1] - cy)
    base_z = co[:, 2].min()
    clod = (fc[:, 2] < base_z + 0.55) & (rr > trunk_r * 1.35)
    keep = ~clod
    tris, uvs, mat_idx = tris[keep], uvs[keep], mat_idx[keep]
    co = co - np.array([cx, cy, base_z + 0.12], np.float32)
    height = float(co[:, 2].max())
    print("SCAN", len(tris), "tris; trunk radius", round(trunk_r, 2), "height", round(height, 2), "mats", names)
    if TARGET_H > 0.0 and height > 1e-3:
        co *= np.float32(TARGET_H / height)
        print("SCALED", round(TARGET_H, 2))
    os.makedirs(TEX, exist_ok=True)
    card = bake_atlas(co, tris[mat_idx == twig_idx], uvs[mat_idx == twig_idx], twig_mat)
    for kind in ("diff", "nor_gl", "arm"):
        save_scaled(f"{TRUNK}_{kind}_{TEX_RES}.jpg", f"T_{NAME}Bark_{kind}.png", 1024)
    bark = bark_material(f"T_{NAME}Bark")
    cardm = card_material(card)
    twig_pts = co[np.unique(tris[mat_idx == twig_idx])]
    bpy.data.objects.remove(scan)
    for lod in (0, 1):
        obj = build(lod, co, mat_idx, tris, uvs, twig_idx, bark, cardm, twig_pts)
        export(obj, obj.name)
        bpy.data.objects.remove(obj)


main()
