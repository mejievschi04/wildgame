// Pulls the baked relief down to hills everywhere except the ranges that belong on the map:
// the northern chain and glacier, the Kharum massif, and the Varkai volcano.
// The grotto mouth is left as it was carved. Run: node tools/flatten_skyline.js
const fs = require("fs");
const zlib = require("zlib");

const PATH = "assets/terrain/world_layout/height.bin";
const N = 4097;
const HALF = 4200;
const CELL = 8400 / (N - 1);
const BASE = 85;

function smoothstep(a, b, x) {
	const t = Math.max(0, Math.min(1, (x - a) / (b - a)));
	return t * t * (3 - 2 * t);
}

function northKeep(z) {
	// The chain and the glacier. Foothills south of z = -1450 are not part of it.
	return smoothstep(-1450, -1950, z);
}

function kharumKeep(x, z) {
	const d = Math.hypot((x + 2100) / 1000, (z + 2300) / 700);
	return smoothstep(1.02, 0.55, d);
}

function volcanoKeep(x, z) {
	const d = Math.hypot(x - 2830, z - 1150);
	return smoothstep(680, 340, d);
}

function grottoKeep(x, z) {
	// Only the dug mouth. The ridges around Varkai are not a range.
	const d = Math.hypot(x - 2503, z - 1414);
	return smoothstep(155, 70, d);
}

function keepAt(x, z) {
	return Math.max(northKeep(z), kharumKeep(x, z), volcanoKeep(x, z), grottoKeep(x, z));
}

function crush(h, keep) {
	if (h <= BASE || keep >= 0.999) return h;
	const low = BASE + (h - BASE) * 0.045;
	return low + (h - low) * keep;
}

const raw = zlib.inflateSync(fs.readFileSync(PATH));
if (raw.length !== N * N * 4) {
	console.error("unexpected size", raw.length);
	process.exit(1);
}
const src = new Float32Array(raw.buffer, raw.byteOffset, N * N);
function sample(x, z) {
	const ix = Math.max(0, Math.min(N - 1, Math.round((x + HALF) / CELL)));
	const iz = Math.max(0, Math.min(N - 1, Math.round((z + HALF) / CELL)));
	return src[iz * N + ix];
}
if (sample(770, 2340) < 150) {
	console.log("skyline already lowered; leaving height.bin as it is");
	process.exit(0);
}
const out = new Float32Array(src.length);
let changed = 0;
let dropped = 0;
for (let iz = 0; iz < N; iz++) {
	const z = -HALF + iz * CELL;
	for (let ix = 0; ix < N; ix++) {
		const i = iz * N + ix;
		const h = src[i];
		const x = -HALF + ix * CELL;
		const y = crush(h, keepAt(x, z));
		out[i] = y;
		if (y !== h) {
			changed++;
			dropped += h - y;
		}
	}
}

function at(buf, x, z) {
	const ix = Math.max(0, Math.min(N - 1, Math.round((x + HALF) / CELL)));
	const iz = Math.max(0, Math.min(N - 1, Math.round((z + HALF) / CELL)));
	return buf[iz * N + ix];
}

const probes = [
	["camp", -2510, 1570],
	["tundra", 1550, -2250],
	["glacier", 2000, -3500],
	["volcano", 2830, 1150],
	["kharum cave", -1840, -2160],
	["grotto", 2503, 1414],
	["south ridge", 770, 2340],
	["east ridge", 3480, -740],
	["near camp", -2454, 426],
	["sea", -3500, 2000],
	["kharum camp", -1730, -2000],
];
for (const [name, x, z] of probes) {
	const a = at(src, x, z);
	const b = at(out, x, z);
	console.log(name.padEnd(14), a.toFixed(1), "->", b.toFixed(1));
}

const tundra = at(out, 1550, -2250);
const glacier = at(out, 2000, -3500);
const flank = at(out, 3171, 1040);
const cave = at(out, -1840, -2160);
const grotto = at(out, 2503, 1414);
const south = at(out, 770, 2340);
const east = at(out, 3480, -740);
const camp = at(out, -2510, 1570);
console.log("volcano flank", at(src, 3171, 1040).toFixed(1), "->", flank.toFixed(1));
if (tundra < 600 || glacier < 400 || flank < 250) {
	console.error("a range that should stay was flattened");
	process.exit(1);
}
if (Math.abs(cave - at(src, -1840, -2160)) > 0.05 || Math.abs(grotto - at(src, 2503, 1414)) > 0.05) {
	console.error("a cave mouth moved");
	process.exit(1);
}
if (south > 140 || east > 140 || Math.abs(camp - at(src, -2510, 1570)) > 0.05) {
	console.error("skyline or camp check failed", south, east, camp);
	process.exit(1);
}
let stray = 0;
let strayMax = 0;
const strayAt = [];
for (let iz = 0; iz < N; iz += 4) {
	const z = -HALF + iz * CELL;
	for (let ix = 0; ix < N; ix += 4) {
		const x = -HALF + ix * CELL;
		if (keepAt(x, z) > 0.08) continue;
		const y = out[iz * N + ix];
		if (y > 150) {
			stray++;
			if (y > strayMax) strayMax = y;
			if (strayAt.length < 8) strayAt.push([y.toFixed(0), x.toFixed(0), z.toFixed(0)]);
		}
	}
}
console.log("open-country cells still above 150 m", stray, "max", strayMax.toFixed(1), strayAt.join(" | "));
if (stray > 0) {
	console.error("peaks remain outside the ranges");
	process.exit(1);
}

const packed = Buffer.from(out.buffer);
const deflated = zlib.deflateSync(packed, { level: 6 });
fs.writeFileSync(PATH, deflated);
console.log("cells lowered", changed, "metres removed", dropped.toFixed(0), "bytes", deflated.length);
