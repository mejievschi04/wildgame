#!/usr/bin/env python3
"""Bakes an underground cave from its authored skeleton (data/caves/<id>.json) into assets/caves/<id>/.

    python3 tools/gen_cave.py three_fires [--preview DIR]

Pipeline (deterministic: the same skeleton, seed and terrain give byte-identical output):
  1. Field. Solid rock is F > 0. The hillside is the shipped heightmap (T = H(x, z) - y, the same triangle split as
     ForestWorld.bake_height); outcrops are noisy rock masses rising out of it at the mouths; the cave is the smooth
     union of its tunnels, rooms and shafts (air A > 0), domain-warped, with bedding-plane notches and fBm on the
     walls, gentler noise on the sediment floors; columns, boulders and a natural bridge are rock added back.
     F = max(smin(max(T, O), -A), solids).
  2. Mesh. Surface nets on a 0.5 m lattice in 16 m chunks (only chunks near air or outcrops), one vertex per cell,
     normals from the field gradient. Each quad is labelled by the term that made it: cave rock, outcrop rock or plain
     hillside; hillside quads are kept only round the openings (they replace the heightmap's drawing there).
  3. Bakes on a 0.5 m occupancy grid: sky visibility (rays that reach open air above the ground) and ambient occlusion
     per vertex, a coarse sky/room grid for the camera, room-to-room visibility (PVS), multi-level floor intervals for
     creatures and placement, the heightmap hole where the hillside passes through cave air, water surfaces, the
     formations (stalactites under drip, stalagmites under them, columns where they meet) and authored props.
Output: chunk_*.bin (zlib), water.bin, grids.bin (zlib), meta.json. See world/cave/underground_cave.gd for the reader.
"""
import json, math, os, struct, sys, time, zlib, hashlib
import numpy as np

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
BAKE_N = 4097
SIZE = 8400.0
HALF = SIZE * 0.5
CELL = SIZE / (BAKE_N - 1)
FORMAT_VERSION = 3

# ------------------------------------------------------------------------------------------------ terrain

_H = None


def load_heights():
    global _H
    raw = zlib.decompress(open(os.path.join(ROOT, "assets/terrain/world_layout/height.bin"), "rb").read())
    _H = np.frombuffer(raw, dtype=np.float32).reshape(BAKE_N, BAKE_N)


def terrain_h(x, z):
    """ForestWorld.bake_height, vectorised (u + v <= 1 split, like the HeightMapShape3D)."""
    gx = np.clip((np.asarray(x, np.float64) + HALF) / CELL, 0.0, BAKE_N - 1.0)
    gz = np.clip((np.asarray(z, np.float64) + HALF) / CELL, 0.0, BAKE_N - 1.0)
    ix = np.minimum(gx.astype(np.int64), BAKE_N - 2)
    iz = np.minimum(gz.astype(np.int64), BAKE_N - 2)
    u = gx - ix
    v = gz - iz
    a = _H[iz, ix].astype(np.float64)
    b = _H[iz, ix + 1].astype(np.float64)
    c = _H[iz + 1, ix].astype(np.float64)
    d = _H[iz + 1, ix + 1].astype(np.float64)
    lo = a * (1 - u - v) + b * u + c * v
    hi = b * (1 - v) + c * (1 - u) + d * (u + v - 1)
    return np.where(u + v <= 1.0, lo, hi).astype(np.float32)


# ------------------------------------------------------------------------------------------------ noise

class Noise:
    """Improved Perlin gradient noise, vectorised. Values roughly in [-1, 1]."""

    G = np.array([[1, 1, 0], [-1, 1, 0], [1, -1, 0], [-1, -1, 0], [1, 0, 1], [-1, 0, 1], [1, 0, -1], [-1, 0, -1],
                  [0, 1, 1], [0, -1, 1], [0, 1, -1], [0, -1, -1]], np.float32)

    def __init__(self, seed):
        rng = np.random.default_rng(seed)
        perm = rng.permutation(256).astype(np.int64)
        self.p = np.concatenate([perm, perm])
        self.g = self.G[rng.integers(0, 12, 256)]

    def __call__(self, x, y, z):
        x = np.asarray(x, np.float32)
        y = np.asarray(y, np.float32)
        z = np.asarray(z, np.float32)
        xi = np.floor(x)
        yi = np.floor(y)
        zi = np.floor(z)
        xf, yf, zf = x - xi, y - yi, z - zi
        X = xi.astype(np.int64) & 255
        Y = yi.astype(np.int64) & 255
        Z = zi.astype(np.int64) & 255
        u = xf * xf * xf * (xf * (xf * 6 - 15) + 10)
        v = yf * yf * yf * (yf * (yf * 6 - 15) + 10)
        w = zf * zf * zf * (zf * (zf * 6 - 15) + 10)
        p = self.p
        g = self.g
        A = p[X] + Y
        B = p[X + 1] + Y
        AA, AB, BA, BB = p[A] + Z, p[A + 1] + Z, p[B] + Z, p[B + 1] + Z

        def gd(h, dx, dy, dz):
            gg = g[p[h] & 255]
            return gg[..., 0] * dx + gg[..., 1] * dy + gg[..., 2] * dz

        x1, y1, z1 = xf - 1, yf - 1, zf - 1
        n000 = gd(AA, xf, yf, zf)
        n100 = gd(BA, x1, yf, zf)
        n010 = gd(AB, xf, y1, zf)
        n110 = gd(BB, x1, y1, zf)
        n001 = gd(AA + 1, xf, yf, z1)
        n101 = gd(BA + 1, x1, yf, z1)
        n011 = gd(AB + 1, xf, y1, z1)
        n111 = gd(BB + 1, x1, y1, z1)
        nx00 = n000 + u * (n100 - n000)
        nx10 = n010 + u * (n110 - n010)
        nx01 = n001 + u * (n101 - n001)
        nx11 = n011 + u * (n111 - n011)
        nxy0 = nx00 + v * (nx10 - nx00)
        nxy1 = nx01 + v * (nx11 - nx01)
        return (nxy0 + w * (nxy1 - nxy0)).astype(np.float32)

    def fbm(self, x, y, z, freq, octaves, gain=0.5, lac=2.03):
        out = np.zeros(np.shape(x), np.float32)
        amp = 1.0
        f = freq
        norm = 0.0
        for o in range(octaves):
            off = 17.31 * o
            out += amp * self(x * f + off, y * f - off * 0.7, z * f + off * 1.3)
            norm += amp
            amp *= gain
            f *= lac
        return out / norm

    def ridged(self, x, y, z, freq, octaves):
        out = np.zeros(np.shape(x), np.float32)
        amp = 1.0
        f = freq
        norm = 0.0
        for o in range(octaves):
            n = 1.0 - np.abs(self(x * f + 5.1 * o, y * f, z * f - 3.3 * o))
            out += amp * n * n
            norm += amp
            amp *= 0.5
            f *= 2.1
        return out / norm


def smax(a, b, k):
    h = np.maximum(k - np.abs(a - b), 0.0) / k
    return np.maximum(a, b) + h * h * k * 0.25


def smin(a, b, k):
    h = np.maximum(k - np.abs(a - b), 0.0) / k
    return np.minimum(a, b) - h * h * k * 0.25


def smoothstep(e0, e1, x):
    t = np.clip((x - e0) / (e1 - e0), 0.0, 1.0)
    return t * t * (3 - 2 * t)


# ------------------------------------------------------------------------------------------------ skeleton

def catmull(points, spacing):
    """Dense samples of a Catmull-Rom spline through `points` (rows of floats); every column is interpolated."""
    P = np.asarray(points, np.float64)
    if len(P) == 1:
        return P.copy(), np.zeros(1)
    ext = np.vstack([2 * P[0] - P[1], P, 2 * P[-1] - P[-2]])
    out = []
    seg_t = []
    for i in range(len(P) - 1):
        p0, p1, p2, p3 = ext[i], ext[i + 1], ext[i + 2], ext[i + 3]
        L = np.linalg.norm(p2[[0, 2]] - p1[[0, 2]]) + abs(p2[1] - p1[1]) * 0.3
        n = max(2, int(math.ceil(L / spacing)))
        for k in range(n):
            t = k / n
            t2, t3 = t * t, t * t * t
            out.append(0.5 * ((2 * p1) + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t2
                              + (-p0 + 3 * p1 - 3 * p2 + p3) * t3))
            seg_t.append(i + t)
    out.append(P[-1])
    seg_t.append(len(P) - 1)
    return np.asarray(out), np.asarray(seg_t)


class Element:
    """A tunnel, room or shaft of the skeleton: its air field (A > 0 inside) and its floor."""

    def __init__(self, d, index):
        self.d = d
        self.index = index
        self.id = d["id"]
        self.kind = d["kind"]
        self.attrs = {k: float(d.get(k, 0.0)) for k in ("family", "floor", "wet", "calcite", "drip", "roots", "pale")}
        if self.kind == "tunnel":
            pts = np.asarray(d["points"], np.float64)
            dense, seg_t = catmull(pts, 0.8)
            if d.get("step"):
                # a ledge: the floor holds its level to mid-segment, then drops over a short lip
                fl = []
                for t in seg_t:
                    i = min(int(t), len(pts) - 2)
                    f = t - i
                    fl.append(pts[i, 1] + (pts[i + 1, 1] - pts[i, 1]) * smoothstep(0.38, 0.5, f))
                dense[:, 1] = fl
            self.floor_pts = dense[:, :3].copy()
            self.w = np.maximum(dense[:, 3], 0.4)
            self.h = np.maximum(dense[:, 4], 0.8)
            self.b = self.h * 0.6
            axis = dense[:, :3].copy()
            axis[:, 1] = dense[:, 1] + self.h - self.b
            self.axis = axis
            seg = np.linalg.norm(np.diff(axis, axis=0), axis=1)
            self.s = np.concatenate([[0.0], np.cumsum(seg)])  # metres along the axis
            # how far this passage strays from a drawn tube (0: a plain elliptic pipe; the noise is about ±0.5)
            self.irregular = float(d.get("irregular", 1.0))
            r = np.maximum(self.w, self.b) * (1.0 + 0.45 * self.irregular)
            lo = np.min(axis - r[:, None], axis=0)
            hi = np.max(axis + r[:, None], axis=0)
            lo[1] = min(lo[1], np.min(dense[:, 1]))
            self.aabb = (lo, hi)
        elif self.kind == "room":
            c = np.asarray(d["center"], np.float64)
            rx, h, rz = d["size"]
            self.rx, self.rz, self.hh = rx, rz, h
            self.b = h * 0.68
            self.c = np.array([c[0], c[1] + h - self.b, c[2]])
            self.floor0 = c[1]
            self.fx, self.fz = c[0], c[2]
            yaw = math.radians(d.get("yaw", 0.0))
            self.cy, self.sy = math.cos(yaw), math.sin(yaw)
            self.tilt = d.get("floor_tilt", [0.0, 0.0])
            self.fnoise = float(d.get("floor_noise", 0.3))
            # alcoves and bulges on the shell (0: a smooth ellipsoid, which reads as a box once the strata flatten it)
            self.irregular = float(d.get("irregular", 0.0))
            r = max(rx, rz) * (1.0 + 0.3 * self.irregular)
            self.aabb = (np.array([c[0] - r, c[1] - 1.0, c[2] - r]), np.array([c[0] + r, self.c[1] + self.b, c[2] + r]))
        elif self.kind == "shaft":
            pts = np.asarray(d["points"], np.float64)
            dense, _ = catmull(pts, 0.8)
            self.axis = dense[:, :3]
            self.r = dense[:, 3]
            lo = np.min(self.axis - self.r[:, None], axis=0)
            hi = np.max(self.axis + self.r[:, None], axis=0)
            self.aabb = (lo, hi)
        else:
            raise ValueError(self.kind)

    def touches(self, lo, hi, margin):
        a, b = self.aabb
        return np.all(a - margin <= hi) and np.all(b + margin >= lo)

    def field(self, P, noise):
        """(air, floor height) at points P (M x 3). Air ~ metres inside the hollow (negative outside)."""
        x, y, z = P[:, 0], P[:, 1], P[:, 2]
        if self.kind == "room":
            dx = x - self.c[0]
            dz = z - self.c[2]
            lx = dx * self.cy - dz * self.sy
            lz = dx * self.sy + dz * self.cy
            v = y - self.c[1]
            ux, uv, uz = lx / self.rx, v / self.b, lz / self.rz
            q = np.sqrt(ux ** 2 + uv ** 2 + uz ** 2)
            if self.irregular > 0.0:
                # the shell bulges out and in by direction: alcoves, a low lobe of the roof, a wall bellied in
                k = 1.0 / np.maximum(q, 1e-3)
                o = 9.1 * self.index
                lump = noise.fbm(ux * k * 1.6 + o, uv * k * 1.6, uz * k * 1.6 - o, 1.0, 3)
                q = q * (1.0 - 0.6 * self.irregular * lump)
            air = (1.0 - q) * min(self.rx, self.b, self.rz)
            floor = (self.floor0 + self.tilt[0] * (x - self.fx) + self.tilt[1] * (z - self.fz)
                     + self.fnoise * noise.fbm(x, 0.0 * x + 3.7 * self.index, z, 0.06, 2))
            return np.minimum(air, y - floor).astype(np.float32), floor.astype(np.float32)
        # polylines: the nearest point of the axis (segment by segment, only the segments near this chunk)
        best = np.full(len(P), np.inf, np.float32)
        out_w = np.zeros(len(P), np.float32)
        out_b = np.zeros(len(P), np.float32)
        out_f = np.zeros(len(P), np.float32)
        out_c = np.zeros((len(P), 3), np.float32)
        out_s = np.zeros(len(P), np.float32)
        out_side = np.zeros((len(P), 3), np.float32)
        lo = P.min(axis=0)
        hi = P.max(axis=0)
        ax = self.axis
        rad = self.r if self.kind == "shaft" else np.maximum(self.w, self.h)
        for i in range(len(ax) - 1):
            a = ax[i]
            b = ax[i + 1]
            m = max(rad[i], rad[i + 1]) + 3.0
            if np.any(np.minimum(a, b) - m > hi) or np.any(np.maximum(a, b) + m < lo):
                continue
            ab = b - a
            L2 = float(ab @ ab) or 1e-6
            t = np.clip(((P - a) @ ab) / L2, 0.0, 1.0).astype(np.float32)
            c = a + t[:, None] * ab
            dd = np.sum((P - c) ** 2, axis=1)
            sel = dd < best
            if not np.any(sel):
                continue
            best = np.where(sel, dd, best)
            out_c[sel] = c[sel]
            if self.kind == "tunnel":
                out_s[sel] = (self.s[i] + t * (self.s[i + 1] - self.s[i]))[sel]
                side = np.cross(ab, (0.0, 1.0, 0.0))
                side /= max(np.linalg.norm(side), 1e-6)
                out_side[sel] = side
            if self.kind == "shaft":
                out_w[sel] = (self.r[i] + (self.r[i + 1] - self.r[i]) * t)[sel]
            else:
                out_w[sel] = (self.w[i] + (self.w[i + 1] - self.w[i]) * t)[sel]
                out_b[sel] = (self.b[i] + (self.b[i + 1] - self.b[i]) * t)[sel]
                fl = self.floor_pts[i, 1] + (self.floor_pts[i + 1, 1] - self.floor_pts[i, 1]) * t
                out_f[sel] = fl[sel]
        far = ~np.isfinite(best)
        if self.kind == "shaft":
            air = out_w - np.sqrt(np.where(far, 1e6, best))
            air[far] = -1e3
            return air.astype(np.float32), np.full(len(P), -1e3, np.float32)
        d = P - out_c
        v = d[:, 1]
        lat = np.sqrt(np.maximum(np.sum(d * d, axis=1) - v * v, 0.0))
        w = np.maximum(out_w, 0.05)
        b = np.maximum(out_b, 0.05)
        g = self.irregular
        if g > 0.0:
            # A passage dissolved along joints and beds, not drilled: it swells and pinches, wanders off its line,
            # and its walls lean, wider at the roof (a tube over its canyon) or at the floor (a rift).
            u = np.sum(d * out_side, axis=1)  # signed: across the passage
            o = 17.3 * self.index
            sw = out_s
            w = w * (1.0 + 0.6 * g * noise.fbm(sw + o, 0.0 * sw, 0.0 * sw + 3.1, 0.11, 2))
            b = b * (1.0 + 0.45 * g * noise.fbm(sw - o, 0.0 * sw + 5.7, 0.0 * sw, 0.09, 2))
            u = u - out_w * 0.6 * g * noise.fbm(sw + o + 40.0, 0.0 * sw + 1.3, 0.0 * sw, 0.06, 2)
            vn = np.clip(v / b, -1.5, 1.5)
            lean = 0.9 * g * noise.fbm(sw + o + 80.0, 0.0 * sw + 2.9, 0.0 * sw, 0.05, 2)
            u = u - out_w * 0.7 * g * noise.fbm(sw + o + 120.0, 0.0 * sw, 0.0 * sw + 7.7, 0.08, 2) * vn
            w = w * np.maximum(1.0 + lean * vn, 0.45)
            # a broad lump of the wall, scaled to the passage (a 3 m tube wants metre-high swells, not pores)
            lump = noise.fbm(P[:, 0] + o, P[:, 1], P[:, 2] - o, 0.21, 2)
            # what is neither across nor up (past the end of a segment, along a sloping one) still counts as distance:
            # without it every passage would run on in a straight line through the hill
            u0 = np.sum(d * out_side, axis=1)
            rest = np.sqrt(np.maximum(np.sum(d * d, axis=1) - u0 * u0 - v * v, 0.0))
            q = np.sqrt((u / w) ** 2 + (rest / w) ** 2 + (v / b) ** 2) * (1.0 - 0.28 * g * lump)
        else:
            q = np.sqrt((lat / w) ** 2 + (v / b) ** 2)
        air = (1.0 - q) * np.minimum(w, b)
        air = np.minimum(air, y - out_f)
        air[far] = -1e3
        out_f[far] = -1e3
        return air.astype(np.float32), out_f


class Cave:
    def __init__(self, spec):
        self.spec = spec
        self.id = spec["id"]
        self.vox = float(spec.get("voxel", 0.5))
        self.chunk = int(spec.get("chunk", 32))
        seed = int(spec["seed"])
        self.noise = Noise(seed)
        self.noise2 = Noise(seed + 1)
        self.noise3 = Noise(seed + 2)
        self.elements = [Element(e, i) for i, e in enumerate(spec["elements"])]
        self.by_id = {e.id: e for e in self.elements}
        # how big each hollow is across (m): the relief is cut to the passage, not the same everywhere
        sz = []
        for e in self.elements:
            if e.kind == "room":
                sz.append(min(e.rx, e.b, e.rz))
            elif e.kind == "tunnel":
                sz.append(float(np.median(np.minimum(e.w, e.b))))
            else:
                sz.append(float(np.median(e.r)))
        self.el_size = np.asarray(sz + [2.5], np.float32)  # [-1] (no element) reads the last
        self.solids = spec.get("solids", [])
        self.outcrops = spec.get("outcrops", [])
        lo = np.min([e.aabb[0] for e in self.elements], axis=0)
        hi = np.max([e.aabb[1] for e in self.elements], axis=0)
        for o in self.outcrops:
            c = np.asarray(o["center"])
            r = np.asarray(o["radius"])
            lo = np.minimum(lo, c - r)
            hi = np.maximum(hi, c + r)
        pad = 8.0
        step = self.vox * self.chunk
        self.lo = np.floor((lo - pad) / step) * step
        self.hi = np.ceil((hi + pad) / step) * step
        self.dims = np.round((self.hi - self.lo) / self.vox).astype(int)  # cells
        self.nchunks = self.dims // self.chunk

    # -------------------------------------------------------------------- field

    def warp(self, P):
        n = self.noise2
        f = 0.045
        wx = n.fbm(P[:, 0], P[:, 1], P[:, 2], f, 2)
        wy = n.fbm(P[:, 0] + 31.4, P[:, 1], P[:, 2], f, 2)
        wz = n.fbm(P[:, 0], P[:, 1], P[:, 2] - 27.1, f, 2)
        return P + np.stack([wx * 1.25, wy * 0.55, wz * 1.25], axis=1)

    def air_raw(self, P, want_all=False):
        """Skeleton air (smooth union) on warped points; the dominant element and its floor."""
        Pw = self.warp(P)
        lo = P.min(axis=0)
        hi = P.max(axis=0)
        A = np.full(len(P), -50.0, np.float32)
        dom = np.full(len(P), -1, np.int32)
        dom_air = np.full(len(P), -1e9, np.float32)
        floor = np.full(len(P), -1e3, np.float32)
        per = {}
        for e in self.elements:
            if not e.touches(lo, hi, 5.0):
                continue
            a, f = e.field(Pw, self.noise3)
            A = smax(A, a, 1.8)
            sel = a > dom_air
            dom = np.where(sel, e.index, dom)
            floor = np.where(sel & (f > -1e2), f, floor)
            dom_air = np.where(sel, a, dom_air)
            if want_all:
                per[e.index] = a
        return A, dom, floor, per

    def outcrop(self, P):
        O = np.full(len(P), -50.0, np.float32)
        for o in self.outcrops:
            c = np.asarray(o["center"], np.float32)
            r = np.asarray(o["radius"], np.float32)
            d = (P - c) / r
            q = np.sqrt(np.sum(d * d, axis=1))
            if np.min(q) > 2.0:
                continue
            base = (1.0 - q) * float(np.min(r))
            rough = float(o.get("rough", 1.0))
            n = self.noise
            # limestone crag: bedding ledges, vertical joints, broken faces
            sbed = (P[:, 1] + 0.7 * n.fbm(P[:, 0], P[:, 1], P[:, 2], 0.07, 2)) / 1.7
            bed = (sbed - np.floor(sbed) - 0.5) * 0.9
            jx = P[:, 0] * 0.83 + P[:, 2] * 0.56
            jz = -P[:, 0] * 0.56 + P[:, 2] * 0.83
            joint = np.maximum(smoothstep(0.86, 1.0, np.abs(np.sin(jx * 0.42 + 1.6 * n.fbm(P[:, 0], 0.0 * P[:, 1], P[:, 2], 0.08, 2)))),
                               smoothstep(0.9, 1.0, np.abs(np.sin(jz * 0.37 + 1.3 * n.fbm(P[:, 2], 0.0 * P[:, 1], P[:, 0], 0.08, 2)))))
            base = base + rough * (1.1 * n.fbm(P[:, 0], P[:, 1], P[:, 2], 0.11, 3)
                                   + 0.45 * (n.ridged(P[:, 0], P[:, 1] * 1.6, P[:, 2], 0.35, 2) - 0.5)
                                   + bed - 1.1 * joint)
            O = smax(O, base.astype(np.float32), 1.5)
        return O

    def solids_field(self, P):
        S = np.full(len(P), -50.0, np.float32)
        x, y, z = P[:, 0], P[:, 1], P[:, 2]
        n = self.noise
        for s in self.solids:
            if s["kind"] == "column":
                # drip-built: flared foot and head, a waist, stacked lumps and vertical flutes
                cx, cz = s["at"]
                y0, y1 = s["y0"], s["y1"]
                u = np.clip((y - y0) / (y1 - y0), 0.0, 1.0)
                R = s["radius"]
                r = R * (1.0 - s["waist"] * np.maximum(np.sin(np.pi * u), 0.0) ** 1.5)
                r = r + R * 0.55 * (np.exp(-((y - y0 - 1.5) / 2.2) ** 2) + 0.7 * np.exp(-((y1 - y - 1.0) / 2.5) ** 2))
                r = r * (1.0 + 0.22 * n.fbm(x * 0.4, y * 0.55, z * 0.4, 0.9, 3))
                ang = np.arctan2(z - cz, x - cx)
                flutes = np.cos(ang * 7.0 + 2.5 * n.fbm(x, y * 0.2, z, 0.3, 2)) * 0.5 + 0.5
                r = r - R * 0.16 * flutes ** 3
                d = np.sqrt((x - cx) ** 2 + (z - cz) ** 2)
                val = r - d + 0.12 * R * n.fbm(x, y, z, 1.4, 2)
                val = np.where((y < y0 - 2) | (y > y1 + 2), -50.0, val)
            elif s["kind"] == "capsule":
                a = np.asarray(s["a"], np.float32)
                b = np.asarray(s["b"], np.float32)
                ab = b - a
                t = np.clip(((P - a) @ ab) / float(ab @ ab), 0, 1)
                d = P - (a + t[:, None] * ab)
                d[:, 1] /= s.get("flat", 1.0)
                val = s["radius"] * (1.0 + 0.25 * n.fbm(x, y, z, 0.5, 2)) - np.sqrt(np.sum(d * d, axis=1))
            else:  # boulder
                c = np.asarray(s["at"], np.float32)
                r = np.asarray(s["radius"], np.float32)
                d = (P - c) / r
                q = np.sqrt(np.sum(d * d, axis=1))
                val = (1.0 - q) * float(np.min(r)) + 0.22 * float(np.min(r)) * n.fbm(x, y, z, 0.9, 3)
            S = smax(S, val.astype(np.float32), 0.6)
        return S

    def field(self, P, detail=True):
        """Returns F (solid > 0), label (0 cave rock, 1 outcrop, 2 hillside), A (noisy air), dominant element."""
        A, dom, floor, _ = self.air_raw(P)
        x, y, z = P[:, 0], P[:, 1], P[:, 2]
        if detail:
            n = self.noise
            hf = y - floor
            wall = 0.22 + 0.78 * smoothstep(0.25, 1.8, hf)
            meso = 0.62 * n.fbm(x, y, z, 0.24, 3)
            s = (y + 0.9 * n.fbm(x, y, z, 0.05, 2)) / 1.32
            tri = np.abs(s - np.floor(s) - 0.5) * 2.0
            strata = 0.32 * smoothstep(0.62, 1.0, tri) - 0.06
            micro = 0.09 * n.fbm(x, y, z, 1.7, 2)
            size = self.el_size[dom]
            # a bedding notch 30 cm deep is a ledge in a hall and a squared-off roof in a 1 m crawl
            strata = strata * np.clip(size / 2.2, 0.3, 1.0)
            # dissolution pockets and the ribs between them, as large as the passage allows (a smooth tube is a pipe)
            pockets = 0.42 * np.clip(size / 2.5, 0.4, 1.4) * (n.ridged(x + 13.0, y * 1.3, z - 7.0, 0.32, 2) - 0.63)  # (mean 0.63: the hollow keeps its size)
            A = A + wall * (meso + strata + pockets) + micro
        T = terrain_h(x, z) - y
        O = self.outcrop(P)
        ground = smax(T, O, 1.2)
        F = smin(ground, -A, 0.5)
        S = self.solids_field(P)
        F = smax(F, S, 0.5)
        label = np.zeros(len(P), np.int8)
        label[(O > T) & (O > -A)] = 1
        label[(T >= O) & (T < -A + 0.05)] = 2
        label[S > -A] = 0
        return F.astype(np.float32), label, A, dom

    # -------------------------------------------------------------------- chunks

    def chunk_origin(self, ci):
        return self.lo + np.asarray(ci) * self.chunk * self.vox

    def coarse_select(self):
        """Chunks worth meshing: near cave air or an outcrop (skeleton only, on a 2 m lattice)."""
        sel = []
        step = 2.0
        cs = self.chunk * self.vox
        for ci in np.ndindex(*self.nchunks):
            o = self.chunk_origin(ci)
            xs = np.arange(o[0] - 2, o[0] + cs + 2.01, step)
            ys = np.arange(o[1] - 2, o[1] + cs + 2.01, step)
            zs = np.arange(o[2] - 2, o[2] + cs + 2.01, step)
            g = np.stack(np.meshgrid(xs, ys, zs, indexing="ij"), -1).reshape(-1, 3).astype(np.float32)
            near_el = any(e.touches(g.min(0), g.max(0), 6.0) for e in self.elements)
            near_oc = False
            for o2 in self.outcrops:
                c = np.asarray(o2["center"])
                r = np.asarray(o2["radius"])
                if np.all(c - r - 4 <= g.max(0)) and np.all(c + r + 4 >= g.min(0)):
                    near_oc = True
            if not (near_el or near_oc):
                continue
            A = self.air_raw(g)[0] if near_el else np.full(len(g), -50.0)
            O = self.outcrop(g) if near_oc else np.full(len(g), -50.0)
            T = terrain_h(g[:, 0], g[:, 2]) - g[:, 1]
            if np.max(A) > -4.5 or (np.max(np.minimum(O, 3.0) - np.abs(np.maximum(T, O))) > -4.0 and np.max(O) > -4.0):
                sel.append(ci)
        return sel

    def sample_chunk(self, ci):
        """Field samples of a chunk with one sample of padding below and two above (cells -1 .. chunk)."""
        n = self.chunk + 3
        o = self.chunk_origin(ci)
        gi = (np.asarray(ci) * self.chunk)[:, None] + np.arange(-1, self.chunk + 2)[None, :]  # global sample ids
        xs = (self.lo[0] + gi[0] * self.vox).astype(np.float32)
        ys = (self.lo[1] + gi[1] * self.vox).astype(np.float32)
        zs = (self.lo[2] + gi[2] * self.vox).astype(np.float32)
        P = np.stack(np.meshgrid(xs, ys, zs, indexing="ij"), -1).reshape(-1, 3)
        F, label, A, dom = self.field(P)
        return (F.reshape(n, n, n), label.reshape(n, n, n), A.reshape(n, n, n), dom.reshape(n, n, n),
                np.array([xs[0], ys[0], zs[0]], np.float32))


# ------------------------------------------------------------------------------------------------ surface nets

EDGES = []  # (corner a, corner b) of a cell, corners as (dx, dy, dz)
for axis in range(3):
    for u in (0, 1):
        for v in (0, 1):
            a = [0, 0, 0]
            if axis == 0:
                a[1], a[2] = u, v
            elif axis == 1:
                a[0], a[2] = u, v
            else:
                a[0], a[1] = u, v
            b = list(a)
            b[axis] = 1
            EDGES.append((tuple(a), tuple(b)))


def surface_nets(F, vox, origin, own):
    """One vertex per sign-changing cell; one quad per owned sign-changing lattice edge.
    F: samples (n, n, n) at origin + i * vox. `own`: edges whose lower sample index is in [1, own+1) on every axis.
    Returns verts (V, 3), cell index map, quads (Q, 4) vertex ids, quad solid-side sample (Q, 3), quad axis."""
    n = F.shape[0]
    c = n - 1  # cells per axis
    solid = F > 0
    acc = np.zeros((c, c, c, 3), np.float32)
    cnt = np.zeros((c, c, c), np.float32)
    for a, b in EDGES:
        fa = F[a[0]:a[0] + c, a[1]:a[1] + c, a[2]:a[2] + c]
        fb = F[b[0]:b[0] + c, b[1]:b[1] + c, b[2]:b[2] + c]
        m = (fa > 0) != (fb > 0)
        t = np.where(m, fa / np.where(m, fa - fb, 1.0), 0.0)
        for k in range(3):
            pa = a[k]
            pb = b[k]
            acc[..., k] += np.where(m, pa + (pb - pa) * t, 0.0)
        cnt += m
    has = cnt > 0
    vid = np.full((c, c, c), -1, np.int64)
    idx = np.argwhere(has)
    vid[has] = np.arange(len(idx))
    local = acc[has] / cnt[has][:, None]
    verts = origin + (idx + local) * vox
    quads = []
    solid_at = []
    for axis in range(3):
        # edge from sample s to s + e_axis; quad of the 4 cells around it
        sl = [slice(1, own + 1)] * 3
        a = F[tuple(sl)]
        sl_b = list(sl)
        sl_b[axis] = slice(2, own + 2)
        b = F[tuple(sl_b)]
        m = (a > 0) != (b > 0)
        ids = np.argwhere(m) + 1  # sample index of the lower end
        if len(ids) == 0:
            continue
        o1, o2 = [k for k in range(3) if k != axis]
        cells = []
        for d1, d2 in ((0, 0), (1, 0), (1, 1), (0, 1)):
            cc = ids.copy()
            cc[:, o1] -= d1
            cc[:, o2] -= d2
            cells.append(vid[cc[:, 0], cc[:, 1], cc[:, 2]])
        q = np.stack(cells, axis=1)
        lower_solid = F[ids[:, 0], ids[:, 1], ids[:, 2]] > 0
        sa = ids.copy()
        up = ids.copy()
        up[:, axis] += 1
        sa[~lower_solid] = up[~lower_solid]
        quads.append(q)
        solid_at.append(sa)
    if quads:
        quads = np.concatenate(quads)
        solid_at = np.concatenate(solid_at)
    else:
        quads = np.zeros((0, 4), np.int64)
        solid_at = np.zeros((0, 3), np.int64)
    return verts.astype(np.float32), quads, solid_at


def trilinear(G, pos):
    """Trilinear sample of grid G (n, n, n[, k]) at fractional sample coordinates pos (V, 3)."""
    n = G.shape[0]
    p = np.clip(pos, 0, n - 1.001)
    i = np.floor(p).astype(np.int64)
    f = (p - i).astype(np.float32)
    out = 0.0
    for dx in (0, 1):
        for dy in (0, 1):
            for dz in (0, 1):
                w = ((f[:, 0] if dx else 1 - f[:, 0]) * (f[:, 1] if dy else 1 - f[:, 1]) * (f[:, 2] if dz else 1 - f[:, 2]))
                v = G[i[:, 0] + dx, i[:, 1] + dy, i[:, 2] + dz]
                out = out + (w[:, None] * v if v.ndim == 2 else w * v)
    return out


# ------------------------------------------------------------------------------------------------ bake

def _jsonable(o):
    if isinstance(o, (np.floating,)):
        return round(float(o), 4)
    if isinstance(o, (np.integer,)):
        return int(o)
    if isinstance(o, np.ndarray):
        return o.tolist()
    raise TypeError(type(o))


def fib_dirs(n):
    i = np.arange(n) + 0.5
    phi = np.arccos(1 - 2 * i / n)
    th = np.pi * (1 + 5 ** 0.5) * i
    return np.stack([np.cos(th) * np.sin(phi), np.cos(phi), np.sin(th) * np.sin(phi)], 1).astype(np.float32)


class Baker:
    def __init__(self, cave, log=print):
        self.cave = cave
        self.log = log
        c = cave
        self.ns = c.dims + 1  # samples per axis
        self.solid = np.ones(tuple(self.ns), np.bool_)
        self.outside = np.zeros(tuple(self.ns), np.bool_)
        self.processed = set()
        self.pieces = []  # per chunk: dict
        self.trans = []   # (gx, gz, y, up) floors (up=1: solid below, air above) and ceilings (up=0)
        self.Hcol = None

    # ---------------------------------------------------------------- pass 1: chunks
    def run_chunks(self):
        c = self.cave
        t0 = time.time()
        sel = c.coarse_select()
        self.log("chunks selected %d of %d (%.1fs)" % (len(sel), int(np.prod(c.nchunks)), time.time() - t0))
        xs = c.lo[0] + np.arange(self.ns[0]) * c.vox
        zs = c.lo[2] + np.arange(self.ns[2]) * c.vox
        XX, ZZ = np.meshgrid(xs, zs, indexing="ij")
        self.Hcol = terrain_h(XX, ZZ)  # (nx, nz)
        ys = c.lo[1] + np.arange(self.ns[1]) * c.vox
        # default occupancy: below the ground (or in an outcrop) is rock, above it is open air
        self.solid[:] = ys[None, :, None] < self.Hcol[:, None, :]
        self.outside[:] = ~self.solid
        for o in c.outcrops:
            cc = np.asarray(o["center"])
            r = np.asarray(o["radius"]) + 3.0
            i0 = np.clip(np.floor((cc - r - c.lo) / c.vox).astype(int), 0, self.ns - 1)
            i1 = np.clip(np.ceil((cc + r - c.lo) / c.vox).astype(int) + 1, 0, self.ns)
            sub = np.stack(np.meshgrid(*[c.lo[k] + np.arange(i0[k], i1[k]) * c.vox for k in range(3)], indexing="ij"), -1)
            O = c.outcrop(sub.reshape(-1, 3).astype(np.float32)).reshape(sub.shape[:3])
            box = (slice(i0[0], i1[0]), slice(i0[1], i1[1]), slice(i0[2], i1[2]))
            self.solid[box] |= O > 0
            self.outside[box] &= ~(O > 0)
        for k, ci in enumerate(sel):
            self._chunk(ci)
            if k % 20 == 0:
                self.log("  chunk %d/%d  %.1fs" % (k, len(sel), time.time() - t0))
        self.log("meshed %d chunks in %.1fs" % (len(sel), time.time() - t0))

    def _chunk(self, ci):
        c = self.cave
        F, label, A, dom, origin = c.sample_chunk(ci)
        n = F.shape[0]
        own = c.chunk
        g0 = np.asarray(ci) * c.chunk  # global sample index of local sample 1
        # occupancy of the owned samples
        blk = tuple(slice(g0[k], g0[k] + own) for k in range(3))
        loc = (slice(1, own + 1),) * 3
        sol = F[loc] > 0
        self.solid[blk] = sol
        ys = c.lo[1] + (g0[1] + np.arange(own)) * c.vox
        H = self.Hcol[g0[0]:g0[0] + own, g0[2]:g0[2] + own]
        Oc = A[loc] < -0.5  # air but not carved: open sky above ground or inside an outcrop
        self.outside[blk] = (~sol) & (ys[None, :, None] > H[:, None, :] + 0.05) & (label[loc] != 1) & Oc
        self.processed.add(tuple(ci))
        # floor / ceiling transitions along y (owned edges j in [1, own+1))
        a = F[1:own + 1, 1:own + 1, 1:own + 1]
        b = F[1:own + 1, 2:own + 2, 1:own + 1]
        m = (a > 0) != (b > 0)
        ids = np.argwhere(m)
        if len(ids):
            fa = a[m]
            fb = b[m]
            t = fa / (fa - fb)
            y = origin[1] + (ids[:, 1] + 1 + t) * c.vox
            up = (fa > 0).astype(np.int8)  # solid below → a floor
            self.trans.append(np.stack([ids[:, 0] + g0[0], ids[:, 2] + g0[2], y, up], 1))
        verts, quads, solid_at = surface_nets(F, c.vox, origin, own)
        if len(quads) == 0:
            return
        gx, gy, gz = np.gradient(F, c.vox)
        G = np.stack([gx, gy, gz], -1)
        rel = (verts - origin) / c.vox
        nrm = -trilinear(G, rel)
        nrm /= np.maximum(np.linalg.norm(nrm, axis=1, keepdims=True), 1e-6)
        qlabel = label[solid_at[:, 0], solid_at[:, 1], solid_at[:, 2]]
        self.pieces.append({"ci": tuple(ci), "verts": verts, "normals": nrm.astype(np.float32), "quads": quads,
                            "qlabel": qlabel})

    # ---------------------------------------------------------------- floors
    def build_intervals(self, levels=4):
        c = self.cave
        T = np.concatenate(self.trans) if self.trans else np.zeros((0, 4))
        nx, nz = self.ns[0], self.ns[2]
        order = np.lexsort((T[:, 2], T[:, 1], T[:, 0]))
        T = T[order]
        floors = np.full((nx, nz, levels), np.nan, np.float32)
        ceils = np.full((nx, nz, levels), np.nan, np.float32)
        key = T[:, 0].astype(np.int64) * nz + T[:, 1].astype(np.int64)
        starts = np.r_[0, np.nonzero(np.diff(key))[0] + 1]
        ends = np.r_[starts[1:], len(T)]
        for s, e in zip(starts, ends):
            ix, iz = int(T[s, 0]), int(T[s, 1])
            lv = 0
            cur = None
            for k in range(s, e):
                y, up = T[k, 2], T[k, 3]
                if up == 1:
                    cur = y
                elif cur is not None:
                    if lv < levels and y - cur > 0.25:
                        floors[ix, iz, lv] = cur
                        ceils[ix, iz, lv] = y
                        lv += 1
                    cur = None
            if cur is not None and lv < levels:
                floors[ix, iz, lv] = cur
                ceils[ix, iz, lv] = np.inf
        self.floors = floors
        self.ceils = ceils

    def floor_under(self, x, y, z):
        """Floor of the air interval holding (x, y, z) (or the nearest below within 1.5 m); nan if none."""
        c = self.cave
        ix = np.clip(np.round((np.asarray(x) - c.lo[0]) / c.vox).astype(int), 0, self.ns[0] - 1)
        iz = np.clip(np.round((np.asarray(z) - c.lo[2]) / c.vox).astype(int), 0, self.ns[2] - 1)
        f = self.floors[ix, iz]
        cl = self.ceils[ix, iz]
        y = np.asarray(y)[..., None]
        ok = (f <= y + 0.6) & (cl > y - 0.2)
        best = np.where(ok, f, -np.inf).max(axis=-1)
        return np.where(np.isfinite(best), best, np.nan)

    def ceil_over(self, x, y, z):
        c = self.cave
        ix = np.clip(np.round((np.asarray(x) - c.lo[0]) / c.vox).astype(int), 0, self.ns[0] - 1)
        iz = np.clip(np.round((np.asarray(z) - c.lo[2]) / c.vox).astype(int), 0, self.ns[2] - 1)
        f = self.floors[ix, iz]
        cl = self.ceils[ix, iz]
        y = np.asarray(y)[..., None]
        ok = (f <= y + 0.6) & (cl > y - 0.2)
        best = np.where(ok, cl, np.inf).min(axis=-1)
        return best

    # ---------------------------------------------------------------- rays
    def _cells(self, P):
        c = self.cave
        return np.round((P - c.lo) / c.vox).astype(np.int64)

    def march(self, P, D, max_len, step=0.5):
        """For rays P + t D: 1 if they reach open air above the ground, 0 if they hit rock; plus hit distance."""
        c = self.cave
        n = len(P)
        result = np.zeros(n, np.float32)
        dist = np.full(n, max_len, np.float32)
        alive = np.arange(n)
        pos = P.astype(np.float32).copy()
        Dd = D.astype(np.float32)
        t = 0.0
        ns = self.ns
        while t < max_len and len(alive):
            t += step
            pos[alive] += Dd[alive] * step
            ic = self._cells(pos[alive])
            outb = np.any(ic < 0, axis=1) | np.any(ic >= ns, axis=1)
            icc = np.clip(ic, 0, ns - 1)
            s = self.solid[icc[:, 0], icc[:, 1], icc[:, 2]]
            o = self.outside[icc[:, 0], icc[:, 1], icc[:, 2]]
            # leaving the box: open sky if above the ground there
            if np.any(outb):
                pa = pos[alive[outb]]
                above = pa[:, 1] > terrain_h(pa[:, 0], pa[:, 2]) + 0.5
                o = o.copy()
                s = s.copy()
                o[outb] = above
                s[outb] = ~above
            hit_sky = o & ~s
            hit_rock = s
            done = hit_sky | hit_rock
            result[alive[hit_sky]] = 1.0
            dist[alive[done]] = t
            alive = alive[~done]
        return result, dist

    def bake_vertex_light(self, verts, normals):
        """Sky visibility (0..1) and ambient occlusion per vertex."""
        D = fib_dirs(40)
        V = len(verts)
        sky = np.zeros(V, np.float32)
        wsum = np.zeros(V, np.float32)
        occ = np.zeros(V, np.float32)
        osum = np.zeros(V, np.float32)
        start = verts + normals * 0.6
        for d in D:
            cosn = normals @ d
            use = cosn > 0.08
            if not np.any(use):
                continue
            w = cosn[use] * (0.3 + 0.7 * max(d[1], 0.0))
            idx = np.nonzero(use)[0]
            res, dist = self.march(start[idx], np.broadcast_to(d, (len(idx), 3)), 140.0)
            sky[idx] += w * res
            wsum[idx] += w
            occ[idx] += cosn[use] * np.clip(1.0 - dist / 3.0, 0, 1)
            osum[idx] += cosn[use]
        # normalise so open ground under the sky is 1
        ref = sum(max(float(d[1]), 0.0) * (0.3 + 0.7 * max(float(d[1]), 0.0)) for d in D if d[1] > 0.08)
        sky = np.clip(sky / ref, 0.0, 1.0)
        ao = 1.0 - np.clip(occ / np.maximum(osum, 1e-3), 0.0, 1.0)
        return sky, ao

    # ---------------------------------------------------------------- pass 2
    def finish(self, out_dir, front_sign=-1.0):
        c = self.cave
        spec = c.spec
        t0 = time.time()
        self.build_intervals()
        self.log("floors %.1fs" % (time.time() - t0))
        self.hearths = []
        for pr in spec.get("props", []):
            if pr["type"] == "hearth":
                e = c.by_id[pr["room"]]
                fy = self.floor_under(pr["at"][0], e.floor0 + 1.0, pr["at"][1])
                self.hearths.append(np.array([pr["at"][0], float(fy), pr["at"][1]], np.float32))
        nx, nz = self.ns[0], self.ns[2]
        xs = c.lo[0] + np.arange(nx) * c.vox
        zs = c.lo[2] + np.arange(nz) * c.vox
        XX, ZZ = np.meshgrid(xs, zs, indexing="ij")
        # --- the heightmap's hole: where the hillside passes through carved air
        P = np.stack([XX.ravel(), self.Hcol.ravel(), ZZ.ravel()], 1).astype(np.float32)
        Fh, _, Ah, _ = c.field(P)
        hole = (Ah.reshape(nx, nz) > -0.15)
        hole = self._dilate(hole, 1)
        keep = self._dilate(hole, 6)
        hole_dist = self._distance2d(hole, 8)
        self.hole = hole
        self.log("hole cells %d  (%.1fs)" % (int(hole.sum()), time.time() - t0))
        # --- vertices: sky light per vertex (all chunks at once)
        allv = np.concatenate([p["verts"] for p in self.pieces])
        alln = np.concatenate([p["normals"] for p in self.pieces])
        self.log("vertices %d" % len(allv))
        sky, ao = self.bake_vertex_light(allv, alln)
        self.log("sky/ao %.1fs" % (time.time() - t0))
        # --- element attributes per vertex (soft weights over the elements' air)
        attrs = self._vertex_attrs(allv, alln)
        self.log("attrs %.1fs" % (time.time() - t0))
        # --- per chunk surfaces
        os.makedirs(out_dir, exist_ok=True)
        for f in os.listdir(out_dir):
            if f.startswith("chunk_") and f.endswith(".bin"):
                os.remove(os.path.join(out_dir, f))
        chunks = []
        off = 0
        total_tris = 0
        rock_verts_all = []
        for k, p in enumerate(self.pieces):
            V = len(p["verts"])
            sl = slice(off, off + V)
            off += V
            verts = p["verts"].copy()
            nrm = p["normals"]
            q = p["quads"]
            # triangulate along the shorter diagonal, front faces toward the air
            d02 = np.sum((verts[q[:, 0]] - verts[q[:, 2]]) ** 2, 1)
            d13 = np.sum((verts[q[:, 1]] - verts[q[:, 3]]) ** 2, 1)
            short02 = d02 <= d13
            t1 = np.where(short02[:, None], q[:, [0, 1, 2]], q[:, [0, 1, 3]])
            t2 = np.where(short02[:, None], q[:, [0, 2, 3]], q[:, [1, 2, 3]])
            tris = np.concatenate([t1, t2])
            lab = np.concatenate([p["qlabel"], p["qlabel"]])
            a, b, cc = verts[tris[:, 0]], verts[tris[:, 1]], verts[tris[:, 2]]
            fn = np.cross(b - a, cc - a)
            nv = nrm[tris[:, 0]] + nrm[tris[:, 1]] + nrm[tris[:, 2]]
            wrong = np.sum(fn * nv, 1) * front_sign < 0
            tris[wrong] = tris[wrong][:, [0, 2, 1]]
            degenerate = (tris[:, 0] == tris[:, 1]) | (tris[:, 1] == tris[:, 2]) | (tris[:, 0] == tris[:, 2])
            tris = tris[~degenerate]
            lab = lab[~degenerate]
            # hillside triangles only round the openings
            cen = (verts[tris[:, 0]] + verts[tris[:, 1]] + verts[tris[:, 2]]) / 3
            ci2 = np.clip(np.round((cen[:, [0, 2]] - c.lo[[0, 2]]) / c.vox).astype(int), 0, [nx - 1, nz - 1])
            outer = lab == 2
            kept_outer = outer & keep[ci2[:, 0], ci2[:, 1]]
            rock = ~outer
            # the hillside copy sits 5 cm under the heightmap away from the hole, so the heightmap wins there
            vi = np.clip(np.round((verts[:, [0, 2]] - c.lo[[0, 2]]) / c.vox).astype(int), 0, [nx - 1, nz - 1])
            hd = hole_dist[vi[:, 0], vi[:, 1]]
            sink = np.clip((hd - 0.25) / 0.75, 0.0, 1.0) * 0.05
            surfaces = []
            for kind, mask in ((0, rock), (1, kept_outer)):
                tt = tris[mask]
                if len(tt) == 0:
                    continue
                used, inv = np.unique(tt.ravel(), return_inverse=True)
                tt = inv.reshape(-1, 3).astype(np.uint32)
                pv = verts[used].copy()
                if kind == 1:
                    pv[:, 1] -= sink[used]
                pn = nrm[used]
                gi = used + sl.start
                col = np.stack([attrs["wet"][gi], sky[gi], attrs["soot"][gi], ao[gi]], 1)
                cus = np.stack([attrs["calcite"][gi], attrs["pale"][gi], attrs["family"][gi] / 2.0,
                                attrs["floor"][gi] / 2.0], 1)
                if kind == 1:
                    col[:, [0, 2]] = 0
                    cus[:] = 0
                surfaces.append((kind, pv, pn, np.clip(col * 255 + 0.5, 0, 255).astype(np.uint8),
                                 np.clip(cus * 255 + 0.5, 0, 255).astype(np.uint8), tt))
                if kind == 0:
                    rock_verts_all.append((pv, pn, gi))
                total_tris += len(tt)
            if not surfaces:
                continue
            allp = np.concatenate([s_[1] for s_ in surfaces])
            lo = allp.min(0)
            hi = allp.max(0)
            name = "chunk_%02d_%02d_%02d.bin" % p["ci"]
            self._write_chunk(os.path.join(out_dir, name), lo, hi, surfaces)
            rooms = [e.id for e in c.elements if e.touches(lo, hi, 2.5)]
            has_outer = any(s_[0] == 1 for s_ in surfaces) or bool(np.any(lab[rock] == 1))
            chunks.append({"file": name, "aabb": [*map(float, lo), *map(float, hi)], "rooms": rooms,
                           "tris": int(sum(len(s_[5]) for s_ in surfaces)), "exterior": has_outer})
        self.log("chunks written: %d, %d triangles (%.1fs)" % (len(chunks), total_tris, time.time() - t0))
        self.chunks = chunks
        self.rock_v = np.concatenate([r[0] for r in rock_verts_all])
        self.rock_n = np.concatenate([r[1] for r in rock_verts_all])
        self.rock_gi = np.concatenate([r[2] for r in rock_verts_all])
        self.attrs = attrs
        self.sky_v = sky
        return chunks

    def _dilate(self, m, r):
        out = m.copy()
        for _ in range(r):
            o2 = out.copy()
            o2[1:] |= out[:-1]
            o2[:-1] |= out[1:]
            o2[:, 1:] |= out[:, :-1]
            o2[:, :-1] |= out[:, 1:]
            out = o2
        return out

    def _distance2d(self, m, r):
        """Approximate distance (m) from mask cells, capped at r cells."""
        d = np.where(m, 0.0, np.inf)
        cur = m.copy()
        for k in range(1, r + 1):
            cur = self._dilate(cur, 1)
            d = np.where(cur & ~np.isfinite(d), k * self.cave.vox, d)
        return np.where(np.isfinite(d), d, (r + 1) * self.cave.vox)

    def _vertex_attrs(self, V, N):
        c = self.cave
        out = {k: np.zeros(len(V), np.float32) for k in ("family", "floor", "wet", "calcite", "drip", "roots", "pale", "soot")}
        B = 60000
        for s in range(0, len(V), B):
            P = V[s:s + B]
            _, _, _, per = c.air_raw(P, want_all=True)
            ids = list(per.keys())
            if not ids:
                continue
            M = np.stack([per[i] for i in ids], 1)
            M = M - M.max(1, keepdims=True)
            W = np.exp(M * 2.5)
            W /= W.sum(1, keepdims=True)
            for key in ("family", "floor", "wet", "calcite", "drip", "roots", "pale"):
                vals = np.array([c.elements[i].attrs[key] for i in ids], np.float32)
                out[key][s:s + B] = W @ vals
        n = c.noise
        x, y, z = V[:, 0], V[:, 1], V[:, 2]
        # wet: water bodies, the fall's spray, seeps along bedding planes
        wet = out["wet"] * (0.55 + 0.45 * smoothstep(-0.2, 0.4, n.fbm(x, y, z, 0.12, 2)))
        for w in c.spec.get("water", []):
            bx0, bx1, bz0, bz1 = w["box"]
            lvl = w.get("level", None)
            if lvl is None:
                lvl = max(p[2] for p in w["profile"])
            inside = (x > bx0 - 2) & (x < bx1 + 2) & (z > bz0 - 2) & (z < bz1 + 2)
            near = inside & (y < lvl + 1.6) & (y > lvl - 6.0)
            wet = np.where(near, np.maximum(wet, 1.0 - np.clip((y - lvl) / 1.6, 0, 1)), wet)
        for f in c.spec.get("falls", []):
            lip = np.asarray(f["lip"], np.float32)
            bot = np.array([lip[0] + f["dir"][0] * 1.5, f["pool_level"], lip[2] + f["dir"][1] * 1.5], np.float32)
            ab = bot - lip
            t = np.clip(((V - lip) @ ab) / float(ab @ ab), 0, 1)
            d = np.linalg.norm(V - (lip + t[:, None] * ab), axis=1)
            wet = np.maximum(wet, 1.0 - smoothstep(2.0, 9.0, d))
        out["wet"] = np.clip(wet, 0, 1)
        # flowstone: down-hanging and vertical faces, in streaks that follow the drip
        streak = smoothstep(-0.05, 0.45, n.fbm(x * 0.7, y * 0.12, z * 0.7, 0.35, 3))
        facing = 1.0 - smoothstep(0.2, 0.75, N[:, 1])
        out["calcite"] = np.clip(out["calcite"] * streak * facing * 1.4, 0, 1)
        # soot over the old hearths
        soot = np.zeros(len(V), np.float32)
        for h in getattr(self, "hearths", []):
            d = np.linalg.norm(V - h, axis=1)
            up = smoothstep(0.5, 3.0, y - h[1])
            soot = np.maximum(soot, np.exp(-d / 3.2) * up * (1.0 - smoothstep(0.3, 0.8, N[:, 1])))
        out["soot"] = np.clip(soot * 1.2, 0, 1)
        return out

    def _write_chunk(self, path, lo, hi, surfaces):
        buf = bytearray()
        buf += struct.pack("<4sII", b"CAV1", FORMAT_VERSION, len(surfaces))
        buf += struct.pack("<6f", *lo, *hi)
        for kind, pv, pn, col, cus, tt in surfaces:
            buf += struct.pack("<III", kind, len(pv), tt.size)
            buf += pv.astype("<f4").tobytes()
            buf += pn.astype("<f4").tobytes()
            buf += (col.astype(np.float32) / 255.0).astype("<f4").tobytes()  # RGBA float (Godot's ARRAY_COLOR)
            buf += cus.tobytes()                                            # RGBA8 (ARRAY_CUSTOM0)
            buf += tt.astype("<u4").tobytes()
        raw = bytes(buf)
        with open(path, "wb") as f:
            f.write(struct.pack("<I", len(raw)))
            f.write(zlib.compress(raw, 6))

    # ---------------------------------------------------------------- pass 3: everything the game places
    def floor_guess(self, e):
        if e.kind == "room":
            return e.floor0
        if e.kind == "tunnel":
            return float(np.mean(e.floor_pts[:, 1]))
        return float(np.min(e.axis[:, 1]))

    def snap(self, x, z, e, above=1.2, guess=None):
        if guess is None:
            guess = self.floor_guess(e)
            if e.kind == "tunnel":
                d = (e.floor_pts[:, 0] - x) ** 2 + (e.floor_pts[:, 2] - z) ** 2
                guess = float(e.floor_pts[int(np.argmin(d)), 1])
        y = self.floor_under(x, guess + above, z)
        if not np.isfinite(y):
            y = self.floor_under(x, guess + 3.0, z)
        return float(y)

    def gradient_at(self, P):
        c = self.cave
        e = 0.12
        out = np.zeros_like(P)
        for k in range(3):
            d = np.zeros(3, np.float32)
            d[k] = e
            out[:, k] = (c.field(P + d)[0] - c.field(P - d)[0]) / (2 * e)
        n = -out
        return n / np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-6)

    def _panel_rough(self, hit, n, size):
        """How far the rock under a picture of this width strays from its plane (m): rays cast at the wall from a
        grid over the picture, the spread of where they land (a miss counts as far)."""
        n = n / max(np.linalg.norm(n), 1e-6)
        right = np.cross(n, (0.0, 1.0, 0.0))
        right /= max(np.linalg.norm(right), 1e-6)
        up = np.cross(right, n)
        depths = []
        for u in (-0.42, -0.21, 0.0, 0.21, 0.42):
            for v in (-0.2, 0.0, 0.2):
                o = hit + n * 1.2 + right * (u * size) + up * (v * size)
                h = self.raycast_solid(o, -n, 3.0)
                depths.append(3.0 if h is None else float(np.dot(hit + n * 1.2 - h, n)) - 1.2)
        depths = np.asarray(depths)
        return float(np.max(np.abs(depths)))

    def raycast_solid(self, origin, direction, max_len=30.0):
        o = np.asarray(origin, np.float32)[None]
        d = np.asarray(direction, np.float32)
        d = d / np.linalg.norm(d)
        t = 0.0
        while t < max_len:
            t += 0.1
            p = o + d * t
            ic = self._cells(p)[0]
            if np.any(ic < 0) or np.any(ic >= self.ns):
                return None
            if self.solid[ic[0], ic[1], ic[2]]:
                # refine on the field
                lo_t, hi_t = t - 0.1, t
                for _ in range(12):
                    mid = 0.5 * (lo_t + hi_t)
                    if self.cave.field((o + d * mid).astype(np.float32))[0][0] > 0:
                        hi_t = mid
                    else:
                        lo_t = mid
                return (o + d * hi_t)[0]
        return None

    def route_points(self, seq):
        c = self.cave
        pts = []
        for eid in seq:
            e = c.by_id[eid]
            if e.kind == "tunnel":
                for q in e.d["points"]:
                    pts.append([q[0], q[2], e])
            elif e.kind == "room":
                pts.append([e.fx, e.fz, e])
        out = []
        for x, z, e in pts:
            y = self.snap(x, z, e)
            if not np.isfinite(y):
                print("  route point %s (%.1f, %.1f) has no floor" % (e.id, x, z))
            if out and abs(out[-1][0] - x) < 0.05 and abs(out[-1][2] - z) < 0.05:
                continue
            out.append([float(x), y, float(z)])
        return out

    def corridor_distance(self, x, z):
        best = np.full(np.shape(x), np.inf, np.float32)
        for route in self.routes:
            R = np.asarray(route, np.float32)
            for i in range(len(R) - 1):
                a = R[i, [0, 2]]
                b = R[i + 1, [0, 2]]
                ab = b - a
                L2 = float(ab @ ab) or 1e-6
                P = np.stack([x, z], -1)
                t = np.clip(((P - a) @ ab) / L2, 0, 1)
                d = np.linalg.norm(P - (a + t[..., None] * ab), axis=-1)
                best = np.minimum(best, d)
        return best

    def extras(self, out_dir):
        c = self.cave
        spec = c.spec
        rng = np.random.default_rng(int(spec["seed"]) + 11)
        meta = {"version": FORMAT_VERSION, "id": c.id, "lo": [float(v) for v in c.lo], "hi": [float(v) for v in c.hi],
                "vox": c.vox, "chunks": self.chunks}
        # --- routes (waypoints on the real floor)
        self.routes = [self.route_points(spec["route"])] + [self.route_points(r) for r in spec.get("side_routes", [])]
        meta["route"] = self.routes[0]
        meta["side_routes"] = self.routes[1:]
        # --- rooms
        rooms = []
        for e in c.elements:
            zone = e.d.get("zone", e.id)
            rm = spec.get("rooms_meta", {}).get(zone, {"temp": 7.0, "reverb": [0.4, 0.4, 0.2]})
            lo, hi = e.aabb
            size = float(np.linalg.norm(hi - lo))
            rooms.append({"id": e.id, "zone": zone, "aabb": [*map(float, lo), *map(float, hi)], "temp": rm["temp"],
                          "reverb": rm["reverb"], "size": size, "monumental": bool(e.d.get("monumental", False)),
                          "kind": e.kind})
        # --- camera grid: sky light and room per 2 m cell of air
        step = 2.0
        cn = np.ceil((c.hi - c.lo) / step).astype(int)
        cx = c.lo[0] + (np.arange(cn[0]) + 0.5) * step
        cy = c.lo[1] + (np.arange(cn[1]) + 0.5) * step
        cz = c.lo[2] + (np.arange(cn[2]) + 0.5) * step
        G = np.stack(np.meshgrid(cx, cy, cz, indexing="ij"), -1).reshape(-1, 3).astype(np.float32)
        ic = np.clip(self._cells(G), 0, self.ns - 1)
        air = ~self.solid[ic[:, 0], ic[:, 1], ic[:, 2]] & ~self.outside[ic[:, 0], ic[:, 1], ic[:, 2]]
        idx = np.nonzero(air)[0]
        vis = np.zeros(len(G), np.float32)
        room = np.full(len(G), -1, np.int8)
        if len(idx):
            D = fib_dirs(64)
            acc = np.zeros(len(idx), np.float32)
            ref = 0.0
            for d in D:
                w = 0.25 + 0.75 * max(float(d[1]), 0.0)
                res, _ = self.march(G[idx], np.broadcast_to(d, (len(idx), 3)), 140.0)
                acc += w * res
                if d[1] > 0:
                    ref += w
            vis[idx] = np.clip(acc / ref, 0, 1)
            _, dom, _, _ = c.air_raw(G[idx])
            room[idx] = dom
        outside_cells = self.outside[ic[:, 0], ic[:, 1], ic[:, 2]] & ~self.solid[ic[:, 0], ic[:, 1], ic[:, 2]]
        vis[outside_cells] = 1.0  # the open sky over the hill
        self.cam_vis = vis.reshape(cn)
        self.cam_room = room.reshape(cn)
        self.cam = (cn, step)
        # --- PVS between rooms, and which rooms see the outside
        samples = {}
        for e in c.elements:
            cells = idx[room[idx] == e.index]
            if len(cells) == 0:
                continue
            pick = cells[rng.permutation(len(cells))[:40]]
            samples[e.index] = G[pick] + rng.uniform(-0.6, 0.6, (len(pick), 3)).astype(np.float32)
        ids = sorted(samples)
        pvs = {e.id: [e.id] for e in c.elements}
        for i, a in enumerate(ids):
            for b in ids[i + 1:]:
                A_ = samples[a]
                B_ = samples[b]
                n = min(len(A_), len(B_), 40)
                ia = rng.integers(0, len(A_), 96)
                ib = rng.integers(0, len(B_), 96)
                if self._los(A_[ia], B_[ib]):
                    pvs[c.elements[a].id].append(c.elements[b].id)
                    pvs[c.elements[b].id].append(c.elements[a].id)
        for r in rooms:
            e = c.by_id[r["id"]]
            cells = idx[room[idx] == e.index]
            r["outside"] = bool(len(cells) and float(np.max(vis[cells])) > 0.002)
            r["pvs"] = sorted(pvs[r["id"]])
        meta["rooms"] = rooms
        # --- props
        props = []
        for pr in spec.get("props", []):
            t = pr["type"]
            e = c.by_id[pr["room"]]
            if t == "painting":
                a = math.radians(pr["angle"])
                d = np.array([math.cos(a), 0.0, math.sin(a)], np.float32)
                # Paint where the wall is a panel: upright and flat across the whole picture (the painters chose
                # such faces; a picture over a bulge projects into the air). Near the height and spot asked for.
                best = None
                size = float(pr.get("size", 2.0))
                side = np.array([-d[2], 0.0, d[0]], np.float32)
                for dy in (0.0, 0.3, 0.6, -0.3, 0.9, 1.2):
                    for ds in (0.0, -0.6, 0.6, -1.2, 1.2):
                        for da in (0.0, -0.3, 0.3):
                            dd = np.array([math.cos(a + da), 0.0, math.sin(a + da)], np.float32)
                            frm = np.asarray(pr["from"], np.float32) + side * ds + np.array([0, dy, 0], np.float32)
                            h_ = self.raycast_solid(frm, dd)
                            if h_ is None:
                                continue
                            n_ = self.gradient_at(h_[None].astype(np.float32))[0]
                            rough = self._panel_rough(h_, n_, size)
                            score = rough + abs(float(n_[1])) * 0.6 + abs(dy) * 0.08 + abs(ds) * 0.08 + abs(da) * 0.3
                            if best is None or score < best[0]:
                                best = (score, h_, n_, rough)
                if best is None:
                    print("  painting %s: no wall" % pr["image"])
                    continue
                hit, n = best[1], best[2]
                self.log("  painting %s: panel relief %.2f m" % (pr["image"], best[3]))
                if abs(float(n[1])) > 0.6:
                    print("  painting %s: wall leans (n.y %.2f)" % (pr["image"], n[1]))
                props.append({"type": t, "room": e.id, "image": pr["image"], "pos": [float(v) for v in hit],
                              "normal": [float(v) for v in n], "size": pr.get("size", 2.0)})
            elif t == "bones":
                for k in range(int(pr["count"])):
                    rr = pr["radius"] * math.sqrt(rng.uniform())
                    th = rng.uniform(0, 2 * math.pi)
                    x = pr["at"][0] + rr * math.cos(th)
                    z = pr["at"][1] + rr * math.sin(th)
                    y = self.snap(x, z, e)
                    if np.isfinite(y):
                        props.append({"type": "bone", "room": e.id, "pos": [x, y, z], "yaw": float(rng.uniform(0, 6.283)),
                                      "variant": int(rng.integers(0, 4)), "scale": float(rng.uniform(0.8, 1.25))})
            elif t == "rope":
                top = pr["top"]
                bot = pr["bottom"]
                yt = self.snap(top[0], top[1], e, 0.6, guess=pr.get("top_y", self.floor_guess(e)))
                yb = self.snap(bot[0], bot[1], e, 0.6, guess=pr.get("bottom_y", self.floor_guess(e)))
                props.append({"type": t, "room": e.id, "top": [top[0], yt, top[1]], "bottom": [bot[0], yb, bot[1]]})
            else:
                x, z = pr["at"]
                y = self.snap(x, z, e)
                if not np.isfinite(y):
                    print("  prop %s in %s: no floor at %s" % (t, e.id, pr["at"]))
                    continue
                q = {k: v for k, v in pr.items() if k not in ("at",)}
                q["pos"] = [float(x), float(y), float(z)]
                props.append(q)
        meta["props"] = props
        # --- formations
        meta["formations"] = self._formations(rng)
        # --- water
        water_mesh, water_meta = self._water()
        meta["water"] = water_meta
        meta["falls"] = []
        for f in spec.get("falls", []):
            lip = f["lip"]
            meta["falls"].append({"id": f["id"], "lip": lip, "dir": f["dir"], "width": f["width"],
                                  "bottom": [lip[0] + f["dir"][0] * 1.6, f["pool_level"], lip[2] + f["dir"][1] * 1.6]})
        # --- lights
        lights = []
        for L in spec.get("lights", []):
            if L["type"] == "skylight":
                e = c.by_id[L["shaft"]]
                top = e.axis[-1]
                bottom = e.axis[0]
                fy = self.floor_under(bottom[0], bottom[1], bottom[2])
                lights.append({"type": "skylight", "top": [float(v) for v in top], "bottom": [float(v) for v in bottom],
                               "floor": float(fy) if np.isfinite(fy) else float(bottom[1] - 15),
                               "radius": float(np.min(e.r))})
            else:
                e = c.by_id[L["room"]]
                x, z = L["at"]
                y = self.snap(x, z, e)
                lights.append({"type": L["type"], "room": e.id, "pos": [x, y + 2.2, z]})
        meta["lights"] = lights
        # --- sound emitters
        em = []
        for f in meta["falls"]:
            em.append({"type": "waterfall", "pos": [(f["lip"][k] + f["bottom"][k]) * 0.5 for k in range(3)]})
        for w in spec.get("water", []):
            if "profile" in w:
                pr = w["profile"]
                em.append({"type": "stream", "pos": [pr[len(pr) // 2][0], pr[len(pr) // 2][2] + 0.2, pr[len(pr) // 2][1]]})
        for sp in spec.get("sumps", []):
            em.append({"type": "sump", "pos": sp["at"]})
        drips = sorted(meta["formations"]["stalactites"], key=lambda r: -r[3])
        chosen = []
        for r in drips:
            p = np.array(r[:3])
            if all(np.linalg.norm(p - q) > 7.0 for q in chosen):
                chosen.append(p)
            if len(chosen) >= 28:
                break
        for p in chosen:
            em.append({"type": "drip", "pos": [float(v) for v in p]})
        for L in lights:
            if L["type"] == "mouth":
                em.append({"type": "wind", "pos": L["pos"]})
            if L["type"] == "skylight":
                em.append({"type": "wind_high", "pos": L["bottom"]})
        cav = c.by_id.get("cavern")
        if cav is not None:
            em.append({"type": "bats", "pos": [float(cav.c[0] + 6), float(cav.c[1] + cav.b - 2.5), float(cav.c[2] + 4)]})
        for q in em:
            q["room"] = self.room_at(q["pos"])
        meta["emitters"] = em
        # --- grids
        self._write_grids(os.path.join(out_dir, "grids.bin"))
        with open(os.path.join(out_dir, "water.bin"), "wb") as f:
            raw = water_mesh
            f.write(struct.pack("<I", len(raw)))
            f.write(zlib.compress(raw, 6))
        meta["hole_cells"] = int(self.hole.sum())
        meta["stats"] = {"triangles": int(sum(ch["tris"] for ch in self.chunks)), "chunks": len(self.chunks),
                         "stalactites": len(meta["formations"]["stalactites"]),
                         "stalagmites": len(meta["formations"]["stalagmites"]),
                         "columns": len(meta["formations"]["columns"])}
        with open(os.path.join(out_dir, "meta.json"), "w") as f:
            json.dump(meta, f, separators=(",", ":"), default=_jsonable)
        return meta

    def room_at(self, p):
        cn, step = self.cam
        i = np.clip(((np.asarray(p) - self.cave.lo) / step).astype(int), 0, cn - 1)
        r = int(self.cam_room[i[0], i[1], i[2]])
        if r < 0:
            # nearest room cell around
            best = None
            for dx in (-1, 0, 1):
                for dy in (-1, 0, 1):
                    for dz in (-1, 0, 1):
                        j = np.clip(i + [dx, dy, dz], 0, cn - 1)
                        rr = int(self.cam_room[j[0], j[1], j[2]])
                        if rr >= 0:
                            best = rr
            r = best if best is not None else -1
        return self.cave.elements[r].id if r >= 0 else ""

    def _los(self, A_, B_):
        d = B_ - A_
        L = np.linalg.norm(d, axis=1)
        steps = int(np.ceil(L.max() / 0.4)) + 1
        clear = np.ones(len(A_), np.bool_)
        for k in range(1, steps):
            t = np.minimum(k * 0.4 / np.maximum(L, 1e-3), 1.0)
            p = A_ + d * t[:, None]
            ic = np.clip(self._cells(p), 0, self.ns - 1)
            clear &= ~self.solid[ic[:, 0], ic[:, 1], ic[:, 2]]
            if not clear.any():
                return False
        return bool(clear.any())

    def _formations(self, rng):
        c = self.cave
        V = self.rock_v
        N = self.rock_n
        gi = self.rock_gi
        drip = self.attrs["drip"][gi]
        wet = self.attrs["wet"][gi]
        roots = self.attrs["roots"][gi]
        sky = self.sky_v[gi]
        n = c.noise
        cluster = smoothstep(-0.12, 0.38, n.fbm(V[:, 0], V[:, 1], V[:, 2], 0.16, 2))
        ceil_c = (N[:, 1] < -0.72) & (drip > 0.05)
        # one candidate per 0.55 m cell
        cells = np.floor(V[:, [0, 1, 2]] / 0.55).astype(np.int64)
        key = (cells[:, 0] * 73856093) ^ (cells[:, 1] * 19349663) ^ (cells[:, 2] * 83492791)
        _, first = np.unique(key, return_index=True)
        uniq = np.zeros(len(V), np.bool_)
        uniq[first] = True
        cand = uniq & ceil_c
        roll = rng.uniform(size=len(V))
        acc = cand & (roll < drip * cluster * 0.55)
        idx = np.nonzero(acc)[0]
        floors = self.floor_under(V[idx, 0], V[idx, 1] - 0.3, V[idx, 2])
        clear = V[idx, 1] - floors
        corr = self.corridor_distance(V[idx, 0], V[idx, 2])
        tites, mites, cols = [], [], []
        for k, i in enumerate(idx):
            x, y, z = (float(v) for v in V[i])
            cl = float(clear[k]) if np.isfinite(clear[k]) else 99.0
            in_corr = corr[k] < 1.15
            L = 0.1 + float(rng.gamma(1.5, 0.3)) * (0.45 + drip[i])
            L = min(L, 2.8, 0.38 * cl)
            if in_corr:
                L = min(L, max(0.06, cl - 2.1))
            if L < 0.07:
                continue
            r = 0.03 + L * 0.1 * float(rng.uniform(0.75, 1.3))
            yaw = float(rng.uniform(0, 6.283))
            if np.isfinite(clear[k]) and not in_corr and rng.uniform() < 0.25 + 0.5 * wet[i]:
                fy = float(floors[k])
                Hm = L * float(rng.uniform(0.45, 1.25))
                if cl < 3.6 and L > 0.4 and rng.uniform() < 0.3:
                    cols.append([x, fy - 0.1, z, cl + 0.15, max(r * 1.25, 0.12 + 0.05 * cl), yaw])
                    continue
                Hm = min(Hm, cl - L - 0.3)
                if Hm > 0.08:
                    jx = x + float(rng.normal(0, 0.06))
                    jz = z + float(rng.normal(0, 0.06))
                    mites.append([jx, fy - 0.04, jz, Hm, 0.05 + Hm * 0.21 * float(rng.uniform(0.8, 1.3)), yaw])
            tites.append([x, y + 0.04, z, L, r, yaw])
        # roots through the ceiling near the light of the mouths
        rts = []
        rc = np.nonzero((N[:, 1] < -0.4) & (roots > 0.35) & uniq)[0]
        for i in rc:
            if rng.uniform() < 0.35:
                x, y, z = (float(v) for v in V[i])
                rts.append([x, y + 0.05, z, float(rng.uniform(0.35, 1.5)), float(rng.uniform(0, 6.283))])
        # loose rock on the floors by the walls (breakdown), off the walking line
        fl = np.nonzero((N[:, 1] > 0.72) & uniq & (sky < 0.5))[0]
        ao = self.attrs.get("ao_v")
        corr_f = self.corridor_distance(V[fl, 0], V[fl, 2])
        rub = []
        for k, i in enumerate(fl):
            if rng.uniform() > 0.16:
                continue
            small = corr_f[k] < 1.3
            s = float(rng.uniform(0.08, 0.22) if small else rng.gamma(1.4, 0.18) + 0.12)
            x, y, z = (float(v) for v in V[i])
            rub.append([x, y - s * 0.25, z, min(s, 1.1), float(rng.uniform(0, 6.283)), int(rng.integers(0, 4))])
        print("formations: %d stalactites, %d stalagmites, %d columns, %d roots, %d rubble" % (len(tites), len(mites), len(cols), len(rts), len(rub)))
        r4 = lambda L: [[round(v, 3) if isinstance(v, float) else v for v in row] for row in L]
        return {"stalactites": r4(tites), "stalagmites": r4(mites), "columns": r4(cols), "roots": r4(rts), "rubble": r4(rub)}

    def _level_at(self, w, x, z):
        if "level" in w:
            return np.full(np.shape(x), w["level"], np.float32)
        prof = np.asarray(w["profile"], np.float32)
        best = np.full(np.shape(x), np.inf, np.float32)
        lvl = np.zeros(np.shape(x), np.float32)
        P = np.stack([x, z], -1)
        for i in range(len(prof) - 1):
            a = prof[i, :2]
            b = prof[i + 1, :2]
            ab = b - a
            t = np.clip(((P - a) @ ab) / float(ab @ ab), 0, 1)
            d = np.linalg.norm(P - (a + t[..., None] * ab), axis=-1)
            sel = d < best
            best = np.where(sel, d, best)
            lvl = np.where(sel, prof[i, 2] + (prof[i + 1, 2] - prof[i, 2]) * t, lvl)
        return lvl

    def _flow_at(self, w, x, z):
        fl = np.asarray(w.get("flow", []), np.float32)
        if len(fl) == 0:
            return np.zeros(np.shape(x) + (3,), np.float32)
        P = np.stack([x, z], -1)
        d2 = np.sum((P[..., None, :] - fl[None, :, :2]) ** 2, -1) + 1.0
        wgt = 1.0 / d2 ** 1.5
        wgt /= wgt.sum(-1, keepdims=True)
        dirs = fl[:, 2:4] / np.linalg.norm(fl[:, 2:4], axis=1, keepdims=True)
        v = wgt @ (dirs * fl[:, 4:5])
        sp = np.linalg.norm(v, axis=-1, keepdims=True)
        return np.concatenate([v / np.maximum(sp, 1e-4), sp], -1)

    def _water(self):
        """Water surfaces (1 m quads, edges tucked into the rock) and the 0.5 m water grid for gameplay."""
        c = self.cave
        nx, nz = self.ns[0], self.ns[2]
        self.water_level = np.full((nx, nz), np.nan, np.float32)
        self.water_flow = np.zeros((nx, nz, 3), np.float32)
        verts = []
        cols = []
        idx = []
        metas = []
        for wi, w in enumerate(c.spec.get("water", [])):
            x0, x1, z0, z1 = w["box"]
            # gameplay grid (0.5 m)
            ix0 = max(int((x0 - c.lo[0]) / c.vox), 0)
            ix1 = min(int((x1 - c.lo[0]) / c.vox) + 1, nx)
            iz0 = max(int((z0 - c.lo[2]) / c.vox), 0)
            iz1 = min(int((z1 - c.lo[2]) / c.vox) + 1, nz)
            gx = c.lo[0] + np.arange(ix0, ix1) * c.vox
            gz = c.lo[2] + np.arange(iz0, iz1) * c.vox
            X, Z = np.meshgrid(gx, gz, indexing="ij")
            lvl = self._level_at(w, X, Z)
            f = self.floor_under(X, lvl, Z)
            cl = self.ceil_over(X, lvl, Z)
            # (a hand of air over it: where the roof dips into the water the surface stops, its edge tucked under)
            wet = np.isfinite(f) & (f < lvl - 0.03) & (cl > lvl + 0.25)
            sub = self.water_level[ix0:ix1, iz0:iz1]
            sub[wet] = lvl[wet]
            flow = self._flow_at(w, X, Z)
            self.water_flow[ix0:ix1, iz0:iz1][wet] = flow[wet]
            # surface mesh on 1 m cells (every other sample), dilated so the edge runs under the rock
            wet1 = wet[::2, ::2]
            wet1 = self._dilate(wet1, 1)
            X1, Z1 = X[::2, ::2], Z[::2, ::2]
            L1 = lvl[::2, ::2]
            depth = np.where(np.isfinite(f), lvl - f, 0.0)[::2, ::2]
            F1 = flow[::2, ::2]
            cells = np.argwhere(wet1)
            base = sum(len(v) for v in verts)
            vv = []
            cc = []
            for (i, j) in cells:
                xa, za = X1[i, j] - 0.5, Z1[i, j] - 0.5
                L = float(L1[i, j])
                dpt = float(np.clip(depth[i, j], 0, 4))
                fx, fz, sp = (float(v) for v in F1[i, j])
                for (dx, dz) in ((0, 0), (1, 0), (1, 1), (0, 1)):
                    vv.append([xa + dx, L, za + dz])
                    cc.append([fx * 0.5 + 0.5, fz * 0.5 + 0.5, min(sp, 1.0), dpt / 4.0])
            n0 = base
            for k in range(len(cells)):
                a = n0 + 4 * k
                idx.append([a, a + 2, a + 1])
                idx.append([a, a + 3, a + 2])
            if vv:
                verts.append(np.asarray(vv, np.float32))
                cols.append(np.asarray(cc, np.float32))
            metas.append({"id": w["id"], "level": float(np.nanmax(lvl[wet])) if wet.any() else 0.0,
                          "box": w["box"], "rooms": w.get("rooms", []), "cells": int(wet.sum()),
                          "stream": "profile" in w})
        V = np.concatenate(verts) if verts else np.zeros((0, 3), np.float32)
        C = np.clip(np.concatenate(cols) * 255 + 0.5, 0, 255).astype(np.uint8) if cols else np.zeros((0, 4), np.uint8)
        I = np.asarray(idx, np.uint32).ravel()
        buf = (struct.pack("<4sII", b"CVW1", len(V), len(I)) + V.astype("<f4").tobytes()
               + np.asarray(C, np.float32).astype("<f4").tobytes() + I.astype("<u4").tobytes())  # RGBA float 0..1
        print("water: %d vertices" % len(V))
        return buf, metas

    def _write_grids(self, path):
        c = self.cave
        nx, nz = self.ns[0], self.ns[2]
        cn, step = self.cam
        buf = bytearray()
        buf += struct.pack("<4sIII", b"CVG1", nx, nz, self.floors.shape[2])
        buf += struct.pack("<3f", float(c.lo[0]), float(c.lo[2]), float(c.vox))
        fl = np.where(np.isfinite(self.floors), self.floors, -1000.0).astype("<f4")
        ce = np.where(np.isnan(self.ceils), -1000.0, np.where(np.isinf(self.ceils), 10000.0, self.ceils)).astype("<f4")
        buf += fl.transpose(1, 0, 2).tobytes()   # row-major by z, then x, then level
        buf += ce.transpose(1, 0, 2).tobytes()
        buf += self.hole.T.astype(np.uint8).tobytes()
        wl = np.where(np.isfinite(self.water_level), self.water_level, -1000.0).astype("<f4")
        buf += wl.T.tobytes()
        buf += self.water_flow.transpose(1, 0, 2).astype("<f4").tobytes()
        buf += struct.pack("<3I4f", int(cn[0]), int(cn[1]), int(cn[2]), float(c.lo[0]), float(c.lo[1]), float(c.lo[2]), float(step))
        buf += np.clip(self.cam_vis * 255 + 0.5, 0, 255).astype(np.uint8).transpose(2, 1, 0).tobytes()  # z, y, x
        buf += self.cam_room.astype(np.int8).transpose(2, 1, 0).tobytes()
        raw = bytes(buf)
        with open(path, "wb") as f:
            f.write(struct.pack("<I", len(raw)))
            f.write(zlib.compress(raw, 6))


# ------------------------------------------------------------------------------------------------ previews

def _png(path, img):
    img = np.ascontiguousarray(img.astype(np.uint8))
    h, w = img.shape[:2]
    raw = b"".join(b"\x00" + img[y].tobytes() for y in range(h))

    def chunk(t, d):
        cc = struct.pack(">I", len(d)) + t + d
        return cc + struct.pack(">I", zlib.crc32(t + d) & 0xFFFFFFFF)

    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0))
                + chunk(b"IDAT", zlib.compress(raw, 6)) + chunk(b"IEND", b""))


def splat_view(V, N, C, cam, look, path, w=960, h=540, fov=70.0, near=0.3, far=400.0):
    """Point-splat preview of vertices V (normals N, base colours C 0..1) from a pinhole camera."""
    cam = np.asarray(cam, np.float32)
    fwd = np.asarray(look, np.float32) - cam
    fwd /= np.linalg.norm(fwd)
    right = np.cross(fwd, [0, 1, 0])
    right /= np.linalg.norm(right)
    up = np.cross(right, fwd)
    rel = V - cam
    zc = rel @ fwd
    m = (zc > near) & (zc < far)
    rel, zc, Nn, Cc = rel[m], zc[m], N[m], C[m]
    f = 0.5 * h / math.tan(math.radians(fov) * 0.5)
    sx = (rel @ right) / zc * f + w * 0.5
    sy = -(rel @ up) / zc * f + h * 0.5
    light = np.clip(-(rel / np.linalg.norm(rel, axis=1, keepdims=True) * Nn).sum(1), 0, 1) * 0.75 + 0.25
    col = Cc * light[:, None] * np.clip(1.6 - zc / far * 1.5, 0.2, 1.0)[:, None]
    zbuf = np.full((h, w), np.inf, np.float32)
    img = np.zeros((h, w, 3), np.float32)
    img[:] = (0.08, 0.1, 0.14)
    rad = np.clip((0.45 / zc * f).astype(int), 1, 6)
    order = np.argsort(-zc)
    for r in range(1, 7):
        sel = order[rad[order] == r]
        if len(sel) == 0:
            continue
        for dx in range(-r // 2, r // 2 + 1):
            for dy in range(-r // 2, r // 2 + 1):
                px = (sx[sel] + dx).astype(int)
                py = (sy[sel] + dy).astype(int)
                ok = (px >= 0) & (px < w) & (py >= 0) & (py < h)
                s2, px, py = sel[ok], px[ok], py[ok]
                zz = zc[s2]
                # nearest wins: sort far→near and let later writes overwrite
                o = np.argsort(-zz)
                s2, px, py, zz = s2[o], px[o], py[o], zz[o]
                closer = zz < zbuf[py, px]
                zbuf[py[closer], px[closer]] = zz[closer]
                img[py[closer], px[closer]] = col[s2[closer]]
    _png(path, np.clip(img * 255, 0, 255))


def preview(baker, out):
    os.makedirs(out, exist_ok=True)
    c = baker.cave
    # floors map: lowest enclosed floor, coloured by height, hillshaded
    f = baker.floors[..., 0]
    enclosed = np.isfinite(baker.ceils[..., 0]) & np.isfinite(f)
    hgt = np.where(enclosed, f, np.nan)
    lo, hi = np.nanmin(hgt), np.nanmax(hgt)
    t = np.nan_to_num((hgt - lo) / max(hi - lo, 1e-3), nan=0.0)
    img = np.zeros(hgt.shape + (3,), np.float32)
    img[..., 0] = 0.2 + 0.8 * t
    img[..., 1] = 0.35 + 0.4 * (1 - abs(t - 0.5) * 2)
    img[..., 2] = 1.0 - t
    img[~enclosed] = 0.12
    img[baker.hole] = (1.0, 0.2, 0.9)
    _png(os.path.join(out, "floors.png"), np.clip(img.transpose(1, 0, 2) * 255, 0, 255))
    print("floor range %.1f .. %.1f" % (lo, hi))


def main():
    args = sys.argv[1:]
    cave_id = args[0] if args else "three_fires"
    prev = None
    if "--preview" in args:
        prev = args[args.index("--preview") + 1]
    spec = json.load(open(os.path.join(ROOT, "data", "caves", cave_id + ".json")))
    load_heights()
    cave = Cave(spec)
    print("box", cave.lo, cave.hi, "cells", cave.dims, "chunks", cave.nchunks)
    baker = Baker(cave)
    baker.run_chunks()
    out_dir = os.path.join(ROOT, "assets", "caves", cave_id)
    baker.finish(out_dir)
    meta = baker.extras(out_dir)
    print("stats", meta["stats"])
    if prev:
        preview(baker, prev)
    return baker


if __name__ == "__main__":
    B = main()
