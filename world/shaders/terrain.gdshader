// Terrain splat shader: 10 scanned PBR layers (Texture2DArray, CC0 Poly Haven; tools/blender/terrain_arrays.py)
// blended procedurally by forest mask, height, slope, macro noise and the concept's biomes. Layers:
// 0 forest floor · 1 grass · 2 mud bank · 3 mountain rock · 4 river pebbles · 5 snow · 6 red rock strata
// 7 dry dusty ground · 8 scree · 9 steppe soil
shader_type spatial;
#include "res://world/shaders/cloud_shadow.gdshaderinc"
#include "res://world/shaders/biome.gdshaderinc"
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform sampler2DArray albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
global uniform float snow_loading;
global uniform float grass_radius;   // MeadowGrass: how far the GPU sward reaches round the camera
global uniform vec3 water_glint;
uniform vec4 local_heat[4];
uniform sampler2DArray normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray arm_tex : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D forest_mask : hint_default_black, filter_linear;
uniform sampler2D grove_tex : hint_default_black, filter_linear;  // FarForest.grove_at: stands of trees
uniform sampler2D biome_tint : source_color, filter_linear;
uniform sampler2D macro_noise : hint_default_white, filter_linear_mipmap, repeat_enable;
// tools/gen_terrain.py: R creek bed · G runoff gullies · B sediment
uniform sampler2D terrain_masks : hint_default_black, filter_linear;
uniform float map_size = 260.0;
uniform float tile = 0.3;
uniform float water_level = 0.0;
uniform float rain_wetness = 0.0;
// TerrainLod's far mesh: drop its pixels inside the window the full-resolution chunks cover (xz min, xz max)
uniform bool far_mesh = false;
// The hills towns stand on (settlement_relief.gd): xz centre, reach. Their steps are bare rock, not a bank of turf.
uniform vec4 town_hill[4];
// Holes dug with the shovel (ground_dig.gd): xz, radius, depth. The hole's own mesh is drawn there instead.
uniform vec4 dug[24];
uniform int dug_count = 0;
uniform vec4 hole = vec4(0.0);
// CaveSystem: the openings of each cave (the heightmap is neither drawn nor solid there: the cave's own copy of the
// hillside, cut open, is). cave_cover = 1 on that copy, which uses this material too. One mask and its rect (x0, z0,
// x1, z1) per cave; an unused slot has an empty rect.
const int CAVE_HOLES = 4;
uniform sampler2D cave_hole_tex[CAVE_HOLES] : filter_linear, repeat_disable;
uniform vec4 cave_hole_rect[CAVE_HOLES];
uniform vec4 cave_loaded = vec4(0.0);
instance uniform float cave_cover = 0.0;

varying vec3 wpos;
varying vec3 wnrm;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	float cam_d = length(wpos - CAMERA_POSITION_WORLD);
	if (far_mesh && wpos.x > hole.x && wpos.z > hole.y && wpos.x < hole.z && wpos.z < hole.w) {
		discard;
	}
	for (int i = 0; i < dug_count; i++) {
		vec2 off = wpos.xz - dug[i].xy;
		float away = length(off) / dug[i].z;
		if (away < 1.2) {
			// the same ragged outline as GroundDig._form
			float turn = atan(off.y, off.x);
			float own = dug[i].x * 1.7 + dug[i].y * 2.3;
			if (away * (1.0 + 0.035 * sin(turn * 3.0 + own) + 0.035 * sin(turn * 7.0 - own)) < 1.05) { discard; }
		}
	}
	float cave_rim = 0.0;
	for (int i = 0; i < CAVE_HOLES; i++) {
		vec4 r = cave_hole_rect[i];
		if (wpos.x > r.x && wpos.z > r.y && wpos.x < r.z && wpos.z < r.w) {
			vec2 uv_cut = (wpos.xz - r.xy) / (r.zw - r.xy);
			cave_rim = texture(cave_hole_tex[i], uv_cut).g;
			if (cave_cover < 0.5 && cave_loaded[i] > 0.5) {
				ivec2 cell = ivec2(uv_cut * vec2(textureSize(cave_hole_tex[i], 0)));
				if (texelFetch(cave_hole_tex[i], cell, 0).r > 0.5) { discard; }
			}
		}
	}
	float n1 = texture(macro_noise, wpos.xz * 0.013).r;
	float n2 = texture(macro_noise, wpos.xz * 0.07 + vec2(0.37, 0.11)).r;
	float forest = max(texture(forest_mask, wpos.xz / map_size + 0.5).r,
		smoothstep(0.35, 0.8, texture(grove_tex, wpos.xz / map_size + 0.5).r));
	float h = wpos.y - water_level;
	float slope = 1.0 - wnrm.y;

	float w[10];
	for (int i = 0; i < 10; i++) { w[i] = 0.0; }
	float grass = clamp(1.0 - forest * 1.45 + (n1 - 0.5) * 0.42, 0.0, 1.0);
	w[0] = 1.0 - grass;
	w[1] = grass;
	// the concept's ground cover (biome.gdshaderinc)
	float st = steppe_at(wpos.xz);
	float rr = redrock_at(wpos.xz);
	float sd = sand_at(wpos.xz);
	float sw = swamp_at(wpos.xz);
	// steppe soil instead of the meadow's
	w[9] = w[1] * smoothstep(0.15, 0.7, st + (n1 - 0.5) * 0.2);
	w[1] -= w[9];
	// dry, dusty ground: the Arun basin, the badlands' and the canyon's mesa tops
	float dust = clamp(max(smoothstep(0.2, 0.7, sd), smoothstep(0.3, 0.8, rr) * 0.8) + (n2 - 0.5) * 0.25, 0.0, 1.0);
	w[7] = (w[0] + w[1] + w[9]) * dust;
	w[0] *= 1.0 - dust; w[1] *= 1.0 - dust; w[9] *= 1.0 - dust;
	vec4 tm = texture(terrain_masks, wpos.xz / map_size + 0.5);
	float creek = tm.r + (n2 - 0.5) * 0.25;
	float mud = max(1.0 - smoothstep(0.25, 1.3, h + (n2 - 0.5) * 0.7), smoothstep(0.15, 0.45, creek));
	float pebbles = max(1.0 - smoothstep(-0.75, -0.2, h + (n2 - 0.5) * 0.3), smoothstep(0.55, 0.85, creek));
	// Exposed gravel bars alternate with damp silt along the waterline.
	float gravel = smoothstep(0.37, 0.63, n1 * 0.55 + n2 * 0.45);
	pebbles = max(pebbles, gravel * (1.0 - smoothstep(0.18, 1.1, h)));
	// steep ground and the scree of eroded gullies are bare rock; the highest summits too
	// the slope's form, baked from the eroded relief: G gullies (hollows), B ridges and spurs
	float hollow = smoothstep(0.1, 0.7, tm.g);
	float crest = smoothstep(0.1, 0.7, tm.b);
	float gully = smoothstep(0.35, 0.8, tm.g) * smoothstep(0.12, 0.3, slope) * smoothstep(25.0, 60.0, h);
	// bare rock: steep ground and the crests; gentle mountain slopes keep a skin of alpine turf up to ~260 m
	float rock = max(smoothstep(0.24, 0.44, slope + (n2 - 0.5) * 0.08 + crest * 0.12 - hollow * 0.06),
		smoothstep(260.0, 320.0, h + n1 * 20.0) * smoothstep(0.12, 0.25, slope));
	// Expose fractured stone on the shoulders of ridges below the snow line.
	float shoulder = smoothstep(25.0, 90.0, h) * smoothstep(0.035, 0.17, slope);
	rock = max(rock, shoulder * smoothstep(0.32, 0.64, n1 * 0.58 + n2 * 0.42 + crest * 0.32 - hollow * 0.22));
	float northern_range = smoothstep(0.1, 0.6, taiga_at(wpos.xz) + tundra_at(wpos.xz) * 0.5);   // the snowy plateau
	float snow_line = mix(278.0, 165.0, northern_range);
	// snow lies longest in the gullies and the shaded hollows, and the wind strips it from the crests
	float snow = smoothstep(snow_line, snow_line + 30.0, h + n1 * 6.0 + hollow * 45.0 - crest * 25.0)
		* (1.0 - smoothstep(0.4, 0.58, slope - hollow * 0.12));
	// the cold north lies under snow: everywhere but the steepest rock, thinner under the densest canopy, with
	// wind-scoured patches where the ground shows
	float tg = taiga_at(wpos.xz);
	float tn = tundra_at(wpos.xz);
	float scour = smoothstep(0.62, 0.8, texture(macro_noise, wpos.xz * 0.021 + vec2(0.13, 0.57)).r + (n2 - 0.5) * 0.3);
	float cover = tg * (1.0 - smoothstep(0.5, 0.75, slope)) * (1.0 - 0.4 * smoothstep(0.6, 0.95, forest)) * (1.0 - 0.75 * scour);
	// the open tundra keeps a mosaic: snow fills the hollows, the wind strips the crests, lichen shows between
	float tundra_snow = tn * (0.2 + 0.8 * hollow) * (1.0 - 0.85 * scour) * (1.0 - smoothstep(0.42, 0.68, slope));
	snow = clamp(max(snow, max(cover, tundra_snow)) * (1.0 + 0.2 * snow_loading), 0.0, 1.0);
	// The ribs of the high ranges stand out of the snow.
	float heights = smoothstep(150.0, 260.0, h);
	float ledge = heights * smoothstep(0.16, 0.42, slope + 0.14 * (n1 - 0.5) + 0.07 * (n2 - 0.5));
	rock = max(rock, ledge);
	snow *= 1.0 - ledge * 0.9;
	if (cam_d < 28.0 && snow>0.01) {
		for (int i=0;i<4;i++) {
			float melt = (1.0-smoothstep(3.8,8.5,distance(wpos,local_heat[i].xyz)))*local_heat[i].w;
			snow *= 1.0-clamp(melt,0.0,1.0);
		}
	}
	// scree: loose stones on the mountains' middling slopes and in their gullies, below the bare rock
	float scree = max(smoothstep(0.1, 0.22, slope + (n2 - 0.5) * 0.1) * smoothstep(25.0, 70.0, h), gully * 0.8)
		* (1.0 - smoothstep(0.55, 0.9, forest)) * (1.0 - 0.8 * rr);
	float fan = heights * smoothstep(0.035, 0.15, slope) * (1.0 - smoothstep(0.16, 0.31, slope)) * scour;
	scree = max(scree, fan);
	// Water sorts loose gravel onto the approach. Exposed ribs break through
	// the soil on the flanks, with patches of the local ground left between.
	float wash = smoothstep(0.12, 0.97, cave_rim + (n2 - 0.5) * 0.48) * cave_rim;
	pebbles = max(pebbles, wash * (0.68 - 0.4 * slope));
	scree = max(scree, wash * (0.24 + 0.58 * n1));
	rock = max(rock, wash * smoothstep(0.04, 0.35, slope + (n2 - 0.5) * 0.21));
	snow *= 1.0 - fan * 0.68;
	float step_face = 0.0;
	for (int i = 0; i < 4; i++) {
		step_face = max(step_face, 1.0 - smoothstep(town_hill[i].z - 14.0, town_hill[i].z, distance(wpos.xz, town_hill[i].xy)));
	}
	step_face *= smoothstep(0.075, 0.19, slope + (n2 - 0.5) * 0.09);
	rock = max(rock, step_face);
	snow *= 1.0 - step_face * 0.9;
	// Apply in priority order (each layer covers the ones below it).
	w[0] *= (1.0 - mud); w[1] *= (1.0 - mud); w[7] *= (1.0 - mud); w[9] *= (1.0 - mud);
	w[2] = mud * (1.0 - pebbles);
	w[4] = pebbles;
	for (int i = 0; i < 10; i++) { w[i] *= (1.0 - scree); }
	w[8] = scree;
	for (int i = 0; i < 10; i++) { w[i] *= (1.0 - rock); }
	w[3] = rock * (1.0 - rr);
	w[6] = rock * rr;
	for (int i = 0; i < 10; i++) { w[i] *= (1.0 - snow); }
	w[5] = snow;

	// Offset the soil scans gradually across each meadow. Keep close-range texel density.
	vec2 field_noise = vec2(texture(macro_noise, wpos.xz * 0.0013 + vec2(0.41, 0.07)).r,
		texture(macro_noise, wpos.xz * 0.0041 + vec2(0.13, 0.77)).r);
	vec2 drift = (field_noise - 0.5) * vec2(16.0, 6.0);
	vec2 uv = (wpos.xz + drift * 0.65) * tile;
	// The ground is seen almost edge-on, so the hardware picks a blurry mip by about 8 m. Hold a sharp
	// mip through the first few dozen metres, then ease back so the horizon does not shimmer.
	float lod_bias = mix(-1.35, -0.35, smoothstep(12.0, 95.0, cam_d));
	// Rock: true triplanar (three projections blended by the normal). Picking only the dominant vertical plane
	// left hard zigzag seams wherever a slope turned through 45° and stretched the texture in between.
	vec3 tw = pow(abs(wnrm), vec3(4.0));
	tw /= (tw.x + tw.y + tw.z);
	float rs = tile * 0.45;   // big rock faces, not tiles

	vec3 alb = vec3(0.0);
	vec3 nrm = vec3(0.0);
	vec3 arm = vec3(0.0);
	float total = 0.0;
	// The soil scans' own light and dark, as a ratio to their mean. The painted ground colours below are multiplied by
	// it: laid on flat they buried the scan, and the ground read as coloured paper.
	float grain = 0.0;
	float soil_w = 0.0;
	// Past ~70 m a ground texel is smaller than a pixel: its normal and roughness maps no longer show, so they are
	// not read (two fetches per layer, three per rock projection, on most of the terrain on screen).
	bool detail = cam_d < 70.0;
	for (int i = 0; i < 10; i++) {
		if (w[i] < 0.01) continue;
		vec2 u = uv;
		vec3 a;
		vec3 nrm_i;
		vec3 arm_i;
		if (i == 3 || i == 6) {
			// Break the regular grid on large rock faces with warped strata.
			vec3 strata = wpos + vec3(n2, n1, 1.0 - n2) * 1.5;
			strata.y += sin(wpos.x * 0.063 + wpos.z * 0.09) * 1.3;
			vec3 px = vec3(strata.zy * rs, float(i));
			vec3 py = vec3(strata.xz * rs, float(i));
			vec3 pz = vec3(strata.xy * rs, float(i));
			a = texture(albedo_tex, px, lod_bias).rgb * tw.x + texture(albedo_tex, py, lod_bias).rgb * tw.y + texture(albedo_tex, pz, lod_bias).rgb * tw.z;
			if (!detail) {
				vec2 uv_wall = vec2(strata.x + strata.z * 0.82, strata.y - strata.z * 0.26);
				vec3 b = texture(albedo_tex, vec3(uv_wall * rs * 0.31, float(i)), lod_bias).rgb;
				a = mix(a, b, 0.25 + 0.44 * n1);
			}
			if (detail) {
				nrm_i = texture(normal_tex, px, lod_bias).rgb * tw.x + texture(normal_tex, py, lod_bias).rgb * tw.y + texture(normal_tex, pz, lod_bias).rgb * tw.z;
				arm_i = texture(arm_tex, px, lod_bias).rgb * tw.x + texture(arm_tex, py, lod_bias).rgb * tw.y + texture(arm_tex, pz, lod_bias).rgb * tw.z;
			} else {
				nrm_i = vec3(0.5, 0.5, 1.0);
				arm_i = vec3(1.0, 0.9, 0.0);
			}
		} else {
			// Anti-tiling: second, rotated & scaled sample blended by noise.
			vec2 u2 = mat2(vec2(0.8, -0.6), vec2(0.6, 0.8)) * u * 0.43 + 0.5;
			float mixv = smoothstep(0.35, 0.65, n2);
			a = mix(texture(albedo_tex, vec3(u, float(i)), lod_bias).rgb, texture(albedo_tex, vec3(u2, float(i)), lod_bias).rgb, mixv);
			if (detail) {
				nrm_i = texture(normal_tex, vec3(u, float(i)), lod_bias).rgb;
				arm_i = texture(arm_tex, vec3(u, float(i)), lod_bias).rgb;
				// Match the rotated scan in tangent space (+X, -Z).
				if (mixv > 0.0) {
					vec3 rot = texture(normal_tex, vec3(u2, float(i)), lod_bias).rgb;
					rot.xy = mat2(vec2(0.8, -0.6), vec2(0.6, 0.8)) * (rot.xy - 0.5) + 0.5;
					nrm_i = mix(nrm_i, rot, mixv);
					arm_i = mix(arm_i, texture(arm_tex, vec3(u2, float(i)), lod_bias).rgb, mixv);
				}
			} else {
				nrm_i = vec3(0.5, 0.5, 1.0);
				arm_i = vec3(1.0, 0.9, 0.0);
			}
		}
		float ratio = 1.0;
		if (i == 0 || i == 1 || i == 9) {
			const vec3 LUM = vec3(0.299, 0.587, 0.114);
			ratio = clamp(dot(a, LUM) / max(dot(textureLod(albedo_tex, vec3(u, float(i)), 8.0).rgb, LUM), 0.01), 0.25, 2.4);
			grain += ratio * w[i];
			soil_w += w[i];
		}
		float relief = 1.0 - smoothstep(42.0, 70.0, cam_d);
		nrm_i = mix(vec3(0.5, 0.5, 1.0), nrm_i, relief);
		arm_i = mix(vec3(1.0, 0.9, 0.0), arm_i, relief);
		if (i == 1) {
			// Meadow: keep the scan's detail (its brightness) but give it living colour — lush green with
			// drier, yellowed patches (the same macro noise drives the grass blades' colour).
			float lum = dot(a, vec3(0.299, 0.587, 0.114));
			float dry = smoothstep(0.48, 0.82, texture(macro_noise, wpos.xz * 0.004).r + (n1 - 0.5) * 0.3);
			float lush = smoothstep(0.38, 0.72, texture(macro_noise, wpos.xz * 0.009 + vec2(0.17, 0.63)).r);
			// (the scan is pale dry earth: left alone it showed through as khaki between the clumps)
			// two greens and a straw, so a field is not one colour; the scan's brightness stays in the grain
			vec3 meadow = mix(vec3(0.135, 0.17, 0.06), vec3(0.28, 0.24, 0.115), dry * 0.55);
			meadow = mix(meadow, vec3(0.1, 0.145, 0.045), lush * 0.4);
			a = mix(a, meadow * ratio, 0.7);
			// alpine turf: higher up the sward is shorter, olive and straw-coloured, patched with lichen
			float alp = smoothstep(70.0, 220.0, h);
			a = mix(a, a * vec3(1.08, 0.98, 0.72) * mix(1.0, 1.15, n2), alp * 0.65);
		}
		if (i == 5) {
			// fresh snow: bright and cool in the shade. A low sun (water_glint) warms the lit face, the alpenglow.
			// The scan's crystals stay in the brightness. Crushing them to a flat white is what made the
			// ground a blur past the first few metres, once the mip had averaged the scan away.
			float ls = dot(a, vec3(0.299, 0.587, 0.114));
			float grain = clamp(0.84 + (ls - 0.52) * 1.25, 0.6, 1.2);
			// Under the noon sun an albedo of 0.9+ clipped to one flat white and the slope's shading was lost:
			// 0.6 (with the eye opened for the dark spruce wood) keeps every drift, ridge and hollow readable. Wind drifts and blue hollows break the sheet.
			float drift = texture(macro_noise, wpos.xz * 0.045 + vec2(0.71, 0.29)).r;
			vec3 snow_col = vec3(0.6, 0.645, 0.7) * grain * (0.9 + 0.16 * drift);
			snow_col = mix(snow_col, snow_col * vec3(0.86, 0.92, 1.04), hollow * 0.55);
			a = mix(snow_col, snow_col * water_glint * vec3(1.15, 1.05, 0.92), 0.28);
		}
		if (i == 3) {
			// Rock: the lichen scan is near black-brown and read as bare earth on the hillsides; lift it toward the
			// weathered sandstone of the 3D outcrops (Vegetation._place_outcrops), keeping all its lichen contrast.
			// the scan is a warm tan rock face: a little greyer for the ranges, more so up high
			float lr = dot(a, vec3(0.299, 0.587, 0.114));
			a = mix(a, vec3(lr) * vec3(1.02, 1.0, 0.96), 0.3 + 0.3 * smoothstep(150.0, 350.0, h));
			// big patches of different stone (warm ochre, cool grey, dark), as a real range is never one colour;
			// dark, damp gullies and pale, weathered crests: the form reads from kilometres away
			float m = texture(macro_noise, wpos.xz * 0.0025 + vec2(0.61, 0.23)).r;
			vec3 tone = mix(vec3(1.08, 0.98, 0.84), vec3(0.86, 0.9, 0.96), smoothstep(0.35, 0.65, m));
			tone = mix(tone, vec3(0.7, 0.68, 0.66), smoothstep(0.62, 0.8, n1) * 0.6);
			a *= tone * mix(1.0, 0.62, hollow) * mix(1.0, 1.28, crest);
			float rift = texture(macro_noise, vec2(wpos.x * 0.006 + wpos.z * 0.014, wpos.y * 0.004)).r;
			a *= mix(vec3(1.0), vec3(0.56, 0.72, 0.86) * mix(0.48, 1.12, smoothstep(0.31, 0.74, rift)), smoothstep(15.0, 66.0, h));
		}
		if (i == 0) {
			// Forest floor: dark, damp litter with mossy patches (no bright bare dirt under the trees).
			// moss and low green growth in broad patches, so a slope under open trees isn't one flat brown sheet
			float moss = smoothstep(0.3, 0.62, n2 + (n1 - 0.5) * 0.5 + (texture(macro_noise, wpos.xz * 0.11).r - 0.5) * 0.35);
			float damp = smoothstep(0.55, 0.82, n1);
			vec3 litter = vec3(0.2, 0.14, 0.085) * ratio;   // brown needles and leaves, not orange sand
			vec3 green = vec3(0.12, 0.15, 0.055) * ratio;    // moss
			a = mix(a, mix(litter, green, moss), 0.78) * mix(0.9, 0.76, damp);
		}
		alb += a * w[i];
		nrm += nrm_i * w[i];
		arm += arm_i * w[i];
		total += w[i];
	}
	total = max(total, 0.0001);
	alb /= total; nrm /= total; arm /= total;
	grain = soil_w > 0.01 ? mix(1.0, grain / soil_w, min(soil_w * 2.0, 1.0)) : 1.0;
	vec3 biome = texture(biome_tint, wpos.xz / map_size + 0.5).rgb;
	alb *= mix(0.96, 1.04, n1) * mix(vec3(1.0), biome, 0.14);
	// Wet darkening near the waterline.
	float wet = max(max(1.0 - smoothstep(-0.1, 0.5, h), smoothstep(0.35, 0.8, tm.r) * 0.85), rain_wetness * 0.75);
	// ---- climate bands
	float jg = jungle_at(wpos.xz);
	float ground = w[0] + w[1] + w[7] + w[9];   // the soil layers (meadow, forest floor, dust, steppe)
	if (tn > 0.0) {
		// tundra: lichen-grey and moss-olive mottling with rusty dwarf-shrub patches, snow lying in hollows
		float l = dot(alb, vec3(0.299, 0.587, 0.114));
		float m1 = texture(macro_noise, wpos.xz * 0.05).r;
		float m2 = texture(macro_noise, wpos.xz * 0.21 + vec2(0.4, 0.1)).r;
		vec3 lichen = mix(vec3(0.46, 0.47, 0.40), vec3(0.30, 0.33, 0.18), smoothstep(0.35, 0.7, m1));
		lichen = mix(lichen, vec3(0.42, 0.24, 0.12), smoothstep(0.62, 0.8, m2) * 0.8);
		alb = mix(alb, lichen * clamp(l / 0.3, 0.7, 1.3), tn * ground * 0.85);
		float patch = smoothstep(0.58, 0.7, texture(macro_noise, wpos.xz * 0.018 + vec2(0.7, 0.3)).r + (1.0 - wnrm.y) * -1.5);
		alb = mix(alb, vec3(0.86, 0.88, 0.92), patch * tn * smoothstep(0.5, 1.0, tn));
	}
	if (jg > 0.0) {
		// jungle: deep, saturated greens in the open; dark red-brown soil and leaf litter under the canopy
		alb = mix(alb, alb * vec3(0.7, 0.95, 0.55), jg * w[1] * 0.7);
		vec3 soil = mix(vec3(0.20, 0.10, 0.05), vec3(0.11, 0.13, 0.05), smoothstep(0.4, 0.7, n2));
		alb = mix(alb, soil * (0.8 + 0.4 * n1), jg * w[0] * 0.7);
	}
	// ---- ground cover painted on the concept (biome.gdshaderinc): the layers above carry steppe, red rock and sand;
	// the steppe's soil is warmed toward dry gold, the swamp darkened to peat
	float lum_g = dot(alb, vec3(0.299, 0.587, 0.114));
	if (st > 0.0) {
		float m = texture(macro_noise, wpos.xz * 0.012 + vec2(0.31, 0.77)).r;
		vec3 gold = mix(vec3(0.52, 0.44, 0.20), vec3(0.38, 0.37, 0.17), smoothstep(0.38, 0.72, m));
		alb = mix(alb, gold * clamp(lum_g / 0.3, 0.7, 1.3), st * w[9] * 0.55);
	}
	if (sw > 0.0) {
		// the swamp: dark peat and wet moss, standing water in the hollows
		vec3 muck = mix(vec3(0.08, 0.09, 0.05), vec3(0.15, 0.19, 0.08), smoothstep(0.35, 0.7, n2));
		alb = mix(alb, muck, sw * ground * 0.65);
		wet = max(wet, sw * 0.55 * (1.0 - smoothstep(1.0, 3.5, h)));
	}
	alb *= mix(1.0, 0.62, wet);
	// Puddles: after a while of rain, water stands in the flat hollows of soil and mud (never on rock, snow, under the
	// forest litter it soaks into, or on a slope). They grow with the wetness and dry from the edges.
	float level_ground = 1.0 - smoothstep(0.015, 0.06, slope);
	float pud_n = texture(macro_noise, wpos.xz * 0.09 + vec2(0.23, 0.81)).r * 0.7 + n2 * 0.3 + hollow * 0.25;
	float puddle = smoothstep(0.78 - rain_wetness * 0.2, 0.83 - rain_wetness * 0.2, pud_n) * level_ground
		* smoothstep(0.35, 0.8, rain_wetness) * (w[1] + w[2] + w[7] + w[9] + w[0] * 0.4) * (1.0 - w[5]);
	alb = mix(alb, alb * 0.45, puddle);
	alb = mix(alb, vec3(dot(alb, vec3(0.299, 0.587, 0.114))), w[2] * 0.35);  // muddy banks: earthy, not orange
	// Beyond the 3D grass, the ground reads as covered: meadows a deeper green, forests in their canopy's shade.
	float far = smoothstep(18.0, 90.0, cam_d);
	// Under the 3D grass the ground is the dark, shaded base of the sward: gaps between clumps read as grass, not dirt.
	// (wherever MeadowGrass grows: open, dry ground up to fairly steep slopes, including the rock layer's edge)
	float grassy = (1.0 - step_face) * (1.0 - smoothstep(0.42, 0.62, slope)) * (1.0 - w[2] - w[4] - w[5]) * (1.0 - smoothstep(0.62, 0.9, forest));
	// Out to where the clumps fade, so the gaps between them never show pale earth: the field read as dots of
	// grass on bare ground past the first few metres.
	float sward = clamp(grassy, 0.0, 1.0) * (1.0 - smoothstep(grass_radius * 0.45, grass_radius * 0.95, cam_d)) * (1.0 - wet);
	// warm olive, not grey: lit by the blue sky a darker, neutral base read as slate between the clumps
	vec3 sward_col = mix(vec3(0.085, 0.09, 0.038), vec3(0.135, 0.145, 0.055), smoothstep(3.0, grass_radius * 0.6, cam_d));
	alb = mix(alb, sward_col * (0.8 + 0.4 * n2) * grain, sward * 0.8);
	// under the trees: dark, damp humus between the forest-floor plants
	// out to where the 3D plants thin, so the walk through a stand is litter and moss, not the pale scan
	float humus = (1.0 - step_face) * smoothstep(0.35, 0.75, forest) * (1.0 - smoothstep(0.45, 0.65, slope)) * (1.0 - w[2] - w[4] - w[5])
		* (1.0 - smoothstep(22.0, 80.0, cam_d)) * (1.0 - wet);
	// ... broken by low moss and sward in broad patches: in an open grove a sunlit slope was one sheet of bare earth
	float mossy = smoothstep(0.35, 0.65, n2 + (n1 - 0.5) * 0.5 + (texture(macro_noise, wpos.xz * 0.11).r - 0.5) * 0.35);
	float pocket = smoothstep(0.6, 0.85, n1);
	// brown needles, moss, and a damper pocket. The canopy's shade darkens it further.
	vec3 humus_col = mix(vec3(0.15, 0.105, 0.065), vec3(0.095, 0.115, 0.045), mossy * 0.75);
	humus_col = mix(humus_col, humus_col * 0.8, pocket * 0.45);
	alb = mix(alb, humus_col * (0.85 + 0.3 * n2) * grain, clamp(humus, 0.0, 1.0) * 0.62);
	alb = mix(alb, alb * vec3(0.88, 0.92, 0.74), far * w[1] * (1.0 - wet));
	// Past the 3D grass the field keeps its tussocks: dark gaps and pale heads at two scales. Without them the meadow
	// turned into a mown lawn where the cards stopped.
	vec2 meadow_uv = wpos.xz + drift + vec2(n1, field_noise.y) * 1.4;
	vec2 clump_uv = mat2(vec2(0.92, 0.392), vec2(-0.392, 0.92)) * meadow_uv;
	float tus = texture(macro_noise, clump_uv * 0.31 + vec2(0.19, 0.47), -0.4).r * 0.55
		+ texture(macro_noise, meadow_uv * 0.092 + vec2(0.83, 0.21), -0.4).r * 0.45;
	float tussock = smoothstep(grass_radius * 0.45, grass_radius * 0.95, cam_d) * grassy * (1.0 - wet);
	alb *= mix(vec3(1.0), mix(vec3(0.5, 0.56, 0.52), vec3(1.34, 1.24, 1.02), smoothstep(0.3, 0.7, tus)), tussock * 0.55);
	float verge = smoothstep(0.12, 0.7, h) * (1.0 - smoothstep(1.0, 4.0 + 3.0 * n1, h));
	alb *= mix(vec3(1.0), vec3(0.57, 0.86, 0.59), verge * grassy * smoothstep(0.23, 0.66, field_noise.y + 0.22 * n1));
	// Macro variation: seen from a ridge the valley was one flat green. Broad fields of fresher and drier grass,
	// lighter crests and darker hollows give the far land the patchwork a real landscape has.
	float fk = smoothstep(60.0, 450.0, cam_d);
	float fm1 = field_noise.x;
	float fm2 = field_noise.y;
	vec3 field = mix(vec3(0.82, 0.9, 0.7), vec3(1.14, 1.05, 0.82), smoothstep(0.3, 0.7, fm1)) * (0.86 + 0.28 * fm2);
	alb = mix(alb, alb * field, fk * (1.0 - w[5]) * (1.0 - wet) * 0.75);
	alb *= 1.0 + (crest * 0.14 - hollow * 0.16) * fk * (1.0 - w[5]);
	// beyond the impostors: the ground under a canopy is in its shade and reads as a dark green mass of crowns.
	// It starts where the impostors start, so a far stand stands on its own shade, not as dark rows on a lawn.
	float canopy = smoothstep(0.25, 0.8, forest);
	alb = mix(alb, vec3(0.05, 0.075, 0.035) * (0.8 + 0.4 * n1), canopy * smoothstep(180.0, 1200.0, cam_d) * 0.85);
	alb *= mix(1.0, 0.62, far * canopy);
	// beyond the impostors the snowy taiga's canopy reads grey-white, not the summer forest's dark green
	alb = mix(alb, vec3(0.62, 0.66, 0.68) * (0.85 + 0.3 * n1), tg * canopy * smoothstep(180.0, 1200.0, cam_d) * 0.7);
	ALBEDO = alb * mix(1.0, 0.58, cloud_shadow(wpos));
	NORMAL_MAP = nrm;
	NORMAL_MAP_DEPTH = 1.0;
	AO = arm.r;
	AO_LIGHT_AFFECT = 0.4;
	// Ground is matte (scanned roughness on the meadow layer let it mirror the bright sky at grazing angles).
	ROUGHNESS = mix(max(arm.g, 0.85), 0.25, wet * 0.7);
	// Dry soil and sward reflect very little (F0 ~1-2 %). At 0.25 the sky's Fresnel glint at grazing angles lit the
	// dark ground between grass clumps blue-grey, and dry meadow read as puddles. Wet ground still shines.
	SPECULAR = mix(0.12, 0.5, wet);
	// standing water: a flat mirror of the sky (the ground's bumps are under it)
	ROUGHNESS = mix(ROUGHNESS, 0.13, puddle);  // rain-pocked: a mirror turned a campfire into a second sun
	SPECULAR = mix(SPECULAR, 0.5, puddle);
	NORMAL_MAP = mix(nrm, vec3(0.5, 0.5, 1.0), puddle);
	// The filtered scan supplies crystal normals at distance as well as up close.
	ROUGHNESS = mix(ROUGHNESS, mix(0.78,0.92,arm.g), w[5]);
	SPECULAR = mix(SPECULAR,0.23,w[5]);
	METALLIC = 0.0;
}
