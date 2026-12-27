"""What the story leaves lying about: sled, bundle, effigy, bones, drawing, cairn, cradle (world/story_mark.gd).

    blender --factory-startup -b --python tools/blender/gen_story_props.py [-- sled bones ...]

Solid things are distance fields meshed with OpenVDB (skulls, bones, bundles, stones), hides are folded sheets. Y is up,
metres. Surfaces carry only a material name and shade baked into the vertex colours; the game puts its own triplanar
materials on them. Out: assets/models/story/SM_Story_<kind>.gltf
"""
import bpy, hashlib, json, os, sys
import numpy as np
import openvdb as vdb
from mathutils import Vector
from mathutils.bvhtree import BVHTree

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT = os.path.join(ROOT, "assets", "models", "story")
A = lambda *v: np.array(v, float)


def step(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def noise(p, freq, seed=0):
    q = p * freq + 57.3
    i = np.floor(q).astype(np.int64)
    f = q - i
    f = f * f * (3 - 2 * f)
    r = 0
    for c in range(8):
        o = np.array([c & 1, c >> 1 & 1, c >> 2 & 1])
        k = i + o
        h = (k[..., 0] * 73856093 ^ k[..., 1] * 19349663 ^ k[..., 2] * 83492791 ^ seed * 2654435) & 0xffffffff
        h = (h * 1103515245 + 12345) & 0x7fffffff
        r = r + np.prod(np.where(o == 1, f, 1 - f), -1) * (h % 10007) / 10007
    return r - .5


def rot(axis, a):
    axis = np.array(axis, float) / np.linalg.norm(axis)
    K = np.array([[0, -axis[2], axis[1]], [axis[2], 0, -axis[0]], [-axis[1], axis[0], 0]])
    return np.eye(3) + np.sin(a) * K + (1 - np.cos(a)) * K @ K


# ---------------------------------------------------------------- distance fields

def ell(c, r):
    c, r = np.array(c), np.array(r)
    return lambda p: (np.linalg.norm((p - c) / r, axis=-1) - 1) * r.min()


def cap(a, b, ra, rb=None):
    a, b, rb = np.array(a, float), np.array(b, float), ra if rb is None else rb

    def f(p):
        t = np.clip(((p - a) @ (b - a)) / max((b - a) @ (b - a), 1e-9), 0, 1)
        return np.linalg.norm(p - a - t[..., None] * (b - a), axis=-1) - ra - t * (rb - ra)
    return f


def add(k, *fs):
    def f(p):
        d = fs[0](p)
        for g in fs[1:]:
            e = g(p)
            h = np.maximum(k - np.abs(d - e), 0) / k
            d = np.minimum(d, e) - h * h * k / 4
        return d
    return f


def cut(k, a, *fs):
    def f(p):
        d = a(p)
        for g in fs:
            e = -g(p)
            h = np.maximum(k - np.abs(d - e), 0) / k
            d = np.maximum(d, e) + h * h * k / 4
        return d
    return f


def solid(f, lo, hi, vox, tris):
    n = np.ceil((np.array(hi) - lo) / vox).astype(int) + 1
    g = np.stack(np.meshgrid(*[lo[i] + vox * np.arange(n[i]) for i in range(3)], indexing="ij"), -1)
    grid = vdb.FloatGrid()
    grid.background = 1.0
    grid.copyFromArray(f(g).astype(np.float32))
    v, t, q = grid.convertToPolygons(0.0, 0.0)
    v = v * vox + np.array(lo)
    F = np.concatenate([t.reshape(-1, 3), q[:, [0, 1, 2]], q[:, [0, 2, 3]]]).astype(int)
    c = v[F]
    nn = np.cross(c[:, 1] - c[:, 0], c[:, 2] - c[:, 0])
    if (np.einsum("ij,ij->i", c.mean(1) - v.mean(0), nn)).sum() < 0:
        F = F[:, ::-1]
    return reduce(v, F, tris)


def reduce(v, F, tris):
    if len(F) <= tris:
        return v, F
    me = bpy.data.meshes.new("m")
    me.from_pydata(v.tolist(), [], F.tolist())
    ob = bpy.data.objects.new("m", me)
    bpy.context.collection.objects.link(ob)
    m = ob.modifiers.new("d", "DECIMATE")
    m.ratio, m.use_collapse_triangulate = tris / len(F), True
    e = ob.evaluated_get(bpy.context.evaluated_depsgraph_get()).to_mesh()
    e.calc_loop_triangles()
    V = np.array([x.co[:] for x in e.vertices])
    T = np.array([x.vertices[:] for x in e.loop_triangles])
    bpy.data.objects.remove(ob)
    return V, T


# ---------------------------------------------------------------- made shapes

def tube(pts, r0, r1=None, n=7, rough=0.0, seed=1, sub=1):
    """A branch, a cord, a rib: round section along points, closed ends."""
    pts = np.array(pts, float)
    if sub > 1:                                              # catmull-rom
        q = np.concatenate([[2 * pts[0] - pts[1]], pts, [2 * pts[-1] - pts[-2]]])
        out = []
        for i in range(1, len(q) - 2):
            for t in np.arange(sub) / sub:
                a, b, c, d = q[i - 1:i + 3]
                out.append(.5 * (2 * b + (c - a) * t + (2 * a - 5 * b + 4 * c - d) * t * t + (3 * b - a - 3 * c + d) * t ** 3))
        pts = np.array(out + [pts[-1]])
    r1 = r0 if r1 is None else r1
    tan = np.gradient(pts, axis=0)
    tan /= np.linalg.norm(tan, axis=1, keepdims=True)
    x = np.cross(tan[0], A(.3, .9, .2))
    V, F, m = [], [], len(pts)
    for i in range(m):
        x = x - tan[i] * (x @ tan[i])
        x /= np.linalg.norm(x)
        y = np.cross(tan[i], x)
        a = np.arange(n) / n * 2 * np.pi
        r = r0 + (r1 - r0) * i / max(m - 1, 1)
        ring = pts[i] + (np.cos(a)[:, None] * x + np.sin(a)[:, None] * y) * r
        ring += (ring - pts[i]) * noise(ring, 9 / max(r0 * 14, .2), seed)[:, None] * rough * 2
        V.append(ring)
    V = np.concatenate(V + [pts[:1] - tan[:1] * r0 * .3, pts[-1:] + tan[-1:] * r1 * .3])
    for i in range(m - 1):
        for k in range(n):
            a, b = i * n + k, i * n + (k + 1) % n
            F += [[a, b, a + n], [b, b + n, a + n]]
    for k in range(n):
        F += [[(k + 1) % n, k, m * n], [(m - 1) * n + k, (m - 1) * n + (k + 1) % n, m * n + 1]]
    F = np.array(F)
    return V, F


def branch(a, b, r0, r1, seed, bend=.03):
    a, b = np.array(a, float), np.array(b, float)
    rng = np.random.default_rng(seed)
    n = max(4, int(np.linalg.norm(b - a) / .22))
    p = a + (b - a) * np.linspace(0, 1, n)[:, None]
    p[1:-1] += rng.normal(0, bend, (n - 2, 3)) * min(1, np.linalg.norm(b - a))
    return tube(p, r0, r1, 8, .16, seed, 2)


def lash(c, axis, r, turns, width, thick, seed=1):
    """Sinew wound round a pole."""
    axis = np.array(axis, float) / np.linalg.norm(axis)
    x = np.cross(axis, A(.31, .2, .93))
    x /= np.linalg.norm(x)
    y = np.cross(axis, x)
    a = np.linspace(0, turns * 2 * np.pi, turns * 10)
    rng = np.random.default_rng(seed)
    p = np.array(c) + (np.cos(a)[:, None] * x + np.sin(a)[:, None] * y) * (r + rng.uniform(0, thick * .5, len(a)))[:, None]
    p += axis * ((a / a[-1] - .5) * width + np.sin(a * 1.7) * thick * .5)[:, None]
    return tube(p, thick, n=5)


def sheet(f, nu, nv, thick=.006):
    """A hide: f(u, v) in 0..1 -> point; two faces and an edge."""
    u, v = np.meshgrid(np.linspace(0, 1, nu), np.linspace(0, 1, nv), indexing="ij")
    P = f(u, v)
    n = np.cross(np.gradient(P, axis=0), np.gradient(P, axis=1))
    n /= np.maximum(np.linalg.norm(n, axis=-1, keepdims=True), 1e-9)
    V = np.concatenate([(P + n * thick / 2).reshape(-1, 3), (P - n * thick / 2).reshape(-1, 3)])
    q, o = np.arange(nu * nv).reshape(nu, nv), nu * nv
    a, b, c, d = (x.ravel() for x in (q[:-1, :-1], q[1:, :-1], q[:-1, 1:], q[1:, 1:]))
    F = [np.stack([a, b, c], 1), np.stack([b, d, c], 1), np.stack([a, c, b], 1) + o, np.stack([b, c, d], 1) + o]
    for e in (q[:, 0][::-1], q[:, -1], q[0], q[-1][::-1]):
        F += [np.stack([e[:-1], e[:-1] + o, e[1:]], 1), np.stack([e[1:], e[:-1] + o, e[1:] + o], 1)]
    return V, np.concatenate(F)


def rag(top, w, h, seed, bow=.05):
    """A torn strip hanging from `top`."""
    rng = np.random.default_rng(seed)
    ph, tw = rng.uniform(0, 6, 3), rng.uniform(-.7, .7)

    def f(u, v):
        edge = 1 - .55 * v ** 2 + .22 * noise(np.stack([u * 2, v * 7, 0 * u], -1), 1, seed)
        x = (u - .5) * w * edge
        y = -v * h * (1 - .22 * np.abs(np.sin(u * 5 + ph[0])) * step(.7, 1, v))
        z = bow * np.sin(v * 4 + ph[1]) * v + .018 * np.sin(u * 7 + v * 5 + ph[2])
        c, s = np.cos(tw * v), np.sin(tw * v)
        return np.array(top) + np.stack([x * c - z * s, y, x * s + z * c], -1)
    return sheet(f, 7, 14, .005)


def place(m, at=(0, 0, 0), R=np.eye(3), k=1.0):
    return m[0] @ (np.array(R).T * k) + np.array(at), m[1]


def rock(size, seed, tris=320, planes=13, front=None):
    """A field stone: broken planes, worn edges. The seed decides the shape."""
    rng = np.random.default_rng(seed)
    n = rng.normal(0, 1, (planes, 3))
    n /= np.linalg.norm(n, axis=1, keepdims=True)
    h = rng.uniform(.70, .98, planes)
    if front is not None:
        n[0], h[0] = A(0, 0, 1), front
        clash = n[:, 2] > .55
        clash[0] = False
        n[clash, 2] *= -1
    size = np.array(size, float) / 2

    def f(p):
        q = p / size
        d = np.linalg.norm(q, axis=-1) - 1.08
        for a, b in zip(n, h):
            e = q @ a - b
            k = np.maximum(.14 - np.abs(d - e), 0) / .14
            d = np.maximum(d, e) + k * k * .035
        s = size.min()
        rough = 1.0 if front is None else 1 - .75 * step(.3, .6, q[..., 2])
        return d * s + (noise(p, 1.6 / s, seed) * .16 + noise(p, 4.5 / s, seed + 1) * .06) * s * rough
    big = size * 1.25
    return solid(f, -big, big, big.max() / 24, tris)


# ---------------------------------------------------------------- bone

def skull(jaw=True, tris=1500):
    m = lambda x: [x, x * A(-1, 1, 1)]
    f = add(.03, ell((0, .02, -.02), (.071, .076, .092)), ell((0, -.034, .040), (.046, .052, .046)))
    f = add(.014, f, cap((-.040, .010, .066), (.040, .010, .066), .011),
            *[cap(a, b, .009) for a, b in zip(m(A(.045, -.032, .062)), m(A(.066, -.020, -.005)))],
            cap((-.022, -.074, .066), (.022, -.074, .066), .013))
    f = cut(.010, f, *[ell(c, (.0205, .0175, .034)) for c in m(A(.029, -.013, .078))], ell((0, -.043, .092), (.011, .017, .022)),
            *[ell(c, (.017, .030, .032)) for c in m(A(.083, -.004, .036))], ell((0, -.085, -.02), (.040, .035, .055)))
    for k in range(-4, 5):
        x = k * .0078
        f = add(.004, f, cap((x, -.082, .076 - 5 * x * x), (x, -.092, .077 - 5 * x * x), .0042))
    if jaw:
        j = [A(.058, -.040, -.006), A(.054, -.088, .004), A(.030, -.117, .052), A(0, -.121, .070)]
        for s in (1, -1):
            q = [p * A(s, 1, 1) for p in j]
            f = add(.012, f, *[cap(a, b, .010, .012) for a, b in zip(q, q[1:])])
        for k in range(-4, 5):
            x = k * .0074
            f = add(.004, f, cap((x, -.110, .073 - 6 * x * x), (x, -.101, .075 - 6 * x * x), .0040))
    g = lambda p: f(p) + noise(p, 70, 3) * .003
    return solid(g, A(-.09, -.15, -.13), A(.09, .115, .115), .0034, tris)


def horned():
    """An old bull's skull with its horn cores."""
    f = add(.07, ell((0, .02, -.02), (.125, .105, .12)), cap((0, -.03, .06), (0, -.20, .30), .088, .054), cap((-.11, .06, -.05), (.11, .06, -.05), .055))
    f = add(.02, f, *[cap((s * .085, .012, .085), (s * .118, -.02, .02), .022) for s in (-1, 1)], *[cap((s * .05, -.10, .14), (s * .085, -.04, .05), .020) for s in (-1, 1)])
    f = cut(.018, f, *[ell((s * .108, -.028, .072), (.034, .034, .036)) for s in (-1, 1)], ell((0, -.185, .335), (.030, .050, .055)), ell((0, -.20, .08), (.055, .09, .14)))
    for s in (-1, 1):
        f = add(.006, f, *[cap((s * (.050 - .003 * k), -.13 - .017 * k, .10 + .028 * k), (s * (.050 - .003 * k), -.165 - .017 * k, .11 + .028 * k), .010) for k in range(6)])
    g = lambda p: f(p) + noise(p, 30, 3) * .006 + noise(p * A(6, 1, 1), 14, 5) * .004
    bone = solid(g, A(-.21, -.33, -.18), A(.21, .16, .42), .0065, 7000)
    horns = []
    for s in (-1, 1):
        p = [A(.13, .07, -.05), A(.27, .08, -.06), A(.41, .14, -.03), A(.50, .27, .03), A(.51, .42, .07), A(.47, .54, .08)]
        horns.append(tube([q * A(s, 1, 1) for q in p], .056, .007, 10, .10, 4, 4))
    return bone, horns


def longbone(l, r, seed):
    rng = np.random.default_rng(seed)
    b = rng.uniform(-.05, .05) * l
    f = add(r * 1.6, cap((-l / 2, 0, 0), (0, b, 0), r * 1.0, r * .8), cap((0, b, 0), (l / 2, 0, 0), r * .8, r),
            *[ell((s * l / 2, 0, z * r * .85), (r * 1.25, r * 1.2, r * 1.1)) for s in (-1, 1) for z in (-1, 1)])
    g = lambda p: f(p) + noise(p, 8 / r * .1, seed) * r * .15
    e = A(l / 2 + r * 2, r * 2.4 + abs(b), r * 2.6)
    return solid(g, -e, e, r * .42, 260)


def rib(r, seed):
    rng = np.random.default_rng(seed)
    a = np.linspace(.1, 2.5, 8)
    return tube(np.stack([np.cos(a) * r, np.sin(a) * r * .8, np.sin(a * 1.4) * r * .12], 1), r * .055, r * .035, 6, .15, seed, 2)


# ---------------------------------------------------------------- hides

def roll(l, r, bands, seed, tris=1500):
    """A hide rolled up and tied: folds along it, waists where the cord bites, a spiral at the ends."""
    def f(p):
        x, y, z = p[..., 0], p[..., 1], p[..., 2]
        a, d = np.arctan2(y, z), np.hypot(y * 1.06, z)
        rr = r * (1 + .10 * noise(np.stack([np.cos(a), np.sin(a), x / r * .5], -1), 1.7, seed) + .035 * np.sin(a * 7 + noise(p, 3 / r, seed) * 3))
        for b in bands:
            rr = rr - r * .24 * np.exp(-((x - b) / (r * .26)) ** 2)
        rr = rr * (1 - .18 * step(l * .40, l * .5, np.abs(x)))
        body = np.maximum(d - rr, np.abs(x) - l / 2 - .02 * noise(p, 4 / r, seed + 2))
        groove = np.abs(((d / r * 3.2 + a / (2 * np.pi)) % 1) - .5) * 2
        return body * .8 + r * .13 * step(.35, 0, groove) * step(l * .42, l * .47, np.abs(x)) * (d < rr * .93)
    e = A(l / 2 + .04, r * 1.35, r * 1.35)
    return solid(f, -e, e, r / 13, tris)


def tied(l, r, bands, seed, hide="hide", tris=1500):
    out = [(hide, roll(l, r, bands, seed, tris))]
    for i, b in enumerate(bands):
        out.append(("cord", lash((b, 0, 0), (1, 0, 0), r * .80, 3, r * .22, .008, seed + i)))
    return out


def tufts(g, n, long, seed, lean=(0, -1, 0)):
    """Guard hairs standing off a fur: slim locks bent along `lean`."""
    rng = np.random.default_rng(seed)
    P, F = g
    c = np.cross(P[F[:, 1]] - P[F[:, 0]], P[F[:, 2]] - P[F[:, 0]])
    area = np.linalg.norm(c, axis=1)
    k = rng.choice(len(F), n, p=area / area.sum())
    N = c[k] / np.maximum(area[k], 1e-12)[:, None]
    w = rng.dirichlet((1, 1, 1), n)
    a = (P[F[k]] * w[..., None]).sum(1) - N * .003
    d = np.array(lean, float) + rng.normal(0, .35, (n, 3))
    d = d - N * (d * N).sum(1, keepdims=True)
    d = d / np.maximum(np.linalg.norm(d, axis=1, keepdims=True), 1e-6)
    s = np.cross(d, N)
    l = (long * rng.uniform(.6, 1.3, n))[:, None]
    q = [a - s * l * .17, a + s * l * .17, a + d * l * .55 + N * l * .20 - s * l * .10, a + d * l * .55 + N * l * .20 + s * l * .10, a + d * l + N * l * .16]
    V = np.stack(q, 1).reshape(-1, 3)
    o = np.arange(n)[:, None] * 5
    T = np.concatenate([o + [0, 1, 2], o + [1, 3, 2], o + [2, 3, 4]])
    e = np.cross(V[T[:, 1]] - V[T[:, 0]], V[T[:, 2]] - V[T[:, 0]])
    bad = (e * np.tile(N, (3, 1))).sum(1) < 0
    T[bad] = T[bad][:, ::-1]
    return V, T


def moved(parts, at=(0, 0, 0), R=np.eye(3), k=1.0):
    return [(m, place(g, at, R, k)) for m, g in parts]


# ---------------------------------------------------------------- the things themselves

def sled():
    o = []
    # one runner whole, the other snapped
    whole = [A(.40, .06, -1.35), A(.41, .05, -.6), A(.39, .06, .3), A(.37, .13, .95), A(.34, .34, 1.28), A(.31, .56, 1.36)]
    o.append(("log", tube(whole, .050, .034, 9, .14, 3, 4)))
    o.append(("log", tube([A(-.40, .06, -1.35), A(-.41, .05, -.6), A(-.39, .05, .20), A(-.40, .10, .52)], .050, .045, 9, .14, 5, 4)))
    o.append(("log", tube([A(-.55, .04, .62), A(-.62, .05, 1.0), A(-.66, .20, 1.36), A(-.66, .40, 1.46)], .045, .032, 9, .14, 6, 4)))
    for k in range(6):                                                   # splinters of the break
        a = k * 1.05
        o.append(("wood", tube([A(-.40, .10, .50), A(-.40 + .03 * np.cos(a), .115 + .03 * np.sin(a), .60 + .02 * (k % 3))], .014, .002, 5)))
        o.append(("wood", tube([A(-.55, .045, .64), A(-.545 + .025 * np.cos(a), .05 + .02 * np.sin(a), .55 - .02 * (k % 3))], .014, .002, 5)))
    for k, z in enumerate((-1.12, -.70, -.28, .14)):
        o.append(("log", branch((-.54, .13, z), (.54, .135, z + .03), .030, .025, 20 + k, .015)))
        for s in (-1, 1):
            o.append(("cord", lash((s * .40, .095, z + .015), (.6, .2, .8), .062, 3, .06, .009, k)))
    o.append(("log", branch((-.10, .06, .80), (.62, .17, .62), .028, .022, 31, .03)))
    # the load: three rolls under a tied hide, one gone
    o += moved(tied(.86, .155, (-.22, .22), 11, "fur"), (.05, .30, -.98), rot((0, 1, 0), .08))
    o += moved(tied(.80, .140, (-.20, .20), 12), (-.02, .29, -.60), rot((0, 1, 0), -.10))
    o += moved(tied(.74, .135, (-.18, .20), 13), (.03, .50, -.80), rot((0, 1, 0), .22))
    for x in (-.24, .26):
        o.append(("cord", tube([A(x, .13, -1.22), A(x, .42, -1.14), A(x, .645, -.80), A(x, .43, -.42), A(x, .13, -.30)], .010, n=5, sub=5)))

    def spill(u, v):
        x, z = .56 + u * 1.0, -.35 + v * 1.05
        p = np.stack([x, 0 * x, z], -1)
        r = np.hypot(u - .5, v - .5) * 2
        x = x + .14 * noise(p, 3, 7) * step(.5, 1, r)
        z = z + .18 * noise(p, 3, 8) * step(.5, 1, r)
        y = .015 + np.maximum(0, noise(p, 4.5, 9) + .12) * .20 + .25 * step(.35, 0, u) * step(1, .4, v)
        return np.stack([x, y, z], -1)
    o.append(("hide", sheet(spill, 26, 26, .012)))
    o.append(("cord", tube([A(.34, .36, 1.28), A(.20, .10, 1.55), A(-.05, .015, 1.45), A(-.25, .012, 1.75), A(.1, .012, 1.95), A(.3, .012, 1.75)], .011, n=5, sub=6)))
    return o


def bundle():
    o = moved(tied(.84, .165, (-.23, .22), 21, "hide", 2200), (0, .155, -.05), rot((0, 1, 0), .1))
    o += moved(tied(.70, .100, (-.16, .18), 22, "fur"), (.03, .37, -.03), rot((0, 1, 0), -.16) @ rot((0, 0, 1), .05))
    o.append(("wood", branch((-.55, .10, .22), (.50, .13, .16), .017, .013, 5, .01)))        # a spear shaft tied alongside
    o.append(("stone", place(rock((.05, .022, .15), 9, 120), (-.63, .10, .225), rot((0, 1, 0), 1.57))))
    o.append(("cord", lash((-.54, .10, .22), (1, 0, 0), .020, 4, .05, .005)))

    def flap(u, v):
        x = -.34 + u * .62
        y = .235 - v * .22 + .02 * np.sin(u * 9) * v
        z = .10 + .13 * np.sin(np.minimum(v * 1.9, 1.5)) + .09 * step(.75, 1, v) + .02 * np.sin(u * 13 + 2) * v
        return np.stack([x + .05 * noise(np.stack([u, v, 0 * u], -1), 5, 3) * v, np.maximum(y, .012), z], -1)
    o.append(("hide", sheet(flap, 20, 12, .010)))
    for k, (x, z, l) in enumerate(((.36, .30, .20), (.20, .36, .16))):
        o.append(("bone", place(longbone(l, .014, 40 + k), (x, .02, z), rot((0, 1, 0), .6 + k))))
    return o


def bones():
    rng = np.random.default_rng(6)
    o, sk, bare = [], skull(), skull(False)
    for g, at, yaw, tip, roll_ in ((sk, (-.42, .118, .10), .35, .10, .12), (bare, (.02, .090, .26), -.5, -.25, -.3), (sk, (.46, .110, .02), .95, .45, .5), (bare, (.12, .080, -.36), 2.4, .1, 1.3)):
        o.append(("bone", place(g, at, rot((0, 1, 0), yaw) @ rot((1, 0, 0), tip) @ rot((0, 0, 1), roll_), 1.08)))
    for k in range(13):
        a, r = rng.uniform(0, 6.28), rng.uniform(.15, .75)
        at = A(np.cos(a) * r, .028 + .018 * (k % 4), np.sin(a) * r * .8)
        o.append(("bone", place(longbone(rng.uniform(.22, .42), rng.uniform(.012, .018), 60 + k), at, rot((0, 1, 0), rng.uniform(0, 6.28)) @ rot((0, 0, 1), rng.uniform(-.09, .09)))))
    for k in range(9):                                       # a rib cage still half together
        o.append(("bone", place(rib(.15 - .004 * abs(k - 4), 80 + k), (-.36 + .052 * k, .0, -.30 + .01 * (k % 2)), rot((0, 1, 0), 1.45 + rng.uniform(-.12, .12)) @ rot((1, 0, 0), rng.uniform(-.1, .1)))))
    for k in range(12):
        a, r = rng.uniform(0, 6.28), rng.uniform(.1, .8)
        o.append(("bone", place(rock((.035, .025, .045), 90 + k % 4, 60), (np.cos(a) * r, .010, np.sin(a) * r * .8), rot((0, 1, 0), a))))
    return o


def stack(rings, seed, base):
    rng = np.random.default_rng(seed)
    o, y = [], 0.0
    for i, (n, r, sz) in enumerate(rings):
        for k in range(n):
            a = 2 * np.pi * k / n + i * .5 + rng.uniform(-.12, .12)
            s = np.array(sz) * rng.uniform(.88, 1.16, 3)
            R = rot((0, 1, 0), -a + np.pi / 2) @ rot((1, 0, 0), -.16 * (r > 0) + rng.uniform(-.07, .07)) @ rot((0, 0, 1), rng.uniform(-.08, .08))
            o.append(("stone", place(rock(s, base + i * 20 + k), (np.cos(a) * r, y + sz[1] * .42, np.sin(a) * r), R)))
        y += sz[1] * .74
    return o


def cairn():
    o = stack([(8, .43, (.36, .24, .32)), (6, .31, (.33, .21, .30)), (5, .20, (.30, .19, .27)), (3, .11, (.26, .17, .24)), (1, 0, (.26, .15, .22)), (1, 0, (.15, .20, .13))], 3, 100)
    o += [("stone", place(rock((.5, .5, .5), 180), (0, .22, 0)))]
    rng = np.random.default_rng(2)
    for k in range(7):
        a = rng.uniform(0, 6.28)
        o.append(("stone", place(rock((.12, .08, .10), 190 + k, 90), (np.cos(a) * .72, .02, np.sin(a) * .72))))
    o.append(("cord", tube([A(.02, .80, .10), A(.05, .72, .16), A(.03, .62, .235), A(.05, .55, .27)], .006, n=5, sub=4)))
    o.append(("bone", place(longbone(.12, .010, 5), (.05, .50, .285), rot((0, 0, 1), 1.4))))
    return o


def paint_drawing(path):
    """Ochre and soot on the stone: five small ones walking to one that is larger, the three fires, hands."""
    W, H = 1024, 1024
    x, y = np.meshgrid(np.arange(W) / W, np.arange(H) / H)
    p = np.stack([x, y, 0 * x], -1)
    px, py = x + noise(p, 26, 1) * .006, y + noise(p, 26, 2) * .006
    red, black, white = (np.zeros((H, W)) for _ in range(3))

    def seg(m, a, b, r0, r1=None):
        r1 = r0 if r1 is None else r1
        a, b = np.array(a), np.array(b)
        t = np.clip(((px - a[0]) * (b - a)[0] + (py - a[1]) * (b - a)[1]) / ((b - a) @ (b - a) + 1e-9), 0, 1)
        d = np.hypot(px - a[0] - t * (b - a)[0], py - a[1] - t * (b - a)[1]) - r0 - t * (r1 - r0)
        np.maximum(m, step(.004, -.003, d), out=m)

    for k in range(5):
        cx, cy, h = .12 + .105 * k, .66 - .012 * (k % 2), .13 if k != 3 else .085      # the fourth is a child
        seg(red, (cx, cy - h * .95), (cx + .001, cy - h * .95), .016 * h / .13)
        seg(red, (cx, cy - h * .72), (cx, cy - h * .25), .013 * h / .13, .010)
        for s in (-1, 1):
            seg(red, (cx, cy - h * .28), (cx + s * h * .20 + .008, cy + h * .22), .008, .005)
            seg(red, (cx, cy - h * .66), (cx + s * h * .24 + .01, cy - h * (.36 if s < 0 else .55)), .006, .004)
        if k in (0, 2):
            seg(red, (cx + .035, cy - h * 1.35), (cx + .045, cy + h * .2), .0032)
    cx, cy = .78, .70                                                                    # the large one, horned
    seg(black, (cx, cy - .34), (cx, cy - .13), .050, .036)
    seg(black, (cx, cy - .425), (cx, cy - .41), .034)
    for s in (-1, 1):
        seg(black, (cx, cy - .13), (cx + s * .055, cy + .04), .026, .013)
        seg(black, (cx + s * .03, cy - .33), (cx + s * .125, cy - .24), .018, .012)
        seg(black, (cx + s * .125, cy - .24), (cx + s * .150, cy - .36), .012, .008)
        seg(black, (cx + s * .02, cy - .445), (cx + s * .085, cy - .49), .011, .008)
        seg(black, (cx + s * .085, cy - .49), (cx + s * .10, cy - .565), .008, .003)
        seg(white, (cx + s * .014, cy - .42), (cx + s * .015, cy - .419), .005)
    for k in range(3):                                                                   # three fires
        fx, fy = .20 + .13 * k, .36
        for q in (-1, 0, 1):
            seg(red, (fx + q * .018, fy), (fx + q * .010 + .006, fy - .055 - .035 * (q == 0)), .010, .002)
        seg(black, (fx - .035, fy + .012), (fx + .035, fy + .010), .006)
    for hx, hy, s in ((.10, .86, 1), (.42, .87, -1)):                                    # hands, blown round
        hand = np.zeros((H, W))
        seg(hand, (hx, hy), (hx, hy + .02), .030)
        for q in range(4):
            a = -.36 + .24 * q
            seg(hand, (hx + np.sin(a) * .03, hy - np.cos(a) * .02), (hx + np.sin(a) * .085, hy - np.cos(a) * .085), .009, .006)
        seg(hand, (hx + s * .02, hy + .01), (hx + s * .072, hy - .018), .010, .006)
        halo = np.exp(-(((px - hx) ** 2 + (py - hy + .02) ** 2) / .0085) ** 1.6)
        red = np.maximum(red, halo * (1 - hand) * .9)
    worn = np.clip(.62 + noise(p, 60, 4) * 1.1 + noise(p, 190, 5) * .9 + noise(p, 7, 6) * .5, 0, 1)
    col = np.zeros((H, W, 4), np.float32)
    col[..., :3] = A(.50, .17, .085)
    k = (black > red)[..., None]
    col[..., :3] = np.where(k, A(.085, .075, .07), col[..., :3])
    col[..., :3] = col[..., :3] * (1 - white[..., None]) + A(.75, .72, .64) * white[..., None]
    col[..., 3] = np.maximum(np.maximum(red, black), white) * step(.18, .62, worn) * .93
    im = bpy.data.images.new("d", W, H, alpha=True)
    im.colorspace_settings.name = "Non-Color"
    im.alpha_mode = "CHANNEL_PACKED"
    im.pixels.foreach_set(col[::-1].ravel())
    im.filepath_raw, im.file_format = path, "PNG"
    im.save()


def drawing():
    V, F = rock((1.75, 1.75, .85), 311, 5200, 12, .62)
    R = rot((1, 0, 0), -.13)
    V, F = place((V, F), (0, .74, -.18), R)
    n = np.cross(V[F[:, 1]] - V[F[:, 0]], V[F[:, 2]] - V[F[:, 0]])
    n /= np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-9)
    c = V[F].mean(1)
    face = F[(n @ (R @ A(0, 0, 1)) > .55) & (c[:, 1] > .1)]
    u, T = np.unique(face, return_inverse=True)
    P = V[u] + R @ A(0, 0, .004)
    UV = np.stack([(P[:, 0] + .62) / 1.24, 1 - (P[:, 1] - .16) / 1.24], 1)
    o = [("stone", (V, F)), ("paint", (P, T.reshape(-1, 3), UV))]
    for k, (x, z, s) in enumerate(((-.78, .12, .30), (.74, .20, .36), (.50, .42, .18), (-.52, .40, .14))):
        o.append(("stone", place(rock((s, s * .7, s * .9), 320 + k), (x, s * .24, z))))
    paint_drawing(os.path.join(OUT, "T_Story_drawing.png"))
    return o


def cradle():
    o = []
    for z in (-.44, .44):                                    # crossed legs at both ends
        for s in (-1, 1):
            o.append(("log", branch((s * .30, -.02, z * 1.06), (-s * .22, .60, z), .021, .016, 10 + s + int(z * 10), .008)))
        o.append(("cord", lash((.0, .335, z * 1.02), (0, 0, 1), .032, 4, .05, .007)))
    for s in (-1, 1):
        o.append(("wood", branch((s * .185, .545, -.60), (s * .185, .545, .60), .019, .016, 30 + s, .012)))
        for z in (-.44, .44):
            o.append(("cord", lash((s * .185, .548, z), (0, 0, 1), .025, 3, .05, .006)))
    o.append(("log", branch((-.02, .335, -.52), (.0, .335, .52), .016, .014, 33, .01)))

    def sling(depth, lift, over):
        def f(u, v):
            a = (u - .5) * 2
            e = step(1, .80, np.abs(v - .5) * 2)
            z = (v - .5) * 1.02
            x = .19 * np.sign(a) * np.abs(a) ** .75
            y = .565 - depth * (1 - np.abs(a) ** 2.4) * (.55 + .45 * e) + lift
            out = step(.90, 1, np.abs(a)) * over
            x, y = x + np.sign(a) * out * .30, y - out * .9
            p = np.stack([x, y, z], -1)
            return p + np.stack([0 * x, .014 * noise(p, 14, 4), .035 * noise(p, 9, 6) * step(.8, 1, np.abs(v - .5) * 2)], -1)
        return f
    o.append(("hide", sheet(sling(.30, 0, .11), 30, 26, .010)))
    o.append(("fur", sheet(sling(.275, .016, .05), 26, 24, .022)))

    def cover(u, v):                                         # a small fur, thrown back
        x, z = (u - .5) * .30, .05 + v * .40
        y = .345 + .07 * np.sin(u * 3.1) * (.6 + .4 * v) + .05 * step(.25, 0, v)
        p = np.stack([x, y, z], -1)
        return p + .03 * np.stack([noise(p, 9, 1), noise(p, 11, 2), noise(p, 9, 3)], -1)
    o.append(("fur", sheet(cover, 16, 16, .026)))
    for k in range(5):                                       # what it was given to look at
        x = -.12 + .06 * k
        o.append(("cord", tube([A(x, .60, -.50), A(x + .004, .52 - .012 * (k % 2), -.50)], .003, n=4)))
        o.append(("bone", place(longbone(.045, .007, k), (x, .495 - .012 * (k % 2), -.50), rot((0, 0, 1), 1.5))))
    o.append(("wood", branch((-.20, .60, -.50), (.20, .60, -.50), .011, .009, 51, .008)))
    return o


def effigy():
    rng = np.random.default_rng(12)
    o = [("log", tube([A(0, -.45, 0), A(.03, .5, .01), A(-.01, 1.4, 0), A(.03, 2.2, -.01), A(.04, 2.80, 0)], .085, .055, 10, .16, 2, 4)),
         ("log", tube([A(-1.02, 1.80, .03), A(-.5, 1.90, .07), A(0, 1.93, .08), A(.5, 1.97, .07), A(1.0, 2.06, .02)], .048, .036, 9, .16, 3, 4)),
         ("log", branch((-.62, 1.26, .05), (.60, 1.18, .06), .030, .024, 8, .02))]
    for s in (-1, 1):                                        # broken-off twigs for fingers
        for k in range(3):
            e = A(s * 1.0, 1.80 + .13 * (s + 1), .02)
            o.append(("log", tube([e - A(s * .04, 0, 0), e + A(s * .12, .05 + .05 * k, .05 * (k - 1)), e + A(s * .20, .16 + .06 * k, .10 * (k - 1))], .017, .004, 6, .1, k, 3)))
    o += [("cord", lash((.02, 1.93, .04), ax, .105, 5, .10, .011, 3)) for ax in ((.5, .8, .1), (-.5, .8, .1))]
    o.append(("cord", lash((0, 1.22, .03), (.2, 1, 0), .100, 4, .08, .010, 5)))
    b, h = horned()
    R = rot((1, 0, 0), .10)
    at = A(.04, 2.86, .10)
    o.append(("bone", place(b, at, R, 1.12)))
    o += [("horn", place(x, at, R, 1.12)) for x in h]
    o.append(("cord", lash((.04, 2.70, .02), (0, 1, .2), .085, 5, .10, .010, 6)))
    global BROW
    BROW = (b[0].copy(), at)
    for k in range(6):                                       # a man's ribs, tied where a man's would be
        for s in (-1, 1):
            g = place(rib(.20 - .012 * abs(k - 2), 30 + k), (0, 0, 0), np.diag([1, 1, 1]))
            v = g[0][:, [1, 2, 0]] * A(s * .95, 1, .72)      # arc in the ground plane, open to the front
            f = g[1] if s > 0 else g[1][:, ::-1]
            tilt = rot((1, 0, 0), .32)
            o.append(("bone", ((v @ tilt.T) + A(0, 1.02 + .105 * k, .03), f)))
    for k in range(7):
        o.append(("bone", place(rock((.06, .05, .06), 300 + k % 3, 80), (.0, 1.0 + .10 * k, .10))))

    def cape(u, v):
        a = (u - .5) * 2
        x = a * (.60 + .16 * v)
        y = 1.99 + .03 * a - v * (.78 + .16 * noise(np.stack([u, 0 * u, 0 * u], -1), 9, 3) * step(.5, 1, v) * 2.5) - .10 * np.abs(a) ** 3
        z = -.07 - .15 * np.sin(v * 1.5) + .045 * np.sin(u * 19) * v + .10 * step(.18, 0, v)
        p = np.stack([x, y, z], -1)
        return p + .03 * np.stack([noise(p, 6, 1), 0 * x, noise(p, 7, 2)], -1)
    o.append(("fur", sheet(cape, 34, 20, .026)))
    for k, x in enumerate((-.90, -.74, -.60, -.44, .42, .56, .70, .86)):
        y = 1.93 + .13 * x
        l = rng.uniform(.55, 1.15)
        o.append((("hide", "soot", "hide")[k % 3], rag((x, y - .01, .10), rng.uniform(.11, .17), l, 40 + k)))
        o.append(("cord", lash((x, y, .05), (1, .1, 0), .050, 2, .03, .007, k)))
    sk = skull(False, 900)
    for x, l, yaw in ((-.52, .36, .4), (.50, .46, -.5)):     # skulls hung from the lower bar
        o.append(("cord", tube([A(x, 1.22, .06), A(x, 1.22 - l * .5, .075), A(x, 1.30 - l, .07)], .006, n=5, sub=3)))
        o.append(("bone", place(sk, (x, 1.22 - l, .07), rot((0, 1, 0), yaw) @ rot((1, 0, 0), .15), 1.02)))
    for k, x in enumerate((-.34, -.27, .28, .35)):
        l = .20 + .05 * k
        o.append(("cord", tube([A(x, 1.22, .07), A(x, 1.22 - l, .075)], .004, n=4)))
        o.append(("bone", place(longbone(.17, .011, 70 + k), (x, 1.14 - l, .075), rot((0, 0, 1), 1.45))))
    o += [(m, place(g, (0, -.05, 0))) for m, g in stack([(8, .40, (.36, .24, .30)), (6, .25, (.28, .20, .26))], 8, 400)]
    return o


# ---------------------------------------------------------------- shade and files

def shade(parts, rays=40):
    """Sky light reaching each point, as grey: what lies under and between is dark."""
    V, F, o = [], [], 0
    for _, g in parts:
        V.append(g[0])
        F.append(g[1] + o)
        o += len(g[0])
    V, F = np.concatenate(V), np.concatenate(F)
    tree = BVHTree.FromPolygons(V.tolist(), F.tolist())
    i = np.arange(rays) + .5
    a, z = i * 2.399963, 1 - 2 * i / rays
    D = np.stack([np.cos(a) * np.sqrt(1 - z * z), z, np.sin(a) * np.sqrt(1 - z * z)], 1)
    out = []
    for name, g in parts:
        N = normals(*g[:2])
        c = np.ones(len(g[0]))
        for k, (p, n) in enumerate(zip(g[0], N)):
            free = tot = 0.
            q = Vector(p + n * .006)
            for d in D:
                w = d @ n
                if w < .08 or d[1] < -.3:
                    continue
                tot += w
                hit = tree.ray_cast(q, Vector(d), .55)[3]
                free += w * (1 if hit is None else min(1, hit / .55) ** 1.0 * .6) * (.55 if d[1] < 0 else 1)
            c[k] = free / tot if tot else .4
        out.append((N, .30 + .70 * np.clip(c * 1.12, 0, 1)))
    return out


def normals(P, I):
    f = np.cross(P[I[:, 1]] - P[I[:, 0]], P[I[:, 2]] - P[I[:, 0]])
    n = np.zeros_like(P)
    for k in range(3):
        np.add.at(n, I[:, k], f)
    return n / np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-9)


BROW = None                                                  # the bull skull as made, for its three ochre fires
STAIN = {"bone": (A(.52, .40, .27), 1.0), "horn": (A(.5, .45, .4), 1.0)}


def write(kind, parts):
    for i, (m, g) in enumerate([x for x in parts if x[0] == "fur"]):
        size = np.ptp(g[0], axis=0).max()
        parts.append(("tuft", tufts(g, int(1500 * min(1, size)), .045, i, (0, -1, 0) if kind == "effigy" else (.5, -.6, .4))))
    lit = shade(parts)
    groups, b = {}, bytearray()
    for (m, g), (N, c) in zip(parts, lit):
        rgb = np.repeat(c[:, None], 3, 1)
        if m == "tuft":                                      # each lock its own shade, tips paler
            r = np.random.default_rng(1).uniform(.55, 1.25, len(c) // 5)
            rgb = rgb * np.repeat(r, 5)[:, None] * np.tile(A(.7, .7, .95, .95, 1.2), len(c) // 5)[:, None]
        if m in STAIN:                                       # earth stays in the hollows
            t = np.clip((1 - c) * 1.5 + noise(g[0], 22, 8) * .5, 0, 1)[:, None]
            rgb = rgb * (1 - t + t * STAIN[m][0])
        if BROW and m == "bone" and len(g[0]) == len(BROW[0]):
            q = BROW[0]
            for x, y0 in ((-.05, .035), (0, .07), (.05, .035)):
                d = np.abs(q[:, 0] - x - .012 * noise(q, 16, 3)) - .013 + .010 * step(y0 - .05, y0 - .14, q[:, 1])
                t = (step(.005, -.003, d) * step(y0 + .012, y0, q[:, 1]) * step(y0 - .17, y0 - .14, q[:, 1]) * (q[:, 2] > .05) * .9)[:, None]
                rgb = rgb * (1 - t) + rgb * A(.62, .13, .06) * t
        groups.setdefault(m, []).append((g, N, rgb))
    d = {"asset": {"version": "2.0", "generator": "gen_story_props.py"}, "scene": 0, "scenes": [{"nodes": [0]}],
         "nodes": [{"name": "Story_" + kind, "mesh": 0}], "meshes": [{"name": "Story_" + kind, "primitives": []}],
         "materials": [], "accessors": [], "bufferViews": []}

    def put(arr, comp, t, target):
        raw = arr.astype({5126: "<f4", 5125: "<u4"}[comp]).tobytes()
        d["bufferViews"].append({"buffer": 0, "byteOffset": len(b), "byteLength": len(raw), "target": target})
        b.extend(raw)
        a = {"bufferView": len(d["bufferViews"]) - 1, "componentType": comp, "count": len(arr), "type": t}
        if t == "VEC3":
            a["min"], a["max"] = arr.min(0).tolist(), arr.max(0).tolist()
        d["accessors"].append(a)
        return len(d["accessors"]) - 1
    total = 0
    for m, gs in groups.items():
        o, V, NN, C, F, UV = 0, [], [], [], [], []
        for g, N, c in gs:
            V.append(g[0]); NN.append(N); C.append(c); F.append(g[1] + o)
            UV.append(g[2] if len(g) > 2 else np.zeros((len(g[0]), 2)))
            o += len(g[0])
        F = np.concatenate(F)
        total += len(F)
        at = {"POSITION": put(np.concatenate(V), 5126, "VEC3", 34962), "NORMAL": put(np.concatenate(NN), 5126, "VEC3", 34962),
              "COLOR_0": put(np.clip(np.concatenate(C), 0, 1), 5126, "VEC3", 34962)}
        if m == "paint":
            at["TEXCOORD_0"] = put(np.concatenate(UV), 5126, "VEC2", 34962)
        d["materials"].append({"name": m, "doubleSided": False})
        d["meshes"][0]["primitives"].append({"attributes": at, "indices": put(F.reshape(-1, 1), 5125, "SCALAR", 34963), "material": len(d["materials"]) - 1})
    f = "SM_Story_" + kind
    d["buffers"] = [{"byteLength": len(b), "uri": f + ".bin"}]
    d["asset"]["extras"] = {"bin": hashlib.md5(b).hexdigest()}               # Godot reimports only when the .gltf changes
    open(os.path.join(OUT, f + ".bin"), "wb").write(b)
    json.dump(d, open(os.path.join(OUT, f + ".gltf"), "w", encoding="utf8", newline="\n"))
    print(kind, total, "tris", list(groups))


if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    want = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    for f in (sled, bundle, effigy, bones, drawing, cairn, cradle):
        if not want or f.__name__ in want:
            write(f.__name__, f())
