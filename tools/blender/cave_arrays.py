# Stacks the cave PBR layers vertically into atlases imported by Godot as Texture2DArray (see world/cave/).
#   /Applications/Blender.app/Contents/MacOS/Blender -b --python tools/blender/cave_arrays.py
# All layers CC0 1.0, Poly Haven (tools/polyhaven.py texture <id> 2k; credits in docs/ASSET_CREDITS.md):
# 0 limestone · 1 calcite / flowstone · 2 dark wet rock · 3 sedimentary rock · 4 mud · 5 gravel · 6 sand / silt
import bpy, os, shutil, subprocess, numpy as np
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SRC = os.path.join(ROOT, "art_source", "textures")
OUT = os.path.join(ROOT, "assets", "textures", "cave")
LAYERS = ["marble_cliff_05", "rock_boulder_dry", "dark_rock_02", "worn_rock_natural_01", "brown_mud_02",
          "river_small_rocks", "dense_sand"]
# albedo and normal keep the 2k detail the torch shows at arm's length; ARM (AO, roughness, metal) reads fine at 1k
MAPS = {"albedo": ("diff", 2048), "normal": ("nor_gl", 2048), "arm": ("arm", 1024)}
os.makedirs(OUT, exist_ok=True)
for out_name, (key, res) in MAPS.items():
    stack = []
    for layer in LAYERS:
        img = bpy.data.images.load(os.path.join(SRC, layer, f"{layer}_{key}_2k.jpg"))
        if key != "diff":
            img.colorspace_settings.name = "Non-Color"
        if img.size[0] != res:
            img.scale(res, res)
        px = np.empty(res * res * 4, dtype=np.float32)
        img.pixels.foreach_get(px)
        stack.append(px.reshape(res, res, 4))
        bpy.data.images.remove(img)
    atlas = np.concatenate(list(reversed(stack)), axis=0)  # Blender rows run bottom-up: layer 0 at the top
    out = bpy.data.images.new(out_name, res, res * len(LAYERS), alpha=False)
    if key != "diff":
        out.colorspace_settings.name = "Non-Color"
    out.pixels.foreach_set(atlas.ravel())
    path = os.path.join(OUT, f"T_Cave_{out_name}.jpg")
    out.filepath_raw = path
    out.file_format = "JPEG"
    bpy.context.scene.render.image_settings.quality = 92
    out.save()
    if shutil.which("sips"):  # Godot's JPEG decoder rejects some Blender-written JPEGs: re-encode
        tmp = path + ".tmp.jpg"
        subprocess.run(["sips", "-s", "format", "jpeg", "-s", "formatOptions", "90", path, "--out", tmp],
                       check=True, capture_output=True)
        os.replace(tmp, path)
    print("ATLAS", out_name, atlas.shape)
