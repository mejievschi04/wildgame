// Open water shared by the river, creeks, lakes and the sea.
// Vertex colour: R kind (0 river, 0.35 lake, 0.65 swamp, 1 sea), G/B flow direction, A speed.
// Waves are a few sine layers (not a fluid sim). Detail falls off with distance and the water-quality preset.
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, diffuse_burley, specular_schlick_ggx;
#include "res://world/shaders/biome.gdshaderinc"

uniform vec3 shallow_color : source_color = vec3(0.2, 0.33, 0.27);
uniform vec3 deep_color : source_color = vec3(0.02, 0.07, 0.12);
uniform vec3 foam_color : source_color = vec3(0.86, 0.91, 0.93);
instance uniform vec4 rapids = vec4(0.0, 0.0, 0.0, 0.0);
instance uniform float ice_start = -100000.0;
uniform float depth_fade = 1.7;
uniform float still = 0.0;   // 1 while the surface cuts the lens: flat, so it meets the water line (world/underwater.gd)
uniform sampler2D wave_a : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D wave_b : hint_normal, filter_linear_mipmap, repeat_enable;
uniform vec2 flow = vec2(0.0, 0.02);
uniform sampler2D depth_tex : hint_depth_texture, filter_linear;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;

global uniform float wind_strength;
global uniform vec2 wind_direction;
global uniform vec3 cloud_sun_dir;
global uniform float cloud_cover;
global uniform float rain_amount;
global uniform float water_quality;
global uniform vec3 water_zenith;
global uniform vec3 water_horizon;
global uniform vec3 water_glint;
global uniform vec3 water_moon_dir;
global uniform vec4 ripple_0;
global uniform vec4 ripple_1;
global uniform vec4 ripple_2;
global uniform vec4 ripple_3;

varying vec3 wpos;
varying float wave_h;

float _ring(vec4 r, vec2 xz) {
	if (r.w < 0.02) {
		return 0.0;
	}
	float age = TIME - r.z;
	if (age < 0.0 || age > 2.6) {
		return 0.0;
	}
	float rad = age * (1.3 + r.w);
	float d = length(xz - r.xy);
	return exp(-abs(d - rad) * 14.0) * (1.0 - age / 2.6) * r.w;
}

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float kind = COLOR.r;
	float frozen = smoothstep(0.35, 0.6, max(taiga_at(wpos.xz), tundra_at(wpos.xz))) * (rapids.w > 0.0 ? smoothstep(ice_start, ice_start + 1.0, UV.x * 18.0) : 1.0);
	vec2 dir = vec2(COLOR.g, COLOR.b) - vec2(0.5);
	if (length(dir) < 0.08) {
		dir = wind_direction;
	}
	dir = normalize(dir + vec2(0.0001));
	float spd = COLOR.a;
	float q = clamp(water_quality, 0.0, 3.0);
	float dist = distance(CAMERA_POSITION_WORLD.xz, wpos.xz);
	float amp = 0.012 + q * 0.008;
	amp *= 0.55 + wind_strength * 0.9;
	amp *= mix(1.0, 1.7, step(0.85, kind));
	amp *= mix(1.0, 0.35, smoothstep(0.5, 0.75, kind));
	amp *= (0.45 + spd);
	amp *= (1.0 - frozen);
	amp *= smoothstep(520.0, 180.0, dist);
	if (q < 0.5) {
		amp *= 0.35;
	}
	float along = dot(wpos.xz, dir);
	float across = dot(wpos.xz, vec2(-dir.y, dir.x));
	float h = sin(along * 0.33 + TIME * (0.55 + spd * 0.8)) * 0.65;
	h += sin(across * 0.71 + TIME * 0.42) * 0.35;
	if (q >= 2.5 && dist < 200.0) {
		h += sin(along * 1.15 - TIME * (0.9 + wind_strength)) * 0.22;
	}
	wave_h = h;
	VERTEX.y += h * amp * (1.0 - still);
}

void fragment() {
	float kind = COLOR.r;
	float spd = COLOR.a;
	vec2 dir = vec2(COLOR.g, COLOR.b) - vec2(0.5);
	if (length(dir) < 0.08) {
		dir = flow + wind_direction * 0.25;
	}
	dir = normalize(dir + vec2(0.0001));
	float q = clamp(water_quality, 0.0, 3.0);
	float dist = distance(CAMERA_POSITION_WORLD.xz, wpos.xz);
	float near = smoothstep(200.0, 25.0, dist);
	float mid = smoothstep(500.0, 75.0, dist);

	vec2 scroll = dir * (TIME * (0.04 + spd * 0.12));
	vec2 uv1 = wpos.xz * 0.09 + scroll;
	vec2 uv2 = wpos.xz * 0.23 - vec2(-dir.y, dir.x) * TIME * (0.03 + spd * 0.05);
	vec3 n1 = texture(wave_a, uv1).rgb * 2.0 - 1.0;
	vec3 n2 = texture(wave_b, uv2).rgb * 2.0 - 1.0;
	// Two overlapping drift cycles keep neighbouring velocities from stretching the ripples.
	float drift = UV2.x * mid;
	vec2 phase = fract(vec2(TIME * 0.33) + vec2(0.0, 0.5));
	vec2 travel = dir * spd * 6.0;
	float crossfade = abs(phase.x * 2.0 - 1.0);
	if (drift > 0.001) {
		vec2 a = (wpos.xz - travel * phase.x) * 0.14;
		vec2 b = (wpos.xz - travel * phase.y) * 0.14;
		vec3 current = mix(texture(wave_a, a).rgb, texture(wave_a, b).rgb, crossfade);
		n1 = mix(n1, current * 2.0 - 1.0, drift);
	}
	vec3 n = normalize(n1 + n2);
	if (rain_amount > 0.02 && dist < 80.0) {
		float drop = texture(wave_b, wpos.xz * 1.7 + vec2(TIME * 0.4, rain_amount)).r;
		n.xy += (drop - 0.5) * rain_amount * 0.45 * near;
	}
	if (q >= 2.0 && dist < 40.0) {
		float rings = _ring(ripple_0, wpos.xz) + _ring(ripple_1, wpos.xz) + _ring(ripple_2, wpos.xz) + _ring(ripple_3, wpos.xz);
		n.xy += rings * 1.4;
		n = normalize(n);
	}
	float nscale = mix(0.15, 0.85, near) * mix(0.4, 1.0, q / 3.0);
	// Apply world-space slopes once for both lighting and reflected highlights.
	vec3 base_normal = NORMAL;
	vec3 slope = mat3(VIEW_MATRIX) * vec3(n.x, 0.0, -n.y);
	NORMAL = normalize(base_normal + slope * nscale * mix(0.25, 0.85, near));

	float raw = texture(depth_tex, SCREEN_UV).r;
	vec4 ndc = vec4(SCREEN_UV * 2.0 - 1.0, mix(CLIP_SPACE_FAR, 1.0, raw), 1.0);
	vec4 view_p = INV_PROJECTION_MATRIX * ndc;
	view_p.xyz /= view_p.w;
	float depth = clamp(VERTEX.z - view_p.z, 0.0, 24.0);
	float fade = depth_fade * mix(1.15, 0.55, smoothstep(0.5, 0.75, kind));
	float k = 1.0 - exp(-depth / fade);

	vec3 shallow = shallow_color;
	vec3 deep = deep_color;
	if (kind > 0.5 && kind < 0.82) {
		shallow = vec3(0.15, 0.16, 0.08);
		deep = vec3(0.04, 0.045, 0.025);
	} else if (kind > 0.85) {
		shallow = vec3(0.09, 0.20, 0.22);
		deep = vec3(0.01, 0.04, 0.06);
	}
	shallow = mix(shallow, shallow * vec3(0.72, 0.78, 0.8), cloud_cover * 0.65);
	// Deep water is the dark of today's sky. A swamp stays olive.
	float sky_take = kind > 0.5 && kind < 0.82 ? 0.15 : 0.28;
	if (kind < 0.5) {
		deep = vec3(0.012, 0.084, 0.078);
		shallow *= vec3(0.78, 1.22, 1.18);
	}
	deep = mix(deep, water_zenith * 0.34, sky_take);

	vec3 behind = shallow;
	float refr_k = 0.0;
	if (q >= 2.0 && dist < 75.0) {
		vec2 refr = SCREEN_UV + n.xy * (0.012 + 0.01 * float(q >= 2.5)) * k * near;
		behind = textureLod(screen_tex, refr, mix(2.0, 0.0, near)).rgb;
		// Reverse-Z. Don't pull a foreground bank into the refracted riverbed.
		if (texture(depth_tex, refr).r > FRAGCOORD.z) {
			behind = textureLod(screen_tex, SCREEN_UV, 0.0).rgb;
		}
		refr_k = 1.0 - smoothstep(50.0, 75.0, dist);
		if (q >= 2.0 && depth < 2.2 && dist < 40.0) {
			float c1 = texture(wave_a, wpos.xz * 0.55 + scroll * 2.0).r;
			float c2 = texture(wave_b, wpos.xz * 0.9 - scroll).g;
			float caustic = smoothstep(0.55, 0.85, c1 * c2 * 2.0);
			behind += behind * caustic * (1.0 - k) * 0.35;
		}
	}
	vec3 tint = mix(shallow, deep, k);
	// Far water dissolves into the horizon, the same way the ridges do.
	float far = smoothstep(60.0, 650.0, dist);
	tint = mix(tint, water_horizon * 0.72, far * (0.25 + 0.55 * k));
	float clear_k = (1.0 - clamp(k * 0.9 + 0.06, 0.0, 1.0)) * mix(0.35, 1.0, refr_k);
	ALBEDO = tint * (1.0 - clear_k * 0.85);
	vec3 transmission = exp(-vec3(0.98, 0.44, 0.38) * depth);
	EMISSION = behind * transmission * clear_k * refr_k;

	if (kind > 0.5 && kind < 0.82 && dist < 30.0) {
		float mote = smoothstep(0.72, 0.86, texture(wave_a, wpos.xz * 1.8 + vec2(0.0, TIME * 0.02)).r);
		EMISSION += vec3(0.25, 0.28, 0.16) * mote * (1.0 - k) * 0.25;
	}

	float fn = texture(wave_a, wpos.xz * 0.55 + dir * TIME * (0.4 + spd)).r * texture(wave_b, wpos.xz * 1.1 - dir * TIME * 0.3).g;
	float patches = smoothstep(0.42, 0.72, texture(wave_a, wpos.xz * 0.035).g);
	float foam = (1.0 - smoothstep(0.015, 0.16, depth)) * smoothstep(0.22, 0.42, fn) * patches * 0.55 * mid;
	foam += spd * smoothstep(0.55, 0.8, fn) * 0.25 * mid;
	if (UV2.y > 0.001 && drift > 0.001) {
		vec2 a = (wpos.xz - travel * phase.x) * 0.20;
		vec2 b = (wpos.xz - travel * phase.y) * 0.20;
		float lace = mix(texture(wave_b, a).r, texture(wave_b, b).r, crossfade);
		float froth = smoothstep(0.43, 0.68, lace + (fn - 0.25) * 0.34);
		foam = max(foam, drift * UV2.y * (0.085 + 0.76 * froth));
	}
	if (rapids.w > 0.0) {
		vec4 plunge = rapids;
		vec2 rel = wpos.xz - plunge.xy;
		float down = dot(rel, dir);
		float reach = length(vec2(dot(rel, vec2(-dir.y, dir.x)), down * (down > 0.0 ? 0.45 : 1.0)));
		float zone = (1.0 - smoothstep(plunge.z * 0.25, plunge.z, reach)) * plunge.w;
		if (zone > 0.0) {
			vec2 patch_uv = rel - dir * TIME * 0.85;
			float warp = sin(patch_uv.x * 1.9 + cos(patch_uv.y * 2.2));
			float swirls = sin(patch_uv.y * 3.7 + warp * 2.8) + cos(patch_uv.x * 4.5 - warp);
			float lace = 1.0 - smoothstep(0.08, 0.58, abs(swirls));
			foam = max(foam, zone * (lace * 0.85 + 0.1));
		}
	}
	if (q >= 2.0 && dist < 40.0) {
		foam = max(foam, _ring(ripple_0, wpos.xz) * 0.35);
	}
	ALBEDO = mix(ALBEDO, foam_color, clamp(foam, 0.0, 1.0) * 0.75);

	vec3 n_world = normalize(mat3(INV_VIEW_MATRIX) * NORMAL);
	vec3 to_cam = normalize(CAMERA_POSITION_WORLD - wpos);
	vec3 sun = normalize(cloud_sun_dir + vec3(0.0001));
	float sun_up = smoothstep(-0.05, 0.25, cloud_sun_dir.y);
	vec3 moon = normalize(water_moon_dir + vec3(0.0001));
	float spec = pow(clamp(dot(reflect(-to_cam, n_world), sun), 0.0, 1.0), mix(90.0, 220.0, near));
	float mspec = pow(clamp(dot(reflect(-to_cam, n_world), moon), 0.0, 1.0), 90.0);
	EMISSION += water_glint * spec * sun_up * (1.0 - cloud_cover * 0.75) * (1.0 - foam) * 0.5;
	EMISSION += vec3(0.82, 0.88, 0.98) * mspec * (1.0 - sun_up) * (1.0 - foam) * 0.4;

	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.2);
	// Grazing water is the sky. Looking down, the bed stays.
	ALBEDO *= mix(1.0, 0.58, fres * (1.0 - clamp(foam, 0.0, 1.0)));
	EMISSION += water_horizon * fres * (1.0 - clamp(foam, 0.0, 1.0)) * 0.16;
	ROUGHNESS = mix(mix(0.05, 0.2, 1.0 - near), 0.55, foam);
	METALLIC = 0.0;
	SPECULAR = mix(0.36, 0.65, fres) * mix(0.72, 1.0, mid);
	// Trace the reflected ray against the opaque scene. Fade to the sky at viewport edges.
	if (q >= 2.0 && dist < 85.0 && fres > 0.025 && CAMERA_POSITION_WORLD.y > wpos.y) {
		vec3 ray = reflect(-VIEW, NORMAL);
		float last_t = 0.0;
		for (int i = 1; i <= 16; i++) {
			float t = 0.18 * float(i * i);
			vec4 clip = PROJECTION_MATRIX * vec4(VERTEX + ray * t, 1.0);
			if (clip.w < 0.01) break;
			vec2 uv = clip.xy / clip.w * 0.5 + 0.5;
			vec2 border = min(uv, 1.0 - uv);
			if (min(border.x, border.y) < 0.0) break;
			float scene_z = textureLod(depth_tex, uv, 0.0).r;
			if (scene_z > clip.z / clip.w) {
				// Refine the crossing to avoid stepped bands in reflected trunks.
				float lo = last_t;
				float hi = t;
				for (int j = 0; j < 3; j++) {
					float probe = (lo + hi) * 0.5;
					vec4 test = PROJECTION_MATRIX * vec4(VERTEX + ray * probe, 1.0);
					vec2 sample_uv = test.xy / test.w * 0.5 + 0.5;
					float z = textureLod(depth_tex, sample_uv, 0.0).r;
					if (z > test.z / test.w) {
						hi = probe;
						uv = sample_uv;
						scene_z = z;
						clip = test;
					} else {
						lo = probe;
					}
				}
				vec4 hit = INV_PROJECTION_MATRIX * vec4(uv * 2.0 - 1.0, scene_z, 1.0);
				float gap = hit.z / hit.w + clip.w;
				float strength = (1.0 - smoothstep(0.1, 0.5 + t - last_t, gap))
					* smoothstep(0.0, 0.08, min(border.x, border.y)) * (1.0 - smoothstep(55.0, 85.0, dist))
					* smoothstep(0.025, 0.55, fres) * (1.0 - clamp(foam, 0.0, 1.0));
				ALBEDO *= 1.0 - strength;
				SPECULAR *= 1.0 - strength;
				EMISSION = mix(EMISSION, textureLod(screen_tex, uv, 1.65).rgb, strength);
				break;
			}
			last_t = t;
		}
	}
	ALPHA = smoothstep(0.0, 0.28, depth);

	if (CAMERA_POSITION_WORLD.y < wpos.y) {
		// From below (Snell): the whole world above is squeezed into a bright round window overhead. Past 48.6 degrees
		// the surface is a mirror of the water itself, so nothing of the bank shows through it.
		vec3 dir = -to_cam;
		vec3 up = normalize(vec3(n.x * 0.16, 1.0, -n.y * 0.16) + vec3(dFdx(wave_h), 0.0, dFdy(wave_h)) * 0.02);
		float ci = clamp(dot(dir, up), 0.0, 1.0);
		float s2 = 1.77 * (1.0 - ci * ci);
		float day = smoothstep(-0.1, 0.25, cloud_sun_dir.y);
		vec3 body = (kind > 0.5 && kind < 0.82 ? vec3(0.020, 0.020, 0.006) : vec3(0.008, 0.052, 0.048)) * (0.06 + day);
		vec3 mirror = body * (1.0 + 1.6 * smoothstep(0.1, 0.5, length(n.xy)));
		vec3 col = mirror;
		if (s2 < 1.0) {
			vec3 out_dir = normalize(refract(dir, -up, 1.33));
			vec3 sky = mix(water_horizon, water_zenith, smoothstep(0.0, 0.8, out_dir.y));
			vec4 clip = PROJECTION_MATRIX * VIEW_MATRIX * vec4(wpos + out_dir * 40.0, 1.0);
			if (clip.w > 0.1) {
				vec2 uv = clip.xy / clip.w * 0.5 + 0.5;
				vec2 edge = min(uv, 1.0 - uv);
				float raw_z = textureLod(depth_tex, uv, 0.0).r;
				vec4 q = INV_PROJECTION_MATRIX * vec4(uv * 2.0 - 1.0, max(raw_z, 0.00001), 1.0);
				float high = (INV_VIEW_MATRIX * vec4(q.xyz / q.w, 1.0)).y;
				float seen = smoothstep(0.0, 0.08, min(edge.x, edge.y)) * smoothstep(0.1, 0.6, high - wpos.y);
				sky = mix(sky, textureLod(screen_tex, uv, 1.5).rgb, seen);
			}
			sky += water_glint * pow(max(dot(out_dir, sun), 0.0), 350.0) * 6.0 * sun_up * (1.0 - cloud_cover * 0.75);
			float ct = sqrt(1.0 - s2);
			float rs = (1.33 * ci - ct) / (1.33 * ci + ct);
			float rp = (ci - 1.33 * ct) / (ci + 1.33 * ct);
			col = mix(sky, mirror, clamp(0.5 * (rs * rs + rp * rp), 0.0, 1.0));
		}
		ALBEDO = vec3(0.0);
		EMISSION = col;
		SPECULAR = 0.0;
		ROUGHNESS = 1.0;
		ALPHA = 1.0;
	}

	float frozen = smoothstep(0.35, 0.6, max(taiga_at(wpos.xz), tundra_at(wpos.xz))) * (rapids.w > 0.0 ? smoothstep(ice_start, ice_start + 1.0, UV.x * 18.0) : 1.0);
	if (frozen > 0.0) {
		float crack_n = texture(wave_b, wpos.xz * 0.07).r;
		float crack = 1.0 - smoothstep(0.0, 0.025, abs(crack_n - 0.5));
		float clear = smoothstep(0.55, 0.7, texture(wave_a, wpos.xz * 0.013).g);
		float dust = smoothstep(0.35, 0.75, texture(wave_a, wpos.xz * 0.05 + 0.3).r);
		vec3 ice = mix(vec3(0.55, 0.68, 0.76), vec3(0.2, 0.32, 0.4), clear);
		ice = mix(ice, vec3(0.88, 0.91, 0.94), dust * (1.0 - clear * 0.7));
		ice = mix(ice, vec3(0.92, 0.95, 0.97), crack * 0.6);
		ALBEDO = mix(ALBEDO, ice, frozen);
		EMISSION *= 1.0 - frozen;
		NORMAL = normalize(mix(NORMAL, base_normal, frozen * 0.85));
		ROUGHNESS = mix(ROUGHNESS, mix(0.55, 0.15, clear), frozen);
		SPECULAR = mix(SPECULAR, 0.5, frozen);
		ALPHA = mix(ALPHA, 1.0, frozen);
	}
}
