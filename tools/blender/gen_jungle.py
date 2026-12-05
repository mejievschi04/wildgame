# CC0 jungle art, swapped in for the generated card trees and the temperate floor.
#   blender -b --python tools/blender/gen_jungle.py
# Trees: Poly Haven pachira_aquatica_01 (two of the four scanned plants) and two Quaternius palms.
# Floor: Poly Haven calathea_orbifolia_01 and anthurium_botany_01.
# Bark is material slot 0, so TreeNode can still read a trunk. Leaf materials are alpha-scissor.
import bpy, bmesh, json, os, math, mathutils

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SRC = os.path.join(ROOT, "art_source", "models")
OUT = os.path.join(ROOT, "assets", "models")
PALM_FBX = os.path.join(SRC, "_dl", "Ultimate Nature Pack - Jun 2019", "FBX")


def tri_count(obj):
    return sum(len(p.vertices) - 2 for p in obj.data.polygons)


def apply_xform(obj):
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)


def decimate(obj, budget):
    for _ in range(4):
        n = tri_count(obj)
        if n <= budget * 1.08:
            break
        mod = obj.modifiers.new("dec", "DECIMATE")
        mod.ratio = max(budget / n, 0.02)
        mod.use_collapse_triangulate = True
        bpy.ops.object.modifier_apply(modifier=mod.name)


def bottom_origin(obj):
    vs = [v.co for v in obj.data.vertices]
    mn = mathutils.Vector((min(v.x for v in vs), min(v.y for v in vs), min(v.z for v in vs)))
    mx = mathutils.Vector((max(v.x for v in vs), max(v.y for v in vs), max(v.z for v in vs)))
    pivot = mathutils.Vector(((mn.x + mx.x) / 2, (mn.y + mx.y) / 2, mn.z))
    obj.data.transform(mathutils.Matrix.Translation(-pivot))
    return mx - mn


def height_of(obj):
    zs = [v.co.z for v in obj.data.vertices]
    return max(zs) - min(zs)


def scale_to_height(obj, target):
    apply_xform(obj)
    h = height_of(obj)
    if h < 1e-4:
        return
    s = target / h
    obj.scale = (s, s, s)
    apply_xform(obj)


def join(objs, active):
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = active
    bpy.ops.object.join()
    return bpy.context.view_layer.objects.active


def slot_to_front(obj, pred):
    mats = obj.data.materials
    idx = next((i for i, m in enumerate(mats) if m and pred(m)), 0)
    obj.active_material_index = idx
    while obj.active_material_index > 0:
        bpy.ops.object.material_slot_move(direction="UP")


def solid_image(name, rgba):
    img = bpy.data.images.get(name)
    if img is None:
        img = bpy.data.images.new(name, 4, 4)
    img.colorspace_settings.name = "sRGB"
    img.pixels = list(rgba) * 16
    return img


def put_image(mat, img):
    mat.use_nodes = True
    nt = mat.node_tree
    bsdf = next((n for n in nt.nodes if n.type == "BSDF_PRINCIPLED"), None)
    if bsdf is None:
        return
    tex = nt.nodes.new("ShaderNodeTexImage")
    tex.image = img
    nt.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])


def base_color(mat):
    if mat.use_nodes and mat.node_tree:
        for n in mat.node_tree.nodes:
            if n.type == "BSDF_PRINCIPLED":
                c = n.inputs["Base Color"].default_value
                return (c[0], c[1], c[2], 1.0)
    c = mat.diffuse_color
    return (c[0], c[1], c[2], 1.0)


def tone(name, rgba):
    r, g, b, _a = rgba
    low = name.lower()
    if "green" in low:
        return (r * 0.42 + 0.02, g * 0.55 + 0.04, b * 0.35 + 0.02, 1.0)
    return (r * 0.75, g * 0.68, b * 0.55, 1.0)


def export(obj, name, cat):
    d = os.path.join(OUT, cat)
    os.makedirs(d, exist_ok=True)
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    obj.name = name
    bpy.context.view_layer.objects.active = obj
    bpy.ops.export_scene.gltf(filepath=os.path.join(d, name + ".gltf"), export_format="GLTF_SEPARATE",
                              export_texture_dir="textures", use_selection=True, export_image_format="AUTO",
                              export_apply=True, export_yup=True)
    gp = os.path.join(d, name + ".gltf")
    g = json.load(open(gp))
    for m in g.get("materials", []):
        n = m.get("name", "")
        if "Foliage" in n or "Broadleaf" in n:
            m["alphaMode"] = "MASK"
            m["alphaCutoff"] = 0.45
            m["doubleSided"] = True
    json.dump(g, open(gp, "w"), indent=1)
    print("EXPORTED", cat, name, "tris", tri_count(obj), "h", round(height_of(obj), 2))


def finish(obj, budget, target_h, cat, name, lod_budget, smooth=True):
    apply_xform(obj)
    if target_h:
        scale_to_height(obj, target_h)
    bottom_origin(obj)
    lod = obj.copy()
    lod.data = obj.data.copy()
    bpy.context.scene.collection.objects.link(lod)
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    if smooth:
        try:
            bpy.ops.object.shade_smooth_by_angle(angle=math.radians(50))
        except Exception:
            pass
    if budget and tri_count(obj) > budget * 1.08:
        # Weld only the bark-heavy meshes; leaf shells stay apart so decimate can thin them.
        bm = bmesh.new()
        bm.from_mesh(obj.data)
        bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=0.00015)
        bm.to_mesh(obj.data)
        bm.free()
        decimate(obj, budget)
    export(obj, name, cat)
    if lod_budget:
        bpy.ops.object.select_all(action="DESELECT")
        lod.select_set(True)
        bpy.context.view_layer.objects.active = lod
        decimate(lod, lod_budget)
        export(lod, name + "_LOD", cat)
    return obj


def grouped(suffix_ok):
    """Meshes keyed by the trailing _a / _b token in the object name."""
    groups = {}
    for o in list(bpy.context.scene.objects):
        if o.type != "MESH":
            continue
        key = o.name.rsplit("_", 1)[-1]
        if suffix_ok(key):
            groups.setdefault(key, []).append(o)
    return groups


def rename_shared(mapping):
    """mapping: predicate(name) -> new name. One shared datablock, renamed once."""
    for m in bpy.data.materials:
        for pred, new in mapping:
            if pred(m.name):
                m.name = new
                break


def build_pachira():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    path = os.path.join(SRC, "pachira_aquatica_01", "pachira_aquatica_01_1k.gltf")
    bpy.ops.import_scene.gltf(filepath=path)
    rename_shared([
        (lambda n: "bark" in n, "M_JungleBark"),
        (lambda n: "leav" in n, "M_JungleFoliage"),
    ])
    groups = grouped(lambda k: len(k) == 1 and k.isalpha())
    # c and d are the taller trunks; the short ones stay out so the stand is not four copies of a pot plant.
    want = [("d", "SM_Jungle_01", 16.0, 10000), ("c", "SM_Jungle_02", 13.0, 8000)]
    for key, name, target, budget in want:
        objs = sorted(groups[key], key=lambda o: 0 if "bark" in o.name else 1)
        trunk = objs[0]
        crown = objs[1] if len(objs) > 1 else None
        tree = join([trunk, crown], trunk) if crown else trunk
        slot_to_front(tree, lambda m: "Bark" in m.name)
        finish(tree, budget, target, "trees", name, 2200)


def build_floor(src_id, keys, prefix, budget):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    folder = os.path.join(SRC, src_id)
    path = [os.path.join(folder, f) for f in os.listdir(folder) if f.endswith(".gltf")][0]
    bpy.ops.import_scene.gltf(filepath=path)
    for m in bpy.data.materials:
        m.name = "M_Broadleaf"
    groups = grouped(lambda k: True)
    for i, key in enumerate(keys):
        objs = groups[key]
        plant = join(objs, objs[0]) if len(objs) > 1 else objs[0]
        finish(plant, budget, None, "plants", "%s_%02d" % (prefix, i + 1), 0)


def build_palms():
    # Two silhouettes: a full crown and a slimmer one. Flat palette colors are pulled toward the forest
    # and given a texture so the wind shader has something to sample.
    specs = [("PalmTree_1.fbx", "SM_Palm_01", 14.0), ("PalmTree_3.fbx", "SM_Palm_02", 11.0)]
    for fname, name, target in specs:
        bpy.ops.wm.read_factory_settings(use_empty=True)
        bpy.ops.import_scene.fbx(filepath=os.path.join(PALM_FBX, fname))
        meshes = [o for o in bpy.context.scene.objects if o.type == "MESH"]
        tree = join(meshes, meshes[0]) if len(meshes) > 1 else meshes[0]
        for m in list(tree.data.materials):
            if m is None:
                continue
            low = m.name.lower()
            img = solid_image("T_" + name + "_" + m.name, tone(m.name, base_color(m)))
            put_image(m, img)
            if "green" in low:
                m.name = "M_PalmFoliage" if "dark" not in low else "M_PalmFoliageDark"
            else:
                m.name = "M_PalmBark" if "wood" in low else "M_PalmNut"
        slot_to_front(tree, lambda m: m.name == "M_PalmBark")
        finish(tree, 0, target, "trees", name, 700, smooth=False)


if __name__ == "__main__":
    build_pachira()
    build_floor("calathea_orbifolia_01", ["a", "b", "c"], "SM_Calathea", 1600)
    build_floor("anthurium_botany_01", ["a", "b", "c"], "SM_Anthurium", 2800)
    build_palms()
