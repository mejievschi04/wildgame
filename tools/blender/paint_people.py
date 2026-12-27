"""Second sheets for the sculpted people, so a tribe is not one face over and over.

    blender --factory-startup -b --python tools/blender/paint_people.py [-- NeanderthalM ...]

Every body has one sheet for skin, hair and clothes. They are told apart by colour (skin is the only pink) and by
place (posmap: where on the body each texel lies), then the hair and the clothes are dyed.
Writes textures/T_Human_<Body>_<sheet>.jpg; HumanNPC.BODY_STYLES puts them on.
"""
import bpy, json, os, sys
import numpy as np

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
DIR = os.path.join(ROOT, "assets", "models", "humans")
TEX = os.path.join(DIR, "textures")
DT = {5126: "<f4", 5123: "<u2", 5121: "u1", 5125: "<u4"}
NC = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4, "MAT4": 16}


class Gltf:
    def __init__(self, name):
        self.d = json.load(open(os.path.join(DIR, "SK_Human_%s.gltf" % name), encoding="utf8"))
        self.b = open(os.path.join(DIR, self.d["buffers"][0]["uri"]), "rb").read()

    def at(self, i):
        a = self.d["accessors"][i]
        v = self.d["bufferViews"][a["bufferView"]]
        return np.frombuffer(self.b, DT[a["componentType"]], a["count"] * NC[a["type"]],
                             v.get("byteOffset", 0) + a.get("byteOffset", 0)).reshape(a["count"], -1).copy()


def load_sheet(path):
    im = bpy.data.images.load(path)
    im.colorspace_settings.name = "Non-Color"
    w, h = im.size
    px = np.empty(w * h * 4, np.float32)
    im.pixels.foreach_get(px)
    bpy.data.images.remove(im)
    return px.reshape(h, w, 4)[::-1].copy()      # row 0 at the top, like the uv


def save_sheet(name, px):
    h, w = px.shape[:2]
    im = bpy.data.images.new("o", w, h, alpha=False)
    im.colorspace_settings.name = "Non-Color"
    out = np.ones((h, w, 4), np.float32)
    out[..., :3] = np.clip(px[..., :3], 0, 1)
    im.pixels.foreach_set(out[::-1].ravel())
    im.file_format = "JPEG"
    im.save(filepath=os.path.join(TEX, name + ".jpg"), quality=93)
    bpy.data.images.remove(im)
    print("sheet", name)


def step(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def posmap(g, n):
    """Where on the body each texel lies (metres, rest pose); nan off the islands."""
    p = g.d["meshes"][0]["primitives"][0]
    P, U, I = g.at(p["attributes"]["POSITION"]), g.at(p["attributes"]["TEXCOORD_0"]), g.at(p["indices"]).reshape(-1, 3)
    out = np.full((n, n, 3), np.nan, np.float32)
    for t in I:
        uv = U[t] * n - .5
        lo, hi = np.floor(uv.min(0) - .6).astype(int).clip(0, n - 1), np.ceil(uv.max(0) + .6).astype(int).clip(0, n - 1)
        x, y = np.meshgrid(np.arange(lo[0], hi[0] + 1), np.arange(lo[1], hi[1] + 1))
        a, b, c = uv
        den = (b[1] - c[1]) * (a[0] - c[0]) + (c[0] - b[0]) * (a[1] - c[1])
        if abs(den) < 1e-9:
            continue
        w0 = ((b[1] - c[1]) * (x - c[0]) + (c[0] - b[0]) * (y - c[1])) / den
        w1 = ((c[1] - a[1]) * (x - c[0]) + (a[0] - c[0]) * (y - c[1])) / den
        w = np.stack([w0, w1, 1 - w0 - w1], -1)
        m = (w > -.35).all(-1)
        out[y[m], x[m]] = w[m] @ P[t]
    return out


def white():
    """The scan has one sheet for skin, hair and furs; tell them apart by place and colour, and whiten."""
    g = Gltf("SapiensM")
    px = load_sheet(os.path.join(TEX, "T_Human_SapiensM_body.png"))[..., :3]
    p = np.nan_to_num(posmap(g, 1024), nan=-9)
    top = p[..., 1].max()
    lum = px @ np.array([.3, .59, .11])
    red = px[..., 0] - px[..., 2]
    head = step(top - .34, top - .29, p[..., 1]) * (np.hypot(p[..., 0], p[..., 2]) < .2)
    hair = head * step(.36, .27, lum) * step(.22, .14, red)
    white = np.clip(lum[..., None] * 2.0 + .20, 0, .8) * np.array([1.0, .985, .95])
    px = px * (1 - hair[..., None]) + white * hair[..., None]
    fur = step(.62, .7, p[..., 1]) * (1 - head) * step(.23, .32, lum) * step(.30, .20, red)
    snow = np.clip(lum[..., None] * 1.35 + .13, 0, .86) * np.array([1.0, .97, .91])
    px = px * (1 - .8 * fur[..., None]) + snow * .8 * fur[..., None]
    save_sheet("T_Human_SapiensM_white", px)


def dye(px, m, rgb, lift=1.0):
    """The masked part takes a new colour and keeps its own light and dark."""
    lum = px @ np.array([.3, .59, .11])
    mean = (lum * m).sum() / max(m.sum(), 1)
    new = np.clip((lum / mean)[..., None] ** .9 * np.array(rgb) * lift, 0, .92)
    return px * (1 - m[..., None]) + new * m[..., None]


# body -> [hair, clothes, how much of the clothes' own colour gives way]
SECOND = {
    "NeanderthalM": [(.36, .19, .10), (.33, .24, .16), .65],     # a red-haired man in warm brown hides
    "NeanderthalF": [(.15, .12, .10), (.37, .35, .32), .60],     # dark hair, grey furs
    "Grey": [(.40, .38, .35), (.27, .22, .17), .65],             # ashen hair, dirt-brown rags
    "SapiensF": [(.42, .30, .17), (.45, .39, .31), .60],         # fair, sun-bleached hides
}


def second(body):
    hair_rgb, cloth_rgb, give = SECOND[body]
    px = load_sheet(os.path.join(TEX, "T_Human_%s_body.jpg" % body))[..., :3].astype(float)
    g = Gltf(body)
    p = posmap(g, 1024)
    p = np.nan_to_num(np.repeat(np.repeat(p, 2, 0), 2, 1), nan=-9)
    top = p[..., 1].max()
    r, gr, b = px[..., 0], px[..., 1], px[..., 2]
    lum = px @ np.array([.3, .59, .11])
    skin = step(.03, .09, r - np.maximum(gr, b) - .35 * (gr - b)) * step(.22, .32, lum)
    if body == "Grey":
        skin = np.maximum(skin, step(.50, .62, lum))             # the chalk is skin too
    green = step(.01, .05, gr - r) * (p[..., 1] > top - .4)      # the huntress's own eye paint: here ochre
    px = px * (1 - green[..., None]) + np.stack([lum * 1.7, lum * .75, lum * .4], -1) * green[..., None]
    skin = np.maximum(skin, green)
    height = top / 1.8
    head = step(top - .33 * height, top - .27 * height, p[..., 1]) * step(.14 * height, .10 * height, np.abs(p[..., 0]))
    hair = head * (1 - skin) * step(.62, .5, lum)
    cloth = (1 - head) * (1 - skin) * step(.75, .6, lum) * step(.35, .2, r - b)   # not the bones, not the red cords
    px = dye(px, hair * .85, hair_rgb)
    px = dye(px, cloth * give, cloth_rgb)
    save_sheet("T_Human_%s_second" % body, px)


if __name__ == "__main__":
    want = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else list(SECOND) + ["SapiensM"]
    for who in want:
        white() if who == "SapiensM" else second(who)
