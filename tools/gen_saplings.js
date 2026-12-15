#!/usr/bin/env node
// Young firs and pines: a tapered trunk and whorls of branch cards cut from the twig atlases of Poly Haven's
// fir_sapling_medium and pine_sapling_medium (CC0). The scans themselves had been decimated to 4000 triangles, which
// tore their needles and boughs into loose black shards. Keeps each file's materials, name and height.
//   node tools/gen_saplings.js        (from anywhere; then import with the editor or --import)
const fs = require('fs'), path = require('path');
const DIR = path.resolve(__dirname, '../assets/models/plants');

// a card in atlas pixels: where the stem starts, where the tip ends, half the width
const FIR = [
  { from: [494, 812], to: [512, 395], half: 172 },
  { from: [828, 398], to: [852, 25], half: 180 },
  { from: [313, 338], to: [296, 25], half: 116 },
];
const PINE = [
  { from: [140, 400], to: [126, 22], half: 112 },
  { from: [700, 470], to: [985, 420], half: 108 },
];
const TREES = [
  { file: 'SM_FirSaplingM_01', cards: FIR, h: 8.7, r: 1.75, whorls: 24, per: 7, droop: 0.16, lift: 0.30, seed: 11 },
  { file: 'SM_FirSaplingM_02', cards: FIR, h: 7.6, r: 1.6, whorls: 21, per: 7, droop: 0.20, lift: 0.22, seed: 23 },
  { file: 'SM_FirSaplingM_03', cards: FIR, h: 5.8, r: 1.45, whorls: 17, per: 7, droop: 0.12, lift: 0.34, seed: 37 },
  { file: 'SM_PineSaplingM_01', cards: PINE, h: 9.6, r: 1.75, whorls: 13, per: 6, droop: -0.10, lift: 0.42, seed: 41, tuft: true },
  { file: 'SM_PineSaplingM_02', cards: PINE, h: 8.2, r: 1.7, whorls: 12, per: 6, droop: -0.12, lift: 0.36, seed: 53, tuft: true },
  { file: 'SM_PineSaplingM_03', cards: PINE, h: 6.5, r: 1.45, whorls: 10, per: 6, droop: -0.10, lift: 0.45, seed: 67, tuft: true },
];

const add = (a, b, k = 1) => [a[0] + b[0] * k, a[1] + b[1] * k, a[2] + b[2] * k];
const cross = (a, b) => [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]];
const norm = (a) => { const l = Math.hypot(...a) || 1; return [a[0] / l, a[1] / l, a[2] / l]; };
const mesh = () => ({ p: [], n: [], uv: [], i: [] });

function tube(m, pts, radii, sides, vlen) {
  const base = m.p.length;
  pts.forEach((c, k) => {
    const t = norm(add(pts[Math.min(k + 1, pts.length - 1)], pts[Math.max(k - 1, 0)], -1));
    const a = norm(cross(t, Math.abs(t[1]) > 0.9 ? [1, 0, 0] : [0, 1, 0])), b = cross(t, a);
    for (let s = 0; s <= sides; s++) {
      const w = (s / sides) * Math.PI * 2, d = add([a[0] * Math.cos(w), a[1] * Math.cos(w), a[2] * Math.cos(w)], b, Math.sin(w));
      m.p.push(add(c, d, radii[k])); m.n.push(d); m.uv.push([vlen * k / (pts.length - 1), s / sides]);
    }
  });
  for (let k = 0; k < pts.length - 1; k++) for (let s = 0; s < sides; s++) {
    const a = base + k * (sides + 1) + s, b = a + sides + 1;
    m.i.push(a, a + 1, b, b, a + 1, b + 1);
  }
}

// one branch card: two halves folded a little along the stem, bent once on the way out
function card(m, c, at, dir, len, roll, bend, axisAt) {
  const L = Math.hypot(c.to[0] - c.from[0], c.to[1] - c.from[1]);
  const u = [(c.to[0] - c.from[0]) / L, (c.to[1] - c.from[1]) / L], v = [-u[1], u[0]];
  let side = norm(cross(dir, [0, 1, 0])); let up = cross(side, dir);
  side = norm(add([side[0] * Math.cos(roll), side[1] * Math.cos(roll), side[2] * Math.cos(roll)], up, Math.sin(roll)));
  up = cross(side, dir);
  const half = len * c.half / L, base = m.p.length;
  for (let k = 0; k <= 2; k++) {
    const t = k / 2, mid = add(add(at, dir, len * t), [0, -1, 0], bend * len * t * t);
    for (let s = -1; s <= 1; s++) {
      const p = add(add(mid, side, half * s), up, -Math.abs(s) * half * 0.22);
      m.p.push(p);
      // lit as a soft crown, not as separate flat cards
      m.n.push(norm(add(add(norm([p[0] - axisAt[0], 0.25, p[2] - axisAt[2]]), [0, 1, 0], 0.75), up, 0.35)));
      m.uv.push([0, 1].map((q) => (c.from[q] + u[q] * L * t + v[q] * c.half * s) / 1024));
    }
  }
  for (let k = 0; k < 2; k++) for (let s = 0; s < 2; s++) {
    const a = base + k * 3 + s, b = a + 3;
    m.i.push(a, b, a + 1, a + 1, b, b + 1);
  }
}

function build(t) {
  let state = t.seed * 7919;
  const rnd = (a = 0, b = 1) => { state = (state * 1103515245 + 12345) % 2147483648; return a + (b - a) * state / 2147483648; };
  const bark = mesh(), twig = mesh();
  const lean = [rnd(-0.12, 0.12), rnd(-0.12, 0.12)], R = t.h * 0.0105 + 0.015;
  const axis = (y) => { const k = y / t.h; return [Math.sin(k * 2.6) * lean[0], y, Math.sin(k * 2.1) * lean[1]]; };
  const ks = [-0.02, 0.04, 0.2, 0.4, 0.6, 0.8, 0.97];
  tube(bark, ks.map((k) => axis(k * t.h)), ks.map((k) => R * (k < 0.02 ? 1.35 : 1 - 0.93 * k)), 7, t.h * 0.35);
  let turn = 0;
  for (let w = 0; w < t.whorls; w++) {
    const k = w / (t.whorls - 1), y = t.h * (0.07 + 0.87 * Math.pow(k, 0.92));
    const reach = t.r * (t.tuft ? Math.pow(1 - k, 0.7) : Math.pow(1 - k, 0.8)) * (w === 0 ? 0.8 : 1) + 0.28;
    const n = Math.max(3, Math.round(t.per * (0.7 + 0.3 * (1 - k))));
    turn += 2.4;
    for (let b = 0; b < n; b++) {
      const a = turn + (b / n) * Math.PI * 2 + rnd(-0.25, 0.25), len = reach * rnd(0.78, 1.12);
      const rise = t.lift * (0.35 + k) + rnd(-0.1, 0.1);
      const dir = norm([Math.cos(a), rise, Math.sin(a)]), at = axis(y + rnd(-0.12, 0.12) * t.h / t.whorls);
      if (!t.tuft) {
        card(twig, t.cards[Math.floor(rnd(0, t.cards.length))], add(at, dir, -0.03), dir, len, rnd(-0.25, 0.25), t.droop, at);
        if (len > 0.6) card(twig, t.cards[Math.floor(rnd(0, 2))], add(at, dir, len * 0.12), norm(add(dir, [0, 1, 0], 0.3)), len * 0.62, rnd(0.7, 1.2) * (b % 2 ? 1 : -1), t.droop, at);
        continue;
      }
      // a pine carries its needles in brushes along and at the end of a bare bough
      const end = add(at, dir, len * 0.72), q = Math.min(0.62, 0.3 + len * 0.22);
      tube(bark, [at, add(add(at, dir, len * 0.4), [0, -1, 0], 0.03 * len), end], [R * 0.3 * (1 - 0.6 * k), R * 0.22 * (1 - 0.6 * k), 0.005], 3, len * 0.4);
      const perp = norm(cross(dir, [0, 1, 0]));
      card(twig, t.cards[0], add(end, dir, -q * 0.35), norm(add(dir, [0, 1, 0], 0.25)), q, 0.2, 0, at);
      card(twig, t.cards[1], add(end, dir, -q * 0.35), norm(add(dir, [0, 1, 0], 0.25)), q, 1.6, 0, at);
      for (const [f, sg] of [[0.62, 1], [0.5, -1], [0.34, 1], [0.24, -1]]) {
        if (len * f < 0.16) continue;
        card(twig, t.cards[b % 2], add(at, dir, len * f), norm(add(add(dir, perp, 0.85 * sg), [0, 1, 0], 0.3)), q * rnd(0.8, 1.05), rnd(-0.5, 0.5), 0, at);
      }
    }
  }
  const top = axis(t.h * 0.93);   // the leader
  for (let q = 0; q < 2; q++) card(twig, t.cards[t.tuft ? 0 : 2], top, norm([0.02, 1, 0.03]), t.h * 0.07 + 0.08, q * Math.PI / 2, 0, [top[0] - 0.01, 0, top[2]]);
  return [bark, twig];
}

for (const t of TREES) {
  const file = path.join(DIR, t.file + '.gltf'), g = JSON.parse(fs.readFileSync(file, 'utf8'));
  const keep = g.meshes[0].primitives.filter((p) => !/dead/.test(g.materials[p.material].name)).slice(0, 2);
  const chunks = []; let off = 0;
  g.accessors = []; g.bufferViews = [];
  const put = (arr, type, comps, target, extra) => {
    const b = Buffer.from(arr.buffer, arr.byteOffset, arr.byteLength), pad = (4 - (b.length % 4)) % 4;
    g.bufferViews.push({ buffer: 0, byteOffset: off, byteLength: b.length, target });
    g.accessors.push({ bufferView: g.bufferViews.length - 1, componentType: arr instanceof Float32Array ? 5126 : 5123, count: arr.length / comps, type, ...extra });
    chunks.push(b, Buffer.alloc(pad)); off += b.length + pad;
    return g.accessors.length - 1;
  };
  const parts = build(t);
  g.meshes[0].primitives = parts.map((m, k) => {
    const lo = [0, 1, 2].map((c) => Math.min(...m.p.map((p) => p[c]))), hi = [0, 1, 2].map((c) => Math.max(...m.p.map((p) => p[c])));
    return {
      attributes: {
        POSITION: put(new Float32Array(m.p.flat()), 'VEC3', 3, 34962, { min: lo.map(Math.fround), max: hi.map(Math.fround) }),
        NORMAL: put(new Float32Array(m.n.flat()), 'VEC3', 3, 34962),
        TEXCOORD_0: put(new Float32Array(m.uv.flat()), 'VEC2', 2, 34962),
      },
      indices: put(new Uint16Array(m.i), 'SCALAR', 1, 34963), material: keep[k].material,
    };
  });
  const bin = Buffer.concat(chunks);
  g.buffers = [{ byteLength: bin.length, uri: t.file + '.bin' }];
  fs.writeFileSync(path.join(DIR, t.file + '.bin'), bin);
  fs.writeFileSync(file, JSON.stringify(g, null, '\t'));
  // the importer's own LODs tear cards apart
  const imp = file + '.import';
  fs.writeFileSync(imp, fs.readFileSync(imp, 'utf8').replace('meshes/generate_lods=true', 'meshes/generate_lods=false'));
  console.log(t.file, 'trunk', parts[0].i.length / 3, 'cards', parts[1].i.length / 3, 'tris');
}
