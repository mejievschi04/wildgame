#!/usr/bin/env python3
"""Moves the baked caves (assets/caves/<id>, data/caves/<id>.json) to other ground, together: every coordinate is
shifted by a whole number of terrain cells, so the rock, the routes and the hillside keep exactly the shape they were
baked and tested in. tools/bake_realm.py transplants the hillside they were cut into (tools/reference/cave_hills.npz).
Run once per move:  python tools/move_caves.py <id> <dx cells> <dz cells>"""
import json
import struct
import sys
import zlib
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parent.parent
CELL = 8400.0 / 4096


def load(p):
    b = p.read_bytes()
    return bytearray(zlib.decompress(b[4:]))


def save(p, raw):
    p.write_bytes(struct.pack("<I", len(raw)) + zlib.compress(bytes(raw), 6))


def shift_verts(raw, at, n, d):
    v = np.frombuffer(raw, "<f4", n * 3, at).reshape(-1, 3) + np.array(d, "<f4")
    raw[at:at + n * 12] = v.astype("<f4").tobytes()


def move(cave, cx, cz):
    dx, dz = cx * CELL, cz * CELL
    d3 = (dx, 0.0, dz)
    out = ROOT / "assets/caves" / cave
    for p in out.glob("chunk_*.bin"):
        raw = load(p)
        surfaces = struct.unpack_from("<I", raw, 8)[0]
        box = struct.unpack_from("<6f", raw, 12)
        struct.pack_into("<6f", raw, 12, *(box[i] + d3[i % 3] for i in range(6)))
        o = 36
        for _ in range(surfaces):
            _, nv, ni = struct.unpack_from("<III", raw, o)
            shift_verts(raw, o + 12, nv, d3)
            o += 12 + nv * (12 + 12 + 16 + 4) + ni * 4
        assert o == len(raw), (p, o, len(raw))
        save(p, raw)
    p = out / "water.bin"
    if p.exists():
        raw = load(p)
        shift_verts(raw, 12, struct.unpack_from("<I", raw, 4)[0], d3)
        save(p, raw)
    raw = load(out / "grids.bin")
    nx, nz, levels = struct.unpack_from("<III", raw, 4)
    x, z = struct.unpack_from("<2f", raw, 16)
    struct.pack_into("<2f", raw, 16, x + dx, z + dz)
    o = 28 + nx * nz * (levels * 8 + 1 + 4 + 12) + 12
    x, y, z = struct.unpack_from("<3f", raw, o)
    struct.pack_into("<3f", raw, o, x + dx, y, z + dz)
    save(out / "grids.bin", raw)

    def pt(v):
        return [v[0] + dx, v[1], v[2] + dz] + list(v[3:])

    def box4(v):
        return [v[0] + dx, v[1] + dx, v[2] + dz, v[3] + dz]

    m = json.loads((out / "meta.json").read_text(encoding="utf8"))
    m["lo"], m["hi"] = pt(m["lo"]), pt(m["hi"])
    for r in m["chunks"] + m["rooms"]:
        r["aabb"] = pt(r["aabb"][:3]) + pt(r["aabb"][3:])
    m["route"] = [pt(q) for q in m["route"]]
    m["side_routes"] = [[pt(q) for q in r] for r in m["side_routes"]]
    m["formations"] = {k: [pt(q) for q in v] for k, v in m["formations"].items()}
    for r in m["water"]:
        r["box"] = box4(r["box"])
    for r in m["props"] + m["lights"] + m["emitters"] + m["falls"]:
        for k in ("pos", "top", "bottom", "lip"):
            if isinstance(r.get(k), list):
                r[k] = pt(r[k])
    (out / "meta.json").write_text(json.dumps(m, ensure_ascii=False, separators=(",", ":")), encoding="utf8")

    # the authored plan: walk it by key
    def walk(v, key=""):
        if isinstance(v, dict):
            return {k: walk(q, k) for k, q in v.items()}
        if isinstance(v, list) and v and all(isinstance(q, (int, float)) for q in v):
            if key == "box" and len(v) == 4:
                return [round(q, 3) for q in box4(v)]
            if key in ("flow", "profile") or (key in PLACES and len(v) == 2):
                return [round(v[0] + dx, 3), round(v[1] + dz, 3)] + v[2:]
            if key in PLACES:
                return [round(q, 3) for q in pt(v)]
            return v
        if isinstance(v, list):
            return [walk(q, key) for q in v]
        return v
    p = ROOT / "data/caves" / (cave + ".json")
    p.write_text(json.dumps(walk(json.loads(p.read_text(encoding="utf8"))), ensure_ascii=False, indent=1), encoding="utf8")


PLACES = {"points", "center", "at", "from", "top", "bottom", "lip"}
if __name__ == "__main__":
    move(sys.argv[1], int(sys.argv[2]), int(sys.argv[3]))
