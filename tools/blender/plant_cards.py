"""Card textures of the wild plants gathered by hand (world/wild_plants.gd): four plants side by side in a
1024 x 1024 picture, each in a column a quarter of the picture wide, cut stems on the bottom edge.

A photo sheet on plain magenta in art_source/tripo/plants/wb_plant_<kind>.png is keyed out; without one the plants are
modelled and rendered here.

  blender -b --factory-startup -P tools/blender/plant_cards.py -- [grain carrot yarrow flax reeds]
"""
import bpy, math, os, random, sys
import numpy as np
from mathutils import Matrix, Vector

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
SRC = os.path.join(ROOT, "art_source", "tripo", "plants")
OUT = os.path.join(ROOT, "assets", "textures", "vegetation")
N = 1024
KINDS = ["grain", "carrot", "yarrow", "flax", "reeds"]


class Mesh:
    def __init__(self):
        self.v, self.f, self.c = [], [], []

    def add(self, verts, faces, col):
        k = len(self.v)
        self.v += [tuple(v) for v in verts]
        self.f += [tuple(i + k for i in f) for f in faces]
        self.c += [col] * len(faces)

    def tube(self, pts, r0, r1, col, sides=6):
        vs, fs = [], []
        for i, p in enumerate(pts):
            d = (pts[min(i + 1, len(pts) - 1)] - pts[max(i - 1, 0)]).normalized()
            q = d.to_track_quat("Z", "Y")
            r = r0 + (r1 - r0) * i / (len(pts) - 1)
            vs += [p + q @ Vector((math.cos(a) * r, math.sin(a) * r, 0)) for a in (math.tau * k / sides for k in range(sides))]
        for i in range(len(pts) - 1):
            for k in range(sides):
                j = (k + 1) % sides
                fs.append((i * sides + k, i * sides + j, (i + 1) * sides + j, (i + 1) * sides + k))
        self.add(vs, fs, col)

    def blade(self, pts, w, col, facing=Vector((0, -1, 0))):
        """A leaf: a folded ribbon along pts, widest at a third, turned towards the camera."""
        vs, fs = [], []
        n = len(pts)
        for i, p in enumerate(pts):
            t = i / (n - 1)
            d = (pts[min(i + 1, n - 1)] - pts[max(i - 1, 0)]).normalized()
            side = d.cross(facing)
            side = side.normalized() if side.length > 1e-4 else Vector((1, 0, 0))
            k = w * min(1.0, 0.35 + 2.0 * t) * (1.0 - t ** 2.2)
            vs += [p - side * k, p + facing * k * 0.35, p + side * k]
            if i:
                a = (i - 1) * 3
                fs += [(a, a + 1, a + 4, a + 3), (a + 1, a + 2, a + 5, a + 4)]
        self.add(vs, fs, col)

    def blob(self, at, size, axis, col, seg=7, rings=5):
        q = axis.normalized().to_track_quat("Z", "Y")
        vs, fs = [], []
        for i in range(rings + 1):
            th = math.pi * i / rings
            for k in range(seg):
                a = math.tau * k / seg
                vs.append(at + q @ Vector((math.sin(th) * math.cos(a) * size[0], math.sin(th) * math.sin(a) * size[1], -math.cos(th) * size[2])))
        for i in range(rings):
            for k in range(seg):
                j = (k + 1) % seg
                fs.append((i * seg + k, i * seg + j, (i + 1) * seg + j, (i + 1) * seg + k))
        self.add(vs, fs, col)


def vary(rng, c, k=0.18):
    f = 1 + rng.uniform(-k, k)
    return tuple(max(0.0, min(1.0, x * f * (1 + rng.uniform(-0.05, 0.05)))) for x in c)


def curve(a, b, bow, n=10):
    return [a.lerp(b, t) + bow * math.sin(math.pi * t) for t in (i / (n - 1) for i in range(n))]


def stem(rng, height, spread, foot=0.02):
    a = Vector((rng.uniform(-foot, foot), rng.uniform(-foot, foot), 0))
    b = Vector((rng.uniform(-spread, spread), rng.uniform(-spread, spread), height))
    return curve(a, b, Vector((rng.uniform(-0.012, 0.012), 0, 0)))


def on(pts, t):
    x = t * (len(pts) - 1)
    i = min(int(x), len(pts) - 2)
    return pts[i].lerp(pts[i + 1], x - i), (pts[i + 1] - pts[i]).normalized()


def frond(m, rng, at, tip, lift, col, wide, steps=11):
    """A finely divided leaf: pairs of leaflets, each split again."""
    spine = curve(at, tip, Vector((0, 0, lift)), 9)
    m.tube(spine, 0.0022, 0.0008, col, 4)
    for i in range(1, steps + 1):
        t = i / (steps + 0.4)
        p, d = on(spine, t)
        length = wide * math.sin(math.pi * (0.14 + 0.82 * t))
        for s in (-1, 1):
            out = (Matrix.Rotation(s * rng.uniform(0.85, 1.15), 3, "Y") @ d) * length
            out.y += rng.uniform(-0.3, 0.3) * length
            pin = [p, p + out * 0.5, p + out]
            m.blade(pin, length * 0.05, vary(rng, col))
            for k in range(1, 6):
                q = p + out * k / 5.5
                for s2 in (-1, 1):
                    tw = (Matrix.Rotation(s2 * 0.75, 3, "Y") @ out.normalized()) * length * 0.42 * (1.1 - k / 7)
                    m.blade([q, q + tw * 0.5, q + tw], length * 0.07, vary(rng, col))


def grain(m, rng):
    for i in range(rng.randint(5, 7)):
        h = rng.uniform(0.62, 0.8)
        s = stem(rng, h, 0.075)
        ripe = rng.uniform(0, 1)
        straw = vary(rng, (0.50, 0.42, 0.16) if ripe > 0.35 else (0.33, 0.38, 0.13))
        m.tube(s, 0.0036, 0.0022, straw)
        top, d = on(s, 1.0)
        d = (d + Vector((rng.uniform(-0.18, 0.18), 0, 0))).normalized()
        side = d.cross(Vector((0, 1, 0))).normalized()
        ear = (0.60, 0.42, 0.15)
        for k in range(20):
            p = top + d * (0.0062 * k)
            w = 1.0 - 0.45 * abs(k / 19 - 0.4)
            o = side * (0.0065 if k % 2 else -0.0065) * w + Vector((0, -0.004 if k % 4 < 2 else 0.004, 0))
            m.blob(p + o, (0.0052 * w, 0.005 * w, 0.0118), d + o * 45, vary(rng, ear))
            a = p + o + d * 0.009
            e = a + (d + o * 28 + Vector((rng.uniform(-0.08, 0.08), 0, 0))).normalized() * rng.uniform(0.06, 0.095)
            m.tube([a, a.lerp(e, 0.5), e], 0.0011, 0.0004, vary(rng, (0.66, 0.50, 0.22)), 3)
        for k in range(2):
            p, _ = on(s, rng.uniform(0.15, 0.6))
            way = rng.choice((-1, 1))
            reach = Vector((way * rng.uniform(0.04, 0.085), rng.uniform(-0.03, 0.03), rng.uniform(0.05, 0.16)))
            m.blade(curve(p, p + reach, Vector((0, 0, 0.035)), 9), rng.uniform(0.0035, 0.0055), vary(rng, (0.42, 0.41, 0.15) if ripe > 0.35 else (0.24, 0.33, 0.10)))


def carrot(m, rng):
    green = (0.13, 0.24, 0.06)
    for i in range(7):
        a = Vector((rng.uniform(-0.01, 0.01), rng.uniform(-0.01, 0.01), rng.uniform(0, 0.1)))
        tip = a + Vector((rng.uniform(-0.095, 0.095), rng.uniform(-0.05, 0.05), rng.uniform(0.17, 0.34)))
        frond(m, rng, a, tip, 0.02, vary(rng, green), 0.05)
    for i in range(rng.randint(2, 3)):
        s = stem(rng, rng.uniform(0.72, 0.92), 0.05, 0.01)
        m.tube(s, 0.0042, 0.0026, vary(rng, (0.24, 0.32, 0.11)))
        top, d = on(s, 1.0)
        R = rng.uniform(0.045, 0.062)
        for k in range(34):
            r = math.sqrt((k + 0.5) / 34) * R
            a = k * 2.39996
            e = top + Vector((math.cos(a) * r, math.sin(a) * r, 0.036 - (r / R) ** 2 * 0.012))
            m.tube(curve(top, e, Vector((math.cos(a), math.sin(a), -0.6)) * 0.004, 5), 0.0011, 0.0007, (0.36, 0.42, 0.2), 3)
            for q in range(11):
                b = q * 2.4
                o = Vector((math.cos(b), math.sin(b), 0)) * 0.0078 * math.sqrt(q / 11)
                m.blob(e + o + Vector((0, 0, rng.uniform(0.0, 0.0025))), (0.0021, 0.0021, 0.0014), Vector((0, 0, 1)), vary(rng, (0.86, 0.85, 0.74), 0.12), 5, 3)


def yarrow(m, rng):
    green = (0.15, 0.24, 0.09)
    for i in range(rng.randint(3, 4)):
        s = stem(rng, rng.uniform(0.66, 0.9), 0.06, 0.014)
        m.tube(s, 0.0042, 0.003, vary(rng, (0.26, 0.31, 0.15)))
        for k in range(8):
            t = 0.05 + 0.095 * k + rng.uniform(-0.02, 0.02)
            p, _ = on(s, t)
            way = 1 if k % 2 else -1
            L = 0.11 * (1.1 - t)
            frond(m, rng, p, p + Vector((way * L * rng.uniform(0.5, 0.9), rng.uniform(-0.04, 0.04), L * rng.uniform(0.7, 1.1))), 0.008, vary(rng, green), 0.021, 9)
        top, d = on(s, 0.9)
        level = s[-1].z + 0.02
        for k in range(12):
            a = k * 2.39996
            r = math.sqrt((k + 0.4) / 12) * 0.046
            e = Vector((top.x + math.cos(a) * r, top.y + math.sin(a) * r, level - (r / 0.046) ** 2 * 0.016 + rng.uniform(-0.004, 0.004)))
            m.tube(curve(top, e, Vector((math.cos(a), math.sin(a), 0)) * 0.006, 6), 0.0018, 0.0011, (0.27, 0.32, 0.16), 4)
            for q in range(16):
                b = q * 2.4
                o = Vector((math.cos(b), math.sin(b), 0)) * 0.0135 * math.sqrt(q / 16)
                f = e + o + Vector((0, 0, 0.004 - o.length * 0.2))
                for z in range(5):
                    c = math.tau * z / 5
                    m.blob(f + Vector((math.cos(c), math.sin(c), 0)) * 0.0021, (0.0016, 0.0016, 0.0009), Vector((0, 0, 1)), vary(rng, (0.84, 0.82, 0.75), 0.1), 5, 3)
                m.blob(f + Vector((0, 0, 0.0008)), (0.0011, 0.0011, 0.001), Vector((0, 0, 1)), (0.7, 0.55, 0.2), 5, 3)


def flax(m, rng):
    green = (0.2, 0.3, 0.1)

    def bloom(at, face):
        q = face.normalized().to_track_quat("Z", "Y")
        for k in range(5):
            a = math.tau * k / 5
            d = q @ Vector((math.cos(a), math.sin(a), 0.25))
            t = q @ Vector((-math.sin(a), math.cos(a), 0))
            R = 0.0155
            c = vary(rng, (0.24, 0.38, 0.78), 0.12)
            vs = [at] + [at + d * R * x + t * R * y for x, y in ((0.45, -0.32), (0.85, -0.46), (1.06, -0.2), (1.06, 0.2), (0.85, 0.46), (0.45, 0.32))]
            m.add(vs, [(0, i, i + 1) for i in range(1, 6)], c)
        m.blob(at + face.normalized() * 0.002, (0.0022, 0.0022, 0.002), face, (0.75, 0.72, 0.4), 5, 3)

    for i in range(rng.randint(7, 9)):
        s = stem(rng, rng.uniform(0.62, 0.84), 0.075, 0.022)
        c = vary(rng, green)
        m.tube(s, 0.0026, 0.0015, c, 5)
        for k in range(30):
            p, d = on(s, 0.04 + 0.9 * k / 30)
            a = k * 2.39996
            o = Vector((math.cos(a), math.sin(a) * 0.6, 1.5)).normalized() * rng.uniform(0.022, 0.032)
            m.blade([p, p + o * 0.5, p + o], 0.0021, vary(rng, c))
        for k in range(4):
            p, d = on(s, rng.uniform(0.8, 1.0))
            e = p + Vector((rng.uniform(-0.035, 0.035), rng.uniform(-0.03, 0.03), rng.uniform(0.03, 0.1)))
            m.tube(curve(p, e, Vector((0, 0, 0.006)), 5), 0.0013, 0.0009, c, 4)
            if k < 2:
                bloom(e, Vector((rng.uniform(-0.6, 0.6), -rng.uniform(0.3, 1), rng.uniform(0.2, 0.9))))
            else:
                m.blob(e, (0.0052, 0.0052, 0.006), Vector((0, 0, 1)), vary(rng, (0.46, 0.4, 0.18)), 7, 5)


def render(kind):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    m = Mesh()
    for i in range(4):
        one = Mesh()
        globals()[kind](one, random.Random("%s%d" % (kind, i)))
        k = len(m.v)
        tip = 0.4 if kind in ("carrot", "yarrow") else 0.0      # seen a little from above: the flat flower heads open
        m.v += [(x + (i - 1.5) * 0.25, y, z + y * tip) for x, y, z in one.v]
        m.f += [tuple(j + k for j in f) for f in one.f]
        m.c += one.c
    me = bpy.data.meshes.new(kind)
    me.from_pydata(m.v, [], m.f)
    col = me.color_attributes.new("Col", "FLOAT_COLOR", "CORNER")
    col.data.foreach_set("color", np.array([(*c, 1.0) for c, f in zip(m.c, m.f) for _ in f], dtype=np.float32).ravel())
    mat = bpy.data.materials.new(kind)
    mat.use_nodes = True
    nt = mat.node_tree
    b = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    a = nt.nodes.new("ShaderNodeAttribute")
    a.attribute_name = "Col"
    nt.links.new(a.outputs["Color"], b.inputs["Base Color"])
    b.inputs["Roughness"].default_value = 0.9
    me.materials.append(mat)
    ob = bpy.data.objects.new(kind, me)
    sc = bpy.context.scene
    sc.collection.objects.link(ob)
    w = bpy.data.worlds.new("w")
    sc.world = w
    w.use_nodes = True
    bg = next(n for n in w.node_tree.nodes if n.type == "BACKGROUND")
    bg.inputs[0].default_value = (1, 1, 1, 1)
    bg.inputs[1].default_value = 0.85
    sun = bpy.data.objects.new("s", bpy.data.lights.new("s", "SUN"))
    sun.data.energy = 1.2
    sun.data.angle = 0.6
    sun.rotation_euler = (0.7, 0.25, 0)
    sc.collection.objects.link(sun)
    cam = bpy.data.objects.new("c", bpy.data.cameras.new("c"))
    cam.data.type = "ORTHO"
    cam.data.ortho_scale = 1.0
    cam.location = (0, -3, 0.5)
    cam.rotation_euler = (math.pi / 2, 0, 0)
    sc.collection.objects.link(cam)
    sc.camera = cam
    sc.render.engine = "CYCLES"
    sc.cycles.samples = 48
    sc.render.film_transparent = True
    sc.render.resolution_x = sc.render.resolution_y = N
    sc.view_settings.view_transform = "Standard"
    tmp = os.path.join(bpy.app.tempdir, kind + ".png")
    sc.render.filepath = tmp
    bpy.ops.render.render(write_still=True)
    px = read(tmp)
    return px


def read(path):
    im = bpy.data.images.load(path)
    im.alpha_mode = "STRAIGHT"
    w, h = im.size
    px = np.empty(w * h * 4, np.float32)
    im.pixels.foreach_get(px)
    return px.reshape(h, w, 4)            # row 0 at the bottom


def keyed(path):
    """Magenta out: how much of the backdrop a pixel holds is how far red and blue both stand over green."""
    px = read(path)
    back = np.median(px[-20:, :, :3].reshape(-1, 3), axis=0)
    full = min(back[0], back[2]) - back[1]
    k = np.clip((np.minimum(px[..., 0], px[..., 2]) - px[..., 1]) / full, 0, 1)
    k = np.where(k < 0.06, 0, k)
    a = 1 - k
    rgb = (px[..., :3] - back * k[..., None]) / np.maximum(a, 0.08)[..., None]
    if "flax" not in path:
        rgb[..., 2] = np.minimum(rgb[..., 2], np.maximum(rgb[..., 1], 0))
        edge = k > 0                                            # a half-clear rim takes no more red than dry straw has
        rgb[..., 0] = np.where(edge, np.minimum(rgb[..., 0], np.maximum(rgb[..., 1], 0) * 1.15), rgb[..., 0])
    out = np.dstack([np.clip(rgb, 0, 1), np.clip((a - 0.12) / 0.75, 0, 1)])
    return out


def columns(px):
    """Each plant in the middle of its own quarter, its foot on the bottom edge."""
    a = px[..., 3] > 0.3
    n = px.shape[0]
    fill = a.sum(0)
    cuts = [0]
    for i in range(1, 4):
        lo, hi = int(n * (i / 4 - 0.07)), int(n * (i / 4 + 0.07))
        cuts.append(lo + int(np.argmin(np.convolve(fill, np.ones(9), "same")[lo:hi])))
    cuts.append(n)
    out = np.zeros((N, N, 4), np.float32)
    for i in range(4):
        part = px[:, cuts[i]:cuts[i + 1]]
        rows = np.where((part[..., 3] > 0.3).any(1))[0]
        cols = np.where((part[..., 3] > 0.3).any(0))[0]
        part = part[rows[0]:rows[-1] + 1, cols[0]:cols[-1] + 1]
        s = min((N - 8) / part.shape[0], (N // 4 - 8) / part.shape[1])
        h, w = int(part.shape[0] * s), int(part.shape[1] * s)
        yy = np.clip((np.arange(h) + 0.5) / s - 0.5, 0, part.shape[0] - 1.001)
        xx = np.clip((np.arange(w) + 0.5) / s - 0.5, 0, part.shape[1] - 1.001)
        y0, x0 = yy.astype(int), xx.astype(int)
        fy, fx = (yy - y0)[:, None, None], (xx - x0)[None, :, None]
        g = lambda dy, dx: part[np.minimum(y0 + dy, part.shape[0] - 1)][:, np.minimum(x0 + dx, part.shape[1] - 1)]
        r = (g(0, 0) * (1 - fx) + g(0, 1) * fx) * (1 - fy) + (g(1, 0) * (1 - fx) + g(1, 1) * fx) * fy
        x = i * N // 4 + (N // 4 - w) // 2
        out[0:h, x:x + w] = r
    return out


def bleed(px, times=24):
    """Leaf colour spread under the clear part, so far mip levels do not turn dark or pink at the edges."""
    rgb, a = px[..., :3].copy(), (px[..., 3] > 0.35).astype(np.float32)
    known = a.copy()
    mean = (rgb * a[..., None]).sum((0, 1)) / a.sum()
    col = rgb * known[..., None]
    for _ in range(times):
        s, w = np.zeros_like(col), np.zeros_like(known)
        for dy, dx in ((0, 1), (0, -1), (1, 0), (-1, 0), (1, 1), (-1, -1), (1, -1), (-1, 1)):
            s += np.roll(col * known[..., None], (dy, dx), (0, 1))
            w += np.roll(known, (dy, dx), (0, 1))
        new = (known < 0.5) & (w > 0)
        col[new] = s[new] / w[new][:, None]
        known[new] = 1
    col[known < 0.5] = mean
    px[..., :3] = col
    return px


def write(kind, px):
    im = bpy.data.images.new("out", N, N, alpha=True)
    im.alpha_mode = "STRAIGHT"
    im.pixels.foreach_set(px.astype(np.float32).ravel())
    im.filepath_raw = os.path.join(OUT, "T_Wild_%s_D.png" % kind)
    im.file_format = "PNG"
    im.save()
    print("CARDS", kind, "cover %.2f" % (px[..., 3] > 0.4).mean())


for kind in (sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []) or KINDS:
    photo = os.path.join(SRC, "wb_plant_%s.png" % kind)
    write(kind, bleed(columns(keyed(photo) if os.path.exists(photo) else render(kind))))
