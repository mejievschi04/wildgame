// Meadow grass around the camera (MeadowGrass): every instance is a cluster of 3 crossed cards textured with
// one of four painted clumps (T_GrassCards_D: lush, tall with seed heads, dry, flowering). Instances live on a
// grid in a ±radius window that wraps around the camera, so each clump keeps a stable world position while in
// view. Height comes from the terrain grid (same interpolation as ForestWorld.height_at); a baked mask keeps
// water, steep rock and dense forest bare, and fires/buildings clear a circle. Wind from the weather blows in
// passing gusts; the player and creatures nearby part the grass where they walk.
shader_type spatial;
#include "res://world/shaders/cloud_shadow.gdshaderinc"
#include "res://world/shaders/biome.gdshaderinc"
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx, world_vertex_coords;

global uniform vec3 canopy_transmit;  // DayNight: warm light through a blade when the sun is behind it

uniform sampler2D atlas : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D atlas_jungle : source_color, filter_linear_mipmap_anisotropic, repeat_disable;  // forest floor, south
uniform sampler2D height_tex : filter_nearest;        // (GRID+1)² terrain heights, R32F
uniform sampler2D grass_mask : hint_default_black, filter_linear;  // baked: 0 bare … 1 full meadow
uniform sampler2D terrain_masks : hint_default_black, filter_linear;  // tools/gen_terrain.py: R creek bed
uniform sampler2D macro_noise : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform float half_size = 2100.0;
uniform float cell = 10.0;
uniform int grid = 420;
uniform float map_size = 4200.0;
uniform float radius = 24.0;
uniform float spacing = 0.52;   // the field's grid step (MeadowGrass.SPACING), for the per-clump jitter
uniform vec2 wind_dir = vec2(0.8, 0.6);
uniform float wind_strength = 0.35;
uniform vec4 bare[32];
uniform vec4 movers[8];   // xz, radius, rustle 0..1 (walking): the player and creatures nearby part the grass
uniform bool forest_floor = false;
uniform float columns = 5.0;        // atlas columns (512 px each)
uniform float water_level = 0.0;  // T_ForestCards_D: fern, sedge, bilberry, sapling under the trees  // xz centre, radius (fires, buildings)

varying vec3 v_up;
varying float v_col;   // atlas column 0..3
varying float v_tint;
varying float v_dry;
varying float v_cloud;
varying float v_jungle;   // 1: sample the jungle atlas (forest floor)
varying float v_tundra;
varying float v_hue;      // per clump: a little warmer or cooler green

// The ground as it is now round the camera, where it was dug or levelled (MeadowGrass.reground).
uniform sampler2D near_tex : filter_nearest;
uniform ivec2 near_at = ivec2(-100000);
uniform int near_n = 0;

float th(int ix, int iz) {
	ivec2 q = ivec2(ix, iz) - near_at;
	if (q.x >= 0 && q.y >= 0 && q.x < near_n && q.y < near_n) {
		return texelFetch(near_tex, q, 0).r;
	}
	return texelFetch(height_tex, ivec2(clamp(ix, 0, grid), clamp(iz, 0, grid)), 0).r;
}

float terrain_h(vec2 p, out vec2 grad) {
	float gx = (p.x + half_size) / cell;
	float gz = (p.y + half_size) / cell;
	int ix = min(int(floor(gx)), grid - 1);
	int iz = min(int(floor(gz)), grid - 1);
	float u = gx - float(ix);
	float v = gz - float(iz);
	float a = th(ix, iz);
	float b = th(ix + 1, iz);
	float c = th(ix, iz + 1);
	if (u + v <= 1.0) {
		grad = vec2(b - a, c - a) / cell;
		return a * (1.0 - u - v) + b * u + c * v;
	}
	float d = th(ix + 1, iz + 1);
	grad = vec2(d - c, d - b) / cell;
	return b * (1.0 - v) + c * (1.0 - u) + d * (u + v - 1.0);
}

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

// Smooth value noise on its own lattice: a density field independent of macro_noise (one noise for every
// property makes every property line up: the tall grass always where the flowers are, the bare spots with both).
float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash(i);
	float b = hash(i + vec2(1.0, 0.0));
	float c = hash(i + vec2(0.0, 1.0));
	float d = hash(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

void vertex() {
	vec3 inst = MODEL_MATRIX[3].xyz;
	vec3 cam = INV_VIEW_MATRIX[3].xyz;
	vec2 span = vec2(radius * 2.0);
	vec2 wrapped = cam.xz + mod(inst.xz - cam.xz + radius, span) - radius;
	// Which copy of the field this clump is in: an exact integer pair. Every per-clump choice hashes `key`, the
	// clump's identity in the world, not its slot in the ±radius field: with the slot, the same clumps in the same
	// kinds, heights and gaps came back every 2·radius metres, the grid the eye picked out on every meadow.
	vec2 tile = round((wrapped - inst.xz) / span);
	vec2 key = inst.xz + tile * vec2(173.31, 241.17);
	// its own place in its cell (the field's jitter repeats with the field)
	wrapped += (vec2(hash(key + 101.0), hash(key + 131.0)) - 0.5) * spacing * 0.9;
	float dist = distance(wrapped, cam.xz);
	float fade = 1.0 - smoothstep(radius * 0.7, radius * 0.97, dist);
	// Thin only as the cards are already fading out. Dropping two thirds of them from 7 m left the
	// ground a blur past the first few steps.
	float lod = step(COLOR.g, 1.0 - 0.5 * smoothstep(radius * 0.62, radius * 0.9, dist));
	float tg = 0.0;
	float tn = 0.0;
	// One fetch per climate map. taiga/jungle/steppe/red rock share biome_a; tundra/sand/swamp share biome_b.
	vec4 climate_a = vec4(0.0);
	vec4 climate_b = vec4(0.0);
	bool visible_card = fade > 0.0 && lod > 0.0;
	if (visible_card) {
		vec2 map_uv = wrapped / map_size + 0.5;
		climate_a = textureLod(biome_a, biome_uv(wrapped), 0.0);
		climate_b = textureLod(biome_b, biome_uv(wrapped), 0.0);
		tg = climate_a.r;
		tn = climate_b.r;
		float want = textureLod(grass_mask, map_uv, 0.0).r
			* (1.0 - smoothstep(0.25, 0.55, textureLod(terrain_masks, map_uv, 0.0).r));  // not in creek beds
		want *= (1.0 - 0.55 * tg);   // tufts poke through the taiga snow; the blanket stays the ground
		// bare red rock of the badlands and the canyon, the sand of the Arun basin: only a few tufts
		want *= (1.0 - 0.85 * climate_a.a) * (1.0 - 0.9 * climate_b.g);
		// density at three scales, from independent fields: broad swathes thick or thin (macro noise, ~400 m),
		// clearings of a few metres where the soil shows (value noise, ~9 m), and the clump-to-clump scatter
		float broad = smoothstep(0.2, 0.62, textureLod(macro_noise, wrapped * 0.0023 + vec2(0.37, 0.59), 0.0).r);
		float patchy = vnoise(wrapped * 0.11 + 17.0) * 0.65 + vnoise(wrapped * 0.37 - 5.0) * 0.35;
		float bare_soil = smoothstep(0.66, 0.8, patchy);
		want *= mix(0.62, 1.0, broad) * (1.0 - 0.9 * bare_soil);
		// slope: thin on steep ground; moisture: full right down to the water (a meadow is lush by a river)
		vec2 g0;
		float h0 = terrain_h(wrapped, g0);
		float slope = length(g0);
		float moist = 1.0 - smoothstep(0.6, 7.0, h0 - water_level);
		want *= 1.0 - 0.75 * smoothstep(0.45, 0.95, slope);
		want = mix(want, min(want * 1.35, 1.0), moist);
		visible_card = hash(key) <= want && hash(key + 53.0) <= 1.0 - 0.62 * tn;
	}
	for (int i = 0; i < 32 && visible_card; i++) {
		if (bare[i].z <= 0.0) {
			break;  // empty slots are packed at the end
		}
		if (distance(wrapped, bare[i].xy) < bare[i].z) {
			visible_card = false;
		}
	}
	if (!visible_card) {
		VERTEX = vec3(wrapped.x, 0.0, wrapped.y);
	} else {
		vec2 grad;
		float h = terrain_h(wrapped, grad);
		float r2 = hash(key + 17.0);
		float slope = length(grad);
		float moist = 1.0 - smoothstep(0.6, 7.0, h - water_level);
		float n1 = textureLod(macro_noise, wrapped * 0.013, 0.0).r;
		float dryness = smoothstep(0.5, 0.85, textureLod(macro_noise, wrapped * 0.004, 0.0).r + (n1 - 0.5) * 0.3);
		dryness *= 1.0 - moist;                                    // nothing parched at the water's edge
		dryness = max(dryness, smoothstep(0.5, 0.9, slope) * 0.6);  // sun-baked banks dry out first
		float tall = smoothstep(0.55, 0.72, textureLod(macro_noise, wrapped * 0.025 + vec2(0.71, 0.13), 0.0).r);
		float bloom = smoothstep(0.6, 0.75, textureLod(macro_noise, wrapped * 0.03 + vec2(0.31, 0.77), 0.0).r) * (1.0 - dryness);
		// which clump: flowers in their patches, tall grass in its swathes, dry clumps where the meadow is dry
		float col = 0.0;
		float hmul = 1.0;
		if (forest_floor) {
			// sedge and bilberry carpets. No fern or spruce-sapling card: a frond or a little spruce painted on a flat card
			// reads as a ladder standing in the ground whenever it faces the camera; the 3D ferns and the groves' 3D
			// saplings (Vegetation) stand in for them.
			col = r2 < 0.6 ? 2.0 : 1.0;
			hmul = col == 0.0 ? 1.05 : (col == 3.0 ? 2.4 : (col == 2.0 ? 0.85 : 1.15));
		} else {
			if (r2 < dryness * 0.75) col = 2.0;
			if (r2 > 1.0 - tall * 0.8) col = 1.0;
			if (hash(key + 41.0) < bloom * 0.55) col = 3.0;
			if (moist > 0.5 && r2 > 0.55) col = 1.0;   // tall, seeding grass along the banks
			// the shoreline's reed beds are gatherable clumps (Vegetation), not a wall of cards
		}
		// climate: lush, tall jungle undergrowth in the south; short, sparse, rusty tundra sward in the north
		float jg = climate_a.g;
		float st = climate_a.b;
		float swp = climate_b.b;
		if (!forest_floor) {
			// the steppe: tall, dry golden grass, few flowers; the swamp: tall lush sedge
			if (r2 < st * 0.85) col = 2.0;
			if (swp > 0.4 && r2 < swp * 0.7) col = 1.0;
			if (col == 2.0) col = mix(col, 0.0, step(0.5, jg));          // no dry clumps in the jungle
			if (col == 3.0 && tn > 0.5 && r2 > 0.15) col = 2.0;          // few flowers on the tundra
			if (tn > 0.3 && r2 < tn * 0.6) col = 2.0;
			hmul = mix(hmul, hmul * 1.35, jg);
		}
		// Elephant ear and the seedling shrub. The heliconia column is a flat orange spike, and the palm
		// frond stands up like a ladder, so neither is used on a card.
		v_jungle = 0.0;
		if (jg > 0.45 && (forest_floor || hash(key + 77.0) < jg * 0.7)) {
			v_jungle = 1.0;
			col = hash(key + 91.0) < 0.6 ? 0.0 : 3.0;
			hmul = col < 0.5 ? 1.8 : 1.45;
		} else if (jg > 0.45 && col > 2.5) {
			col = 0.0; // the meadow's flowering clump does not belong under this canopy
		}
		// the north: short straw tufts, no flowers. The dry clump, not the lush meadow.
		if (max(tn, tg) > 0.4 && v_jungle < 0.5) {
			col = 2.0;
			hmul = mix(0.55, 0.32, tn);
		}
		v_tundra = max(tn, tg);
		v_col = col;
		v_dry = max(dryness, st);
		v_tint = 0.85 + 0.3 * hash(key + 5.0);
		v_hue = hash(key + 61.0) - 0.5;
		if (tg > 0.5) hmul *= 0.75;
		vec3 local = VERTEX - inst;
		float hscale = (forest_floor || v_jungle > 0.5 || col == 4.0 ? hmul : (col == 1.0 ? 1.5 : 1.0) * mix(1.0, 1.35, jg)) * mix(0.75, 1.25, hash(key + 9.0));
		hscale *= mix(1.0, 0.72, smoothstep(0.25, 0.7, slope));   // grazed short and wind-cut on the slopes
		hscale *= mix(1.0, 0.34, tn) * mix(1.0, 0.5, smoothstep(0.35, 0.8, tg));  // straw tufts: shorter on the tundra, poking through taiga snow
		hscale *= mix(1.0, 1.55, st) * mix(1.0, 1.4, swp);   // the steppe's and the swamp's tall grass
		// six clump shapes from one mesh: as built, narrow and tall, wide and low, leaning, a sparse two-card tuft,
		// a small young tuft; and each clump turned its own way
		float shape = floor(hash(key + 171.0) * 6.0);
		vec2 sxz_sy = shape == 1.0 ? vec2(0.65, 1.3) : (shape == 2.0 ? vec2(1.35, 0.75) : (shape == 5.0 ? vec2(0.55, 0.6) : vec2(1.0)));
		if (shape == 4.0 && abs(COLOR.g - 0.5) < 0.1) {
			sxz_sy = vec2(0.0);   // this card folded away
		}
		float turn = hash(key + 151.0) * 6.2832;
		local.xz = mat2(vec2(cos(turn), sin(turn)), vec2(-sin(turn), cos(turn))) * local.xz;
		local.xz *= sxz_sy.x * (forest_floor ? 1.0 : 1.22);
		local.y *= sxz_sy.y;
		if (shape == 3.0) {
			float la = hash(key + 191.0) * 6.2832;
			local.xz += vec2(cos(la), sin(la)) * local.y * 0.35;
		}
		local.y *= fade * hscale;
		local.xz *= fade;
		float top = clamp(1.0 - UV.y, 0.0, 1.0);  // atlas: roots at the bottom (UV.y = 1)
		// the meadow always breathes a little: a slow wave rolling downwind, each clump on its own phase on top
		float wave = sin(TIME * 1.1 - dot(wrapped, wind_dir) * 0.32) * 0.65 + sin(TIME * 1.9 + hash(key + 211.0) * 6.2832) * 0.35;
		local.xz += wind_dir * wave * (0.012 + 0.05 * wind_strength) * top * top * hscale;
		// still air most of the time; a gust sweeps across the meadow now and then, more often the stronger the wind
		float front = sin(TIME * 0.21 - dot(wrapped, wind_dir) * 0.035) + 0.6 * sin(TIME * 0.077 + 1.3);
		float gust = smoothstep(0.9, 1.5, front + wind_strength * 1.2);
		if (gust > 0.0) {
			float sway = sin(TIME * 2.4 + dot(wrapped, vec2(0.21, 0.13))) * 0.5 + 0.7;
			local.xz += wind_dir * gust * sway * (0.35 + 0.65 * wind_strength) * top * top * 0.3 * hscale;
		}
		for (int i = 0; i < 8; i++) {
			if (movers[i].z <= 0.0) break;  // empty slots are packed at the end
			vec2 away = wrapped - movers[i].xy;
			float l = length(away);
			if (l >= movers[i].z) continue;
			float k = 1.0 - l / movers[i].z;
			local.xz += away / max(l, 0.05) * k * top * 0.35 * hscale;
			local.y *= 1.0 - 0.4 * k * top;
			local.xz += vec2(sin(TIME * 11.0 + r2 * 6.0), cos(TIME * 9.0 + r2 * 6.0)) * 0.05 * k * movers[i].w * top;
		}
		// Each card's foot follows the slope: level cards stood on their corners on one side and cut into the ground
		// on the other.
		VERTEX = vec3(wrapped.x, h - 0.04 + clamp(dot(grad, local.xz), -0.5, 0.5), wrapped.y) + local;
		// Tilt blade tips with the gust so light moves across the field.
		vec2 lean = wind_dir * (wave * 0.12 + gust * wind_strength * 0.38);
		lean += vec2(cos(turn), sin(turn)) * 0.24;
		NORMAL = normalize(vec3(-grad.x, 1.0, -grad.y) + vec3(lean.x, 0.0, lean.y) * top);
		v_up = normalize((VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
		v_cloud = cloud_shadow(vec3(wrapped.x, h, wrapped.y));
	}
}

void fragment() {
	vec2 uv = vec2((v_col + clamp(UV.x, 0.002, 0.998)) / columns, UV.y);
	// Cards are thin. The default mip turns a blade into a soft blob by about 8 m, then the alpha
	// scissor deletes it. Hold a sharper mip through the clump's range.
	float bias = mix(-0.8, -0.4, smoothstep(3.0, 20.0, length(VERTEX)));
	vec4 c = v_jungle > 0.5 ? texture(atlas_jungle, uv, bias) : texture(atlas, uv, bias);
	ALPHA = c.a;
	ALPHA_SCISSOR_THRESHOLD = mix(0.42, 0.32, smoothstep(6.0, 25.0, length(VERTEX)));
	NORMAL = v_up;
	float top = 1.0 - UV.y;
	// A clump grows out of one tussock: the painted blades end in a straight line across the whole card, which showed
	// as a ruled edge on the ground. Round the foot off.
	float side = abs(UV.x - 0.5) * 2.0;
	// The outer blades start higher, each at its own height and cut to a point: a smooth curve read as torn cardboard.
	float bx = UV.x * 46.0 + v_tint * 31.0;
	float blade = hash(vec2(floor(bx), floor(v_tint * 400.0)));
	float point = abs(fract(bx) - 0.5) * 2.0;
	if (top < side * (0.1 + 0.34 * side) * (0.35 + 1.0 * blade) + 0.1 * point * side) {
		discard;
	}
	vec3 albedo = c.rgb * v_tint * (forest_floor ? vec3(1.4, 1.2, 1.0) : mix(vec3(0.86, 1.0, 1.05), vec3(1.05, 1.0, 0.85), v_dry * 0.6));
	albedo = mix(albedo, vec3(dot(albedo, vec3(0.3, 0.59, 0.11))), 0.18);  // natural, not neon
	albedo *= vec3(1.0 + 0.10 * v_hue, 1.0 + 0.02 * v_hue, 1.0 - 0.08 * v_hue);   // no two clumps the same green
	albedo = mix(albedo, vec3(0.46, 0.40, 0.26), v_tundra * 0.72);  // dead straw, not a rusty meadow
	ALBEDO = albedo * mix(0.74, 1.0, smoothstep(0.0, 0.45, top)) * mix(1.0, 0.58, v_cloud);  // self-shadowed base
	ALBEDO *= mix(vec3(0.9, 0.9, 0.86), vec3(1.2, 1.1, 0.94), smoothstep(0.15, 0.92, top));
	ROUGHNESS = 0.82;
	SPECULAR = 0.08;  // a blade is matte; 0.3 mirrored the sky and read as plastic
	BACKLIGHT = albedo * canopy_transmit * 2.8 * top;  // sun through the blades, warm when the sun is low
	AO = mix(0.68, 1.0, top);
	AO_LIGHT_AFFECT = 0.35;
}
