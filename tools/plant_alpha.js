#!/usr/bin/env node
// The Poly Haven plant scans were imported without their separate alpha maps: the leaf cards were opaque, with a black
// or streaked rim round every leaf and black shards on the pine saplings. This puts Poly Haven's own 1k alpha map
// (CC0, "Alpha"/"opacity" in api.polyhaven.com/files/<asset>) into the colour map, and bleeds the leaf colour
// outwards so the mip levels keep clean edges.
//   node tools/plant_alpha.js <folder with <name>.png alpha maps, 8 bit>     (from the project root)
const fs = require('fs'), path = require('path'), png = require('./alder/png.js');
const DIR = path.resolve(__dirname, '../assets/models/plants/textures'), ALPHA = process.argv[2], BLEED = 24;

for (const f of fs.readdirSync(ALPHA)) {
  const file = path.join(DIR, path.basename(f, '.png') + '_diff_1k.png');
  const { w, h, data } = png.read(file), a = png.read(path.join(ALPHA, f)), n = w * h;
  if (a.w !== w || a.h !== h) throw new Error(f + ': size differs');
  const have = new Uint8Array(n), mean = [0, 0, 0];
  let front = [];
  for (let i = 0; i < n; i++) {
    data[i * 4 + 3] = a.data[i * 4];
    if (a.data[i * 4] < 230) continue;   // a half-covered rim texel is part background: it takes its colour from inside
    have[i] = 1; front.push(i);
    for (let c = 0; c < 3; c++) mean[c] += data[i * 4 + c];
  }
  const solid = front.length;
  for (let it = 0; it < BLEED; it++) {
    const add = new Map();
    for (const i of front) {
      const x = i % w, y = (i / w) | 0;
      for (const [dx, dy] of [[1, 0], [-1, 0], [0, 1], [0, -1]]) {
        const xx = x + dx, yy = y + dy, j = yy * w + xx;
        if (xx < 0 || yy < 0 || xx >= w || yy >= h || have[j]) continue;
        const s = add.get(j) || [0, 0, 0, 0];
        for (let c = 0; c < 3; c++) s[c] += data[i * 4 + c];
        s[3]++; add.set(j, s);
      }
    }
    front = [];
    for (const [j, s] of add) { for (let c = 0; c < 3; c++) data[j * 4 + c] = s[c] / s[3]; have[j] = 1; front.push(j); }
  }
  for (let i = 0; i < n; i++) if (!have[i]) for (let c = 0; c < 3; c++) data[i * 4 + c] = mean[c] / solid;
  png.write(file, w, h, data, 4);
  console.log(path.basename(file), 'leaf', (100 * solid / n).toFixed(1) + '%');
}
