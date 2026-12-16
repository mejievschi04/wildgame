shader_type canvas_item;
render_mode unshaded;

// The valley painted on a hide. Everything is read from the world's own data (world/map_atlas.gd): the height grid
// gives the relief, the biome maps the ground, the canopy mask the trees, the water map the rivers and creeks.
// Brush marks (trees, hachures) live in screen space on a grid that doubles as the map zooms, so they keep their
// size and are never stretched. Land nobody has walked stays dark.

uniform sampler2D height_tex : filter_linear_mipmap, repeat_disable;
uniform sampler2D water_tex : filter_linear, repeat_disable;
uniform sampler2D forest_tex : filter_linear, repeat_disable;
uniform sampler2D biome_a : filter_linear, repeat_disable;  // taiga, jungle, steppe, red rock
uniform sampler2D biome_b : filter_linear, repeat_disable;  // tundra, sand, swamp, painted forest
uniform sampler2D ink_tex : filter_linear_mipmap, repeat_enable;
uniform sampler2D fog_tex : filter_linear, repeat_disable;

uniform vec2 rect_size = vec2(1600.0, 900.0);  // this rect, UI pixels
uniform vec2 origin = vec2(0.0);               // map uv (0, 0) in this rect
uniform vec2 span = vec2(1444.0, 740.0);       // the whole map in UI pixels
uniform float zoom = 1.0;
uniform vec2 extent = vec2(4000.0);            // playable half-extents, m
uniform float world_size = 8400.0;             // side of the baked square, m
uniform float bake_n = 4097.0;
uniform bool radar = false;    // the minimap: a round cut of the same hide, its unwalked land a little easier to read
uniform bool painted = true;   // false while there is no atlas (loading, the arena): bare hide

const vec3 INK = vec3(0.085, 0.058, 0.036);
const float TEXEL = 8400.0 / 2048.0;

float hash(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * 0.1031);
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

vec2 bake_uv(vec2 w) {
	return ((w / world_size + 0.5) * (bake_n - 1.0) + 0.5) / bake_n;
}

float ground(vec2 w, float lod) {
	return textureLod(height_tex, bake_uv(w), lod).r;
}

vec2 grad(vec2 w, float e, float lod) {
	return vec2(ground(w + vec2(e, 0.0), lod) - ground(w - vec2(e, 0.0), lod),
			ground(w + vec2(0.0, e), lod) - ground(w - vec2(0.0, e), lod)) / (2.0 * e);
}

float lit(vec2 g, float lift) {
	vec3 n = normalize(vec3(-g * lift, 1.0));
	return dot(n, normalize(vec3(-0.62, -0.58, 0.62)));  // from the north-west, as old maps are lit
}

vec2 world_at(vec2 uv) {
	return (uv * 2.0 - 1.0) * extent;
}

// How wooded the ground is, 0..1: the canopy mask, the jungle, and the conifers of the flanks up to the tree line.
float wooded(vec2 w) {
	vec2 b = w / world_size + 0.5;
	vec4 a = texture(biome_a, b);
	vec4 c = texture(biome_b, b);
	float h = ground(w, 1.0);
	float line = 300.0 + 35.0 * sin(w.x * 0.0031 + 1.3) * cos(w.y * 0.0027 - 0.4) - 90.0 * a.r;
	float band = smoothstep(35.0, 80.0, h) * (1.0 - smoothstep(line - 60.0, line, h));
	float patches = 0.5 + 0.5 * sin(w.x * 0.011 + sin(w.y * 0.007) * 2.0) * cos(w.y * 0.0093 + sin(w.x * 0.006) * 1.7);
	float f = max(texture(forest_tex, b).r, band * smoothstep(0.12, 0.5, patches) * 0.8);
	f = max(f, a.g * 0.95);
	f *= (1.0 - 0.9 * a.a) * (1.0 - c.g) * (1.0 - 0.85 * a.b);
	return f * smoothstep(0.6, 2.5, h);
}

// Little painted trees. Returns (colour lift, cover): x < 0 ink and shade, x > 0 the lit side.
vec2 trees(vec2 uv, vec2 base, float scale) {
	const float CELL = 11.0;
	vec2 grid = base * scale / CELL;
	vec2 q = uv * grid;
	vec2 id0 = floor(q);
	vec2 out_v = vec2(0.0);
	for (int j = -1; j <= 1; j++) {
		for (int i = -1; i <= 1; i++) {
			vec2 id = id0 + vec2(float(i), float(j));
			float r = hash(id + 17.0);
			vec2 at = id + vec2(0.5) + (vec2(hash(id), hash(id + 5.3)) - 0.5) * 0.75;
			vec2 w = world_at(at / grid);
			float dens = wooded(w);
			if (dens * 1.15 - 0.22 < r) {
				continue;
			}
			vec2 b = w / world_size + 0.5;
			float leafy = clamp(texture(biome_a, b).g * 1.6, 0.0, 1.0);
			float size = 0.62 + 0.3 * hash(id + 9.1);
			vec2 d = (q - at) / size;
			float cover;
			float side;
			if (leafy > 0.5 || hash(id + 2.7) < 0.22) {
				float wob = 0.09 * sin(atan(d.y, d.x) * 5.0 + r * 40.0);
				cover = length(d * vec2(1.0, 1.15)) - 0.62 - wob;
				side = -d.x * 0.8 - d.y * 0.7;
			} else {
				float t = (d.y + 0.95) / 1.5;  // 0 at the tip, 1 at the foot
				cover = max(abs(d.x) - 0.5 * t * (0.82 + 0.18 * sin(t * 19.0)), max(-t, t - 1.0));
				side = -d.x * 2.2 - 0.1;
			}
			if (cover < 0.16) {
				float edge = 1.0 - smoothstep(0.08, 0.16, cover);
				float tone = cover > -0.03 ? -1.0 : clamp(side, -0.55, 0.75) + (r - 0.4) * 0.3;
				out_v = mix(out_v, vec2(tone, 1.0), edge);
			}
		}
	}
	return out_v;
}

// Engraver's strokes running down the slope.
float strokes(vec2 uv, vec2 base, float scale, vec2 dir) {
	vec2 q = uv * base * scale / 250.0;
	float s = 0.0;
	for (int i = -6; i <= 6; i++) {
		s += textureLod(ink_tex, q * 2.2 + dir * float(i) * 0.013, 0.0).r;
	}
	return s / 13.0;
}

vec3 table(vec2 p) {
	float g = texture(ink_tex, p / 620.0).r * 0.6 + texture(ink_tex, p / 170.0).r * 0.4;
	vec3 c = mix(vec3(0.046, 0.033, 0.024), vec3(0.150, 0.098, 0.062), smoothstep(0.25, 0.8, g));
	vec2 v = p / rect_size - 0.5;
	return c * (1.0 - 0.6 * smoothstep(0.3, 0.85, length(v * vec2(1.0, 0.9))));
}

void paint(vec2 p, out vec4 result) {
	vec2 uv = (p - origin) / span;
	vec2 base = span / zoom;
	vec2 mpp = 2.0 * extent / span;  // metres per UI pixel on each axis
	vec2 w = world_at(uv);

	// the torn rim of the hide, in pixels from the edge of the map
	vec2 inset = min(uv, 1.0 - uv) * span;
	float tear = smoothstep(0.3, 0.75, textureLod(ink_tex, uv * base / 2600.0 + 0.21, 3.0).r) * 40.0
			+ (textureLod(ink_tex, uv * base / 620.0, 1.5).r - 0.35) * 15.0;
	vec2 corner = max(vec2(90.0) * zoom - inset, 0.0);
	float rim = min(min(inset.x, inset.y), 90.0 * zoom - length(corner)) - tear * min(zoom, 2.0);
	vec3 bg = table(p);
	bg *= 1.0 - 0.75 * exp(-max(-rim, 0.0) / 16.0);
	if (rim < -1.5) {
		result = vec4(bg, 1.0);
	} else {
		float res = max(mpp.x, mpp.y);
		float lod = max(log2(res / TEXEL), 0.0);
		float e = max(res * 1.1, TEXEL);
		float h = ground(w, lod * 0.6);
		vec2 g = grad(w, e, lod + 0.5);
		vec2 broad = grad(w, e * 5.0, lod + 2.6);
		float near_h = ground(w, lod + 1.2);
		float far_h = ground(w, lod + 3.4);
		float steep = length(g);
		float crest = clamp((near_h - far_h) / (14.0 + 10.0 * lod), -1.0, 1.0);
		float fine = lit(g, 1.5) * 1.55;
		float mass = lit(broad, 3.2) * 1.55;
		float shade = clamp(mix(fine, mass, 0.42), 0.0, 1.7);

		float paper = texture(ink_tex, uv * base / 190.0).r;
		float blot = texture(ink_tex, uv * base / 900.0 + 0.37).r;

		// how far this spot has been walked; the edge of the known land is frayed
		vec2 fray = (vec2(texture(ink_tex, uv * 2.6).r, texture(ink_tex, uv * 2.6 + 0.5).r) - 0.5) * 0.012;
		float known = 1.0 - texture(fog_tex, uv + fray).a;
		known = smoothstep(0.12, 0.62, known + (texture(ink_tex, uv * 7.0).r - 0.5) * 0.22);

		vec3 land = vec3(0.0);
		if (known > 0.0 || radar) {
			vec2 b = w / world_size + 0.5 + (vec2(paper, blot) - 0.5) * 0.006;
			vec4 ba = texture(biome_a, b);
			vec4 bb = texture(biome_b, b);
			float wood = wooded(w);
			vec3 c = mix(vec3(0.47, 0.46, 0.22), vec3(0.56, 0.50, 0.27), smoothstep(0.35, 0.7, blot));
			c = mix(c, vec3(0.29, 0.35, 0.17), smoothstep(0.1, 0.75, wood));
			c = mix(c, vec3(0.19, 0.30, 0.16), smoothstep(0.2, 0.8, ba.g));
			c = mix(c, vec3(0.61, 0.51, 0.28), smoothstep(0.2, 0.75, ba.b));
			c = mix(c, vec3(0.28, 0.31, 0.20), smoothstep(0.2, 0.7, bb.b));
			c = mix(c, vec3(0.70, 0.59, 0.39), smoothstep(0.2, 0.75, bb.g));
			c = mix(c, vec3(0.52, 0.31, 0.21), smoothstep(0.2, 0.7, ba.a));
			float rock = smoothstep(0.32, 0.75, steep) * (1.0 - 0.5 * ba.g);
			rock = max(rock, smoothstep(170.0, 300.0, h) * 0.9);
			c = mix(c, mix(vec3(0.43, 0.38, 0.32), vec3(0.45, 0.25, 0.16), ba.a), rock * 0.85);
			c = mix(c, vec3(0.50, 0.48, 0.40), smoothstep(0.15, 0.7, bb.r) * 0.8);
			float snow = max(smoothstep(0.15, 0.55, ba.r), smoothstep(330.0, 420.0, h));
			c = mix(c, vec3(0.80, 0.79, 0.74), snow * (1.0 - 0.35 * smoothstep(0.6, 1.2, steep)));

			c *= mix(mix(0.47, 0.66, snow), 1.16, smoothstep(0.1, 1.45, shade));
			c = mix(c, c * 1.22 + 0.03, max(crest, 0.0) * 0.8);
			c = mix(c, c * vec3(0.50, 0.45, 0.42), max(-crest, 0.0) * 0.7);

			// hachures: ink strokes down the steep ground, heavier on the side away from the light
			float lz = log2(max(zoom, 1.0));
			float s0 = exp2(floor(lz));
			float fz = smoothstep(0.35, 0.9, fract(lz));
			vec2 down = normalize(g / mpp + vec2(1e-5));
			float cut = mix(strokes(uv, base, s0, down), strokes(uv, base, s0 * 2.0, down), fz);
			float slope_ink = smoothstep(0.16, 0.55, steep) * mix(1.15, 0.45, smoothstep(0.5, 1.3, shade));
			float line = smoothstep(0.515, 0.455, cut);
			c = mix(c, INK, clamp(line * slope_ink, 0.0, 1.0) * mix(0.62, 0.22, snow));

			// swamp: short level reed strokes
			vec2 rq = uv * base * s0 / vec2(13.0, 6.0);
			float row = floor(rq.y);
			float reed = step(0.62, hash(vec2(floor(rq.x + hash(vec2(row)) * 3.0), row)))
					* smoothstep(0.3, 0.1, abs(fract(rq.y) - 0.5));
			c = mix(c, INK, reed * smoothstep(0.35, 0.8, bb.b) * 0.55);

			vec2 t = mix(trees(uv, base, s0), trees(uv, base, s0 * 2.0), fz);
			vec3 leaf = mix(vec3(0.25, 0.32, 0.15), vec3(0.17, 0.30, 0.15), ba.g);
			leaf = mix(leaf, vec3(0.31, 0.36, 0.29), snow * 0.7) * mix(0.72, 1.1, smoothstep(0.2, 1.3, shade));
			leaf = t.x < 0.0 ? mix(leaf, INK, min(-t.x, 1.0) * 0.8) : leaf * (1.0 + 0.75 * t.x);

			// water: still water is where the ground lies under the river level, running water from its centre line
			vec2 run = texture(water_tex, uv).rg;
			float river_d = (1.0 - run.x) * 96.0 / res;
			float creek_d = (1.0 - run.y) * 48.0 / res;
			float river_w = max(12.0 / res, 2.1 + 0.4 * zoom);
			float creek_w = max(3.0 / res, 0.8 + 0.22 * zoom);
			float wob = (paper - 0.5) * 2.2;
			float stream = run.x > 0.0 ? smoothstep(0.7, -0.7, river_d - river_w + wob) : 0.0;
			float bank = run.x > 0.0 ? smoothstep(2.6, 0.6, abs(river_d - river_w + wob)) : 0.0;
			float creek = run.y > 0.0 ? smoothstep(0.7, -0.7, creek_d - creek_w) : 0.0;
			float still = smoothstep(0.05, -0.35, h);
			float shore = smoothstep(1.9 + res * 0.12, 0.0, abs(h + 0.15)) * step(steep, 0.9);
			float wet_near = smoothstep(0.35, -0.6, ground(w, lod + 2.0));
			float depth = smoothstep(0.0, -9.0, ground(w, 2.0));
			vec3 sea = mix(vec3(0.25, 0.47, 0.45), vec3(0.085, 0.225, 0.25), depth);
			float ripple = smoothstep(0.16, 0.0, abs(fract(uv.y * base.y * s0 / 9.0 + paper * 1.6) - 0.5));
			sea += ripple * still * 0.05 * smoothstep(0.45, 0.6, blot + paper * 0.2);
			sea *= 0.9 + 0.2 * paper;
			float wet = max(max(still, stream), creek * 0.9);
			c = mix(c, leaf, t.y * (1.0 - max(wet, bank)) * 0.94);
			c = mix(c, INK, max(bank * 0.7, shore * wet_near * 0.75) * (1.0 - stream));
			c = mix(c, sea, wet);

			// the hide shows through the paint
			c *= 0.80 + 0.40 * paper;
			c = mix(c, c * vec3(1.14, 0.97, 0.76), 0.45 + 0.3 * smoothstep(0.4, 0.75, blot));
			land = mix(vec3(dot(c, vec3(0.3, 0.58, 0.12))), c, 0.80);
		}
		// the unknown: bare smoked hide with only the heaviest shapes pressed into it
		float press = clamp(mass, 0.0, 1.6);
		vec3 dark = mix(vec3(0.052, 0.042, 0.034), vec3(0.135, 0.112, 0.092), smoothstep(0.35, 1.45, press));
		dark *= (0.72 + 0.55 * paper) * (radar ? 1.7 : 1.0);
		if (radar) {  // the dial guides the next steps: near unwalked land shows as a faded underdrawing
			dark = mix(dark, vec3(dot(land, vec3(0.3, 0.58, 0.12))) * vec3(0.66, 0.56, 0.46), 0.75);
		}
		vec3 col = mix(dark, land, known);
		col = mix(col, INK * 0.7, 0.55 * smoothstep(0.5, 0.0, abs(known - 0.4)) * step(0.001, known) * (1.0 - known));

		float burn = smoothstep(30.0, 0.0, rim);
		col *= 1.0 - 0.72 * burn * burn;
		float lip = smoothstep(2.6, 0.8, abs(rim - 1.6));
		col = mix(col, vec3(0.34, 0.25, 0.16), lip * 0.6);
		result = vec4(mix(bg, col, smoothstep(-1.0, 1.0, rim)), 1.0);
	}
}

void fragment() {
	vec2 p = UV * rect_size;
	float r = radar ? length(UV - 0.5) * 2.0 : 0.0;
	if (r > 1.0) {
		discard;
	}
	vec4 result;
	if (painted) {
		paint(p, result);
	} else {
		result = vec4(table(p), 1.0);
	}
	result.rgb *= 1.0 - 0.55 * smoothstep(0.72, 1.0, r);
	COLOR = result;
}
