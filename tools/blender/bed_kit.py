# The leaf bed's kit: two bundles of reeds on three poles, tied, from the item models already there.
#   blender -b --factory-startup -P tools/blender/bed_kit.py
import bpy, os, math
ITEMS = os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))), "assets", "models", "items")
bpy.ops.wm.read_factory_settings(use_empty=True)
parts = []


def put(item, loc, rot=(0, 0, 0), scale=1.0):
    before = set(bpy.context.scene.objects)
    bpy.ops.import_scene.gltf(filepath=os.path.join(ITEMS, "SM_Item_%s.gltf" % item))
    for o in set(bpy.context.scene.objects) - before:
        if o.type != "MESH":
            continue
        o.rotation_mode = "XYZ"
        o.location, o.rotation_euler, o.scale = loc, rot, (scale,) * 3
        parts.append(o)


for y in (-0.1, 0.0, 0.1):      # poles along x
    put("stick", (-0.38, y, 0.02), (0, math.pi / 2, y * 0.4), 0.85)
put("reed_bundle", (0.0, -0.075, 0.035), (0, 0, 0.04), 1.05)
put("reed_bundle", (0.01, 0.08, 0.035), (0, 0, math.pi - 0.05), 1.0)
put("rope", (0.0, 0.0, 0.15), (0.06, 0.03, 0.5), 0.8)
bpy.ops.object.select_all(action="DESELECT")
for o in parts:
    o.select_set(True)
bpy.context.view_layer.objects.active = parts[0]
bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
bpy.ops.object.join()
o = bpy.context.view_layer.objects.active
o.name = o.data.name = "SM_Item_leaf_bed_kit"
bpy.ops.export_scene.gltf(filepath=os.path.join(ITEMS, "SM_Item_leaf_bed_kit.gltf"), export_format="GLTF_SEPARATE",
                          use_selection=True, export_keep_originals=True, export_animations=False)
print("KIT", [round(v, 3) for v in o.dimensions])
