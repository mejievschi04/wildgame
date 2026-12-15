#!/usr/bin/env node
// Original alder (Alnus glutinosa) leaf atlas for the SM_Alder_* tree cards. Run from the project root:
//   node tools/alder/gen_alder_atlas.js
// Everything is drawn procedurally here (no photo, no third-party image), so the result is the project's own work.
//
// The tree models' leaf cards keep their UVs: the new atlas has the old T_LeavesCard_D.png's layout (four twig
// clusters side by side, 4:1), at 4x the resolution (4096x1024 = the pixel budget of a 2048x2048 atlas). Each new
// cluster grows inside the old cluster's footprint (its alpha, a little dilated) and along the old twig, so every
// card still shows a twig where it did. The old leaves were lanceolate (willow- or bay-like); an alder leaf is:
//   - obovate to round, widest above the middle, with a wedge-shaped base and a short petiole;
//   - a blunt, often notched (retuse) tip;
//   - a doubly serrate margin, the larger teeth where the lateral veins end (craspedodromous venation);
//   - 6-8 pairs of straight, parallel lateral veins, raised below and sunk above;
//   - dark, glossy green when mature, a lighter yellow-green when young (at the twig tips).
// Albedo is flat-lit (no baked light or shadow): the engine lights the card. Normal (OpenGL, +Y up) and ORM
// (R ambient occlusion, G roughness, B metal) come from the same leaf model. Transparent texels carry the colour
// of the nearest leaf ("edge bleeding"), so mip levels never fade the edges to black or white.

const path = require('path');
const png = require('./png.js');

const ROOT = path.resolve(__dirname, '..', '..');
const TEX = path.join(ROOT, 'assets/models/trees/textures');
const SRC = path.join(TEX, 'T_LeavesCard_D.png');
const SCALE = 4;
const SS = 3;              // supersamples per axis for the leaf edge coverage
const SEED = 20261206;

// --- deterministic random --------------------------------------------------------------------------------------
let rs = SEED >>> 0;
function rnd() { rs = (rs + 0x6D2B79F5) >>> 0; let t = rs; t = Math.imul(t ^ (t >>> 15), t | 1); t ^= t + Math.imul(t ^ (t >>> 7), t | 61); return ((t ^ (t >>> 14)) >>> 0) / 4294967296; }
const rr = (a, b) => a + (b - a) * rnd();
function hash2(x, y) { let h = Math.imul(x | 0, 374761393) + Math.imul(y | 0, 668265263); h = Math.imul(h ^ (h >>> 13), 1274126177); return ((h ^ (h >>> 16)) >>> 0) / 4294967296; }
function vnoise(x, y) {
  const xi = Math.floor(x), yi = Math.floor(y), fx = x - xi, fy = y - yi;
  const sx = fx * fx * (3 - 2 * fx), sy = fy * fy * (3 - 2 * fy);
  const a = hash2(xi, yi), b = hash2(xi + 1, yi), c = hash2(xi, yi + 1), d = hash2(xi + 1, yi + 1);
  return a + (b - a) * sx + (c - a) * sy + (a - b - c + d) * sx * sy;
}
const clamp = (v, a, b) => Math.max(a, Math.min(b, v));
const smooth = (a, b, v) => { const t = clamp((v - a) / (b - a), 0, 1); return t * t * (3 - 2 * t); };
const mix = (a, b, t) => a + (b - a) * t;

// --- the old atlas: footprint and twigs ------------------------------------------------------------------------
const old = png.read(SRC);
const OW = old.w, OH = old.h, W = OW * SCALE, H = OH * SCALE;
const oldA = new Float32Array(OW * OH), stem = new Uint8Array(OW * OH);
for (let i = 0; i < OW * OH; i++) {
  const r = old.data[i * 4], g = old.data[i * 4 + 1], b = old.data[i * 4 + 2], a = old.data[i * 4 + 3];
  oldA[i] = a / 255;
  if (a >= 128 && r > g * 1.08 && r > b * 1.25) stem[i] = 1;
}
// a twig is a line: lone reddish texels (a brown leaf tip, a speck) are not twigs
{
  const keep = new Uint8Array(OW * OH);
  for (let y = 1; y < OH - 1; y++) for (let x = 1; x < OW - 1; x++) {
    if (!stem[y * OW + x]) continue;
    let nb = 0;
    for (let dy = -1; dy <= 1; dy++) for (let dx = -1; dx <= 1; dx++) if ((dx || dy) && stem[(y + dy) * OW + x + dx]) nb++;
    if (nb >= 2) keep[y * OW + x] = 1;
  }
  stem.set(keep);
}
// growth region: the old footprint dilated by 2 old texels, never across the 4-texel (16 new px) atlas border
const grow = new Uint8Array(OW * OH);
for (let y = 0; y < OH; y++) for (let x = 0; x < OW; x++) {
  if (x < 4 || y < 4 || x >= OW - 4 || y >= OH - 4) continue;
  let on = 0;
  for (let dy = -2; dy <= 2 && !on; dy++) for (let dx = -2; dx <= 2; dx++) {
    const xx = x + dx, yy = y + dy;
    if (xx >= 0 && yy >= 0 && xx < OW && yy < OH && oldA[yy * OW + xx] >= 0.5) { on = 1; break; }
  }
  grow[y * OW + x] = on;
}
// distance from the nearest twig texel (old grid, 8-neighbour chamfer), and the direction away from it
const dist = new Float32Array(OW * OH).fill(1e9);
for (let i = 0; i < OW * OH; i++) if (stem[i]) dist[i] = 0;
for (let pass = 0; pass < 2; pass++) {
  const ys = pass ? [OH - 1, -1, -1] : [0, OH, 1], xs = pass ? [OW - 1, -1, -1] : [0, OW, 1];
  for (let y = ys[0]; y !== ys[1]; y += ys[2]) for (let x = xs[0]; x !== xs[1]; x += xs[2]) {
    const i = y * OW + x;
    for (const [dx, dy, c] of [[-1, 0, 1], [0, -1, 1], [-1, -1, 1.414], [1, -1, 1.414]]) {
      const xx = x + (pass ? -dx : dx), yy = y + (pass ? -dy : dy);
      if (xx >= 0 && yy >= 0 && xx < OW && yy < OH) dist[i] = Math.min(dist[i], dist[yy * OW + xx] + c);
    }
  }
}
const growAt = (px, py) => { const x = Math.floor(px / SCALE), y = Math.floor(py / SCALE); return x >= 0 && y >= 0 && x < OW && y < OH && grow[y * OW + x] === 1; };
const footAt = (px, py) => { const x = Math.floor(px / SCALE), y = Math.floor(py / SCALE); return x >= 0 && y >= 0 && x < OW && y < OH && oldA[y * OW + x] >= 0.5; };
function awayFromTwig(px, py) {
  const x = clamp(Math.floor(px / SCALE), 1, OW - 2), y = clamp(Math.floor(py / SCALE), 1, OH - 2);
  const gx = dist[y * OW + x + 1] - dist[y * OW + x - 1], gy = dist[(y + 1) * OW + x] - dist[(y - 1) * OW + x];
  const l = Math.hypot(gx, gy);
  return l > 1e-3 ? [gx / l, gy / l] : [Math.cos(rnd() * 6.283), Math.sin(rnd() * 6.283)];
}

// --- output buffers ---------------------------------------------------------------------------------------------
const col = new Float32Array(W * H * 3);   // linear-ish working colour (sRGB 0..1)
const alpha = new Float32Array(W * H);
const height = new Float32Array(W * H);
const rough = new Float32Array(W * H).fill(0.8);
const ao = new Float32Array(W * H).fill(1);
const layer = new Float32Array(W * H);     // how many leaves already lie under a texel (for a faint contact AO)

function put(i, c, a, h, r) {
  // "over" compositing of an opaque-ish leaf/twig fragment
  // a texel nothing covers yet takes the leaf's colour whole: blending it over black drew a dark rim round every
  // leaf, and the mip levels spread that rim over the crown
  const k = alpha[i] <= 0 ? 1 : a;
  col[i * 3] = mix(col[i * 3], c[0], k); col[i * 3 + 1] = mix(col[i * 3 + 1], c[1], k); col[i * 3 + 2] = mix(col[i * 3 + 2], c[2], k);
  if (a > 0.5) { if (alpha[i] > 0.5) ao[i] = Math.max(0.82, ao[i] - 0.04); layer[i] += 1; }
  alpha[i] = Math.max(alpha[i], a);
  height[i] = mix(height[i], h, k);
  rough[i] = mix(rough[i], r, k);
}

// --- twigs ------------------------------------------------------------------------------------------------------
// The old twig texels, redrawn at 4x: a capsule from each twig texel to each twig neighbour (so the twig is a smooth
// line, not a string of beads), grey-brown young alder bark with a few pale lenticels.
{
  const twig = new Float32Array(W * H), twigH = new Float32Array(W * H);
  const seg = (ax, ay, bx, by, rad) => {
    const x0 = Math.max(0, Math.floor(Math.min(ax, bx) - rad - 1)), x1 = Math.min(W - 1, Math.ceil(Math.max(ax, bx) + rad + 1));
    const y0 = Math.max(0, Math.floor(Math.min(ay, by) - rad - 1)), y1 = Math.min(H - 1, Math.ceil(Math.max(ay, by) + rad + 1));
    const dx = bx - ax, dy = by - ay, l2 = dx * dx + dy * dy || 1;
    for (let py = y0; py <= y1; py++) for (let px = x0; px <= x1; px++) {
      const qx = px + 0.5 - ax, qy = py + 0.5 - ay, t = clamp((qx * dx + qy * dy) / l2, 0, 1);
      const d = Math.hypot(qx - dx * t, qy - dy * t), a = clamp(rad + 0.5 - d, 0, 1);
      const i = py * W + px;
      if (a > twig[i]) { twig[i] = a; twigH[i] = Math.sqrt(Math.max(0, 1 - (d / rad) ** 2)); }
    }
  };
  for (let y = 1; y < OH - 1; y++) for (let x = 1; x < OW - 1; x++) {
    if (!stem[y * OW + x]) continue;
    for (const [dx, dy] of [[1, 0], [0, 1], [1, 1], [-1, 1]]) {
      if (stem[(y + dy) * OW + x + dx]) seg((x + 0.5) * SCALE, (y + 0.5) * SCALE, (x + dx + 0.5) * SCALE, (y + dy + 0.5) * SCALE, 1.9);
    }
  }
  for (let i = 0; i < W * H; i++) {
    if (twig[i] <= 0) continue;
    const px = i % W, py = (i / W) | 0, n = vnoise(px * 0.3, py * 0.3);
    const lent = hash2(px >> 1, py >> 1) > 0.992;
    const c = lent ? [0.55, 0.52, 0.45] : [0.30 + 0.05 * n, 0.27 + 0.04 * n, 0.23 + 0.03 * n];
    put(i, c, twig[i], 0.7 + 0.5 * twigH[i], 0.8);
  }
}

// --- one alder leaf ---------------------------------------------------------------------------------------------
// t: 0 at the blade's base, 1 at its tip. Half-width (in units of the leaf length): obovate, widest at ~0.6.
function halfWidth(t, leaf) {
  if (t <= 0 || t >= 1) return 0;
  const shape = Math.pow(t, 0.58) * Math.pow(1 - t, 0.36) / (Math.pow(0.617, 0.58) * Math.pow(0.383, 0.36));
  // doubly serrate: a big tooth at each lateral vein's end, a small one between
  const ph = (t - leaf.v0) / leaf.vstep;
  const big = 1 - Math.abs((ph - Math.floor(ph)) * 2 - 1);            // 0..1 saw
  const small = 1 - Math.abs(((ph * 2) - Math.floor(ph * 2)) * 2 - 1);
  const teeth = smooth(0.18, 0.32, t) * (1 - smooth(0.93, 0.99, t));
  return leaf.wid * shape * (1 + teeth * (0.055 * Math.pow(big, 3) + 0.022 * Math.pow(small, 3) - 0.03));
}

function drawLeaf(leaf) {
  const { x, y, dir, len } = leaf;
  const ux = Math.cos(dir), uy = Math.sin(dir), vx = -uy, vy = ux;
  const pet = leaf.pet * len;                      // petiole before the blade
  const reach = len + pet + 4, side = leaf.wid * len * 1.15 + 4;
  const corners = [[-4, -side], [-4, side], [reach, -side], [reach, side]].map(([a, b]) => [x + ux * (a - pet) + vx * b, y + uy * (a - pet) + vy * b]);
  const x0 = Math.max(0, Math.floor(Math.min(...corners.map(c => c[0])))), x1 = Math.min(W - 1, Math.ceil(Math.max(...corners.map(c => c[0]))));
  const y0 = Math.max(0, Math.floor(Math.min(...corners.map(c => c[1])))), y1 = Math.min(H - 1, Math.ceil(Math.max(...corners.map(c => c[1]))));
  const notch = leaf.notch;
  for (let py = y0; py <= y1; py++) for (let px = x0; px <= x1; px++) {
    let cover = 0, coverPet = 0;
    for (let sy = 0; sy < SS; sy++) for (let sx = 0; sx < SS; sx++) {
      const qx = px + (sx + 0.5) / SS - x, qy = py + (sy + 0.5) / SS - y;
      const a = qx * ux + qy * uy, b = qx * vx + qy * vy;   // a: along from the blade base (petiole at a<0)
      if (a < 0 && a > -pet && Math.abs(b) < 1.3 * (1 - a / -pet * 0.25)) { coverPet++; continue; }
      const t = a / len;
      const hw = halfWidth(t, leaf) * len;
      // retuse tip: a shallow notch at the midrib
      const tipCut = notch * len * Math.max(0, 1 - Math.abs(b) / (0.18 * len));
      if (t > 0 && Math.abs(b) < hw && a < len - tipCut) cover++;
    }
    const n = SS * SS;
    const aBlade = cover / n, aPet = coverPet / n;
    if (aBlade + aPet <= 0.0) continue;
    const qx = px + 0.5 - x, qy = py + 0.5 - y;
    const a = qx * ux + qy * uy, b = qx * vx + qy * vy;
    const t = clamp(a / len, 0, 1), ab = Math.abs(b);
    const i = py * W + px;
    if (aPet > aBlade) { put(i, [0.36, 0.40, 0.18], aPet, 0.85, 0.6); continue; }
    if (leaf.hole && Math.hypot(a - leaf.hole[0] * len, b - leaf.hole[1] * len) < leaf.hole[2] * len) continue;  // insect bite
    const hw = Math.max(halfWidth(t, leaf) * len, 1e-3);
    const across = ab / hw;                                         // 0 midrib .. 1 margin
    // veins: the midrib, then straight lateral veins running out at ~50 degrees to the big teeth
    const midW = 1.6 * (1 - 0.55 * t);
    let vein = smooth(midW + 0.9, midW - 0.2, ab) * (t < 0.97 ? 1 : 0) * 0.8;
    const lat = (a - ab * leaf.slope) / len;                        // lateral vein k lies at lat = v0 + k*vstep
    const k = Math.round((lat - leaf.v0) / leaf.vstep);
    if (k >= 0 && k < leaf.nveins) {
      const d = Math.abs(lat - (leaf.v0 + k * leaf.vstep)) * len;
      const lw = 0.95 * (1 - 0.4 * across);
      vein = Math.max(vein, smooth(lw + 0.8, lw - 0.2, d) * smooth(0.98, 0.85, across) * 0.55);
    }
    // the faint net between the veins
    const net = smooth(0.62, 0.75, vnoise(px * 0.22 + leaf.seed, py * 0.22)) * 0.25 * (1 - vein);
    // colour: a mature leaf is a deep, slightly blue green; a young one yellow-green; margins a touch lighter
    const base = leaf.color;
    const mott = (vnoise(px * 0.045 + leaf.seed, py * 0.045) - 0.5) * 0.08 + (vnoise(px * 0.18, py * 0.18 + leaf.seed) - 0.5) * 0.04;
    // a little lighter towards the base and along the midrib, a little darker at the tip
    const grad = 1 + 0.06 * (0.5 - t) + 0.04 * (1 - across);
    let c = [base[0] * (1 + mott) * grad, base[1] * (1 + mott) * grad, base[2] * (1 + mott * 0.7) * grad];
    const edge = smooth(0.7, 1.0, across) * 0.08;
    c = [c[0] + edge * 0.5 * base[0], c[1] + edge * base[1], c[2]];
    const vc = [c[0] * 1.12 + 0.02, c[1] * 1.1 + 0.02, c[2] * 1.04];
    c = [mix(c[0], vc[0], vein), mix(c[1], vc[1], vein), mix(c[2], vc[2], vein)];
    c = [c[0] * (1 - net * 0.25), c[1] * (1 - net * 0.2), c[2] * (1 - net * 0.25)];
    if (leaf.brown) {   // late summer: a dry, browned margin on a few leaves
      const dry = smooth(0.62, 0.95, across + 0.15 * vnoise(px * 0.1, py * 0.1));
      c = [mix(c[0], 0.34, dry * 0.45), mix(c[1], 0.30, dry * 0.45), mix(c[2], 0.12, dry * 0.45)];
    }
    // relief: veins sunk into the upper surface, the blade gently cupped and puckered between the veins
    const h = 1.0 + leaf.layer * 0.02 - 0.35 * vein - 0.12 * across * across + 0.05 * (1 - vein) * Math.sin(((lat - leaf.v0) / leaf.vstep) * Math.PI) ** 2;
    const r = leaf.young ? 0.56 : 0.44;   // a mature alder leaf is glossy above
    put(i, c, aBlade, h, mix(r, 0.62, vein * 0.6));
  }
}

function makeLeaf(x, y, dir, young) {
  const len = young ? rr(30, 44) : rr(42, 64);
  const nveins = young ? 6 : Math.round(rr(6, 8));
  const v0 = rr(0.1, 0.14);
  const lum = rr(0.86, 1.14);   // each leaf catches the light differently (age, angle): no two the same green
  const blue = rnd() < 0.3 ? rr(0.01, 0.03) : 0;
  const g = (young
    ? [rr(0.34, 0.40), rr(0.41, 0.46), rr(0.17, 0.22)]
    : [rr(0.21, 0.28), rr(0.28, 0.36), rr(0.11, 0.15) + blue]).map(v => v * lum);
  return {
    x, y, dir, len, young,
    wid: rr(0.36, 0.44),                    // half-width at the widest, in leaf lengths (a broad leaf)
    pet: rr(0.12, 0.2),
    notch: rnd() < 0.7 ? rr(0.02, 0.05) : 0,
    nveins, v0, vstep: (0.84 - v0) / nveins, slope: rr(0.65, 0.85),
    color: g, seed: rr(0, 1000), layer: rnd(),
    brown: !young && rnd() < 0.03,
    hole: rnd() < 0.05 ? [rr(0.3, 0.8), rr(-0.2, 0.2), rr(0.03, 0.06)] : null,
  };
}

// --- placement --------------------------------------------------------------------------------------------------
// Leaves hang off the twig texels, pointing away from the twig; a leaf is kept only if it stays (>= 88 %) inside the
// old footprint, so the card's silhouette is where the model expects it. Young leaves come last (on top), towards
// the twig ends (far from the cluster's thick base).
const stems = [];
for (let y = 0; y < OH; y++) for (let x = 0; x < OW; x++) if (stem[y * OW + x]) stems.push([(x + 0.5) * SCALE, (y + 0.5) * SCALE]);
function leafInside(l) {
  let inside = 0, total = 0;
  const ux = Math.cos(l.dir), uy = Math.sin(l.dir), vx = -uy, vy = ux;
  for (let s = 0.05; s <= 1.0; s += 0.1) for (const w of [-0.8, -0.4, 0, 0.4, 0.8]) {
    const hw = halfWidth(Math.min(s, 0.99), l) * l.len * w;
    const px = l.x + ux * s * l.len + vx * hw, py = l.y + uy * s * l.len + vy * hw;
    total++;
    if (growAt(px, py)) inside++;
  }
  return inside / total;
}
const covered = () => {
  let a = 0, f = 0;
  for (let y = 0; y < H; y += 4) for (let x = 0; x < W; x += 4) if (footAt(x, y)) { f++; if (alpha[y * W + x] > 0.5) a++; }
  return a / Math.max(f, 1);
};
const leaves = [];
let tries = 0;
while (tries < 90000 && leaves.length < 2600) {
  tries++;
  const s = stems[Math.floor(rnd() * stems.length)];
  const [ax, ay] = awayFromTwig(s[0] + rr(-3, 3), s[1] + rr(-3, 3));
  const base = Math.atan2(ay, ax) + rr(-0.75, 0.75);
  const young = rnd() < 0.16;
  const l = makeLeaf(s[0] + rr(-2, 2), s[1] + rr(-2, 2), base, young);
  if (leafInside(l) < 0.88) {
    l.len *= 0.7;
    if (leafInside(l) < 0.88) continue;
  }
  leaves.push(l);
}
// gaps: where the old footprint is still bare, a leaf whose blade covers it, angled from the nearest twig
function fillGaps(maxAdd) {
  let added = 0;
  for (let y = 8; y < H - 8 && added < maxAdd; y += 10) for (let x = 8; x < W - 8 && added < maxAdd; x += 10) {
    if (!footAt(x, y)) continue;
    let bare = true;
    for (const l of leaves) { const dx = x - l.x, dy = y - l.y; if (dx * dx + dy * dy < (l.len * 0.75) ** 2) { bare = false; break; } }
    if (!bare) continue;
    const [ax, ay] = awayFromTwig(x, y);
    if (rnd() < 0.3) continue;   // daylight between the leaves
    const len = rr(40, 60);
    const l = makeLeaf(x - ax * len * 0.55, y - ay * len * 0.55, Math.atan2(ay, ax) + rr(-0.4, 0.4), rnd() < 0.12);
    l.len = len;
    if (leafInside(l) >= 0.8) { leaves.push(l); added++; }
  }
  return added;
}
fillGaps(4000);
// draw: mature first, young on top; within each, by layer
leaves.sort((p, q) => (p.young - q.young) || (p.layer - q.layer));
for (const l of leaves) drawLeaf(l);
console.log('leaves', leaves.length, 'footprint covered', (covered() * 100).toFixed(1) + '%');

// --- edge bleeding: transparent texels take the colour of the nearest opaque one --------------------------------
{
  const filled = new Uint8Array(W * H);
  for (let i = 0; i < W * H; i++) filled[i] = alpha[i] > 0.02 ? 1 : 0;
  let frontier = [];
  for (let i = 0; i < W * H; i++) if (filled[i]) frontier.push(i);
  for (let iter = 0; iter < 24 && frontier.length; iter++) {
    const next = [];
    const add = new Map();
    for (const i of frontier) {
      const x = i % W, y = (i / W) | 0;
      for (const [dx, dy] of [[1, 0], [-1, 0], [0, 1], [0, -1]]) {
        const xx = x + dx, yy = y + dy;
        if (xx < 0 || yy < 0 || xx >= W || yy >= H) continue;
        const j = yy * W + xx;
        if (filled[j]) continue;
        if (!add.has(j)) add.set(j, [0, 0, 0, 0, 0]);
        const s = add.get(j); s[0] += col[i * 3]; s[1] += col[i * 3 + 1]; s[2] += col[i * 3 + 2]; s[3] += rough[i]; s[4]++;
      }
    }
    for (const [j, s] of add) { col[j * 3] = s[0] / s[4]; col[j * 3 + 1] = s[1] / s[4]; col[j * 3 + 2] = s[2] / s[4]; rough[j] = s[3] / s[4]; filled[j] = 1; next.push(j); }
    frontier = next;
  }
  // beyond the bleed band: the mean leaf colour, so far mips stay green
  let m = [0, 0, 0], c = 0;
  for (let i = 0; i < W * H; i++) if (alpha[i] > 0.5) { m[0] += col[i * 3]; m[1] += col[i * 3 + 1]; m[2] += col[i * 3 + 2]; c++; }
  m = m.map(v => v / Math.max(c, 1));
  for (let i = 0; i < W * H; i++) if (!filled[i]) { col[i * 3] = m[0]; col[i * 3 + 1] = m[1]; col[i * 3 + 2] = m[2]; }
}

// --- write ------------------------------------------------------------------------------------------------------
const to8 = v => clamp(Math.round(v * 255), 0, 255);
const albedo = new Uint8Array(W * H * 4), normal = new Uint8Array(W * H * 4), orm = new Uint8Array(W * H * 4);
const STRENGTH = 2.2;   // relief in texels per unit of height: subtle
for (let y = 0; y < H; y++) for (let x = 0; x < W; x++) {
  const i = y * W + x, o = i * 4;
  albedo[o] = to8(col[i * 3]); albedo[o + 1] = to8(col[i * 3 + 1]); albedo[o + 2] = to8(col[i * 3 + 2]); albedo[o + 3] = to8(alpha[i]);
  // relief inside the leaf only: a neighbour outside it counts as level with this texel (no rim at the cut edge)
  const hAt = (j) => alpha[j] > 0.5 ? height[j] : height[i];
  const hx = hAt(y * W + Math.min(x + 1, W - 1)) - hAt(y * W + Math.max(x - 1, 0));
  const hy = hAt(Math.min(y + 1, H - 1) * W + x) - hAt(Math.max(y - 1, 0) * W + x);
  // OpenGL convention: +Y towards the top of the image (rows grow downward, hence +hy)
  let nx = -hx * STRENGTH * 0.5, ny = hy * STRENGTH * 0.5, nz = 1;
  const l = Math.hypot(nx, ny, nz); nx /= l; ny /= l; nz /= l;
  normal[o] = to8(nx * 0.5 + 0.5); normal[o + 1] = to8(ny * 0.5 + 0.5); normal[o + 2] = to8(nz * 0.5 + 0.5); normal[o + 3] = 255;
  orm[o] = to8(ao[i]); orm[o + 1] = to8(rough[i]); orm[o + 2] = 0; orm[o + 3] = 255;
}
png.write(path.join(TEX, 'T_AlderLeaves_D.png'), W, H, albedo, 4);
png.write(path.join(TEX, 'T_AlderLeaves_N.png'), W, H, normal, 3);
png.write(path.join(TEX, 'T_AlderLeaves_ORM.png'), W, H, orm, 3);
console.log('wrote', W + 'x' + H, 'T_AlderLeaves_D/N/ORM.png');
