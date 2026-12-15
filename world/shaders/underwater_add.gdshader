shader_type spatial;
render_mode unshaded, blend_add, depth_test_disabled, depth_draw_never, cull_disabled, fog_disabled, shadows_disabled;
#include "res://world/shaders/underwater.gdshaderinc"

void vertex() {
	POSITION = vec4(VERTEX.xy, 1.0, 1.0);
}

void fragment() {
	vec3 dir;
	vec3 hit;
	vec4 w = water_path(SCREEN_UV, INV_PROJECTION_MATRIX, INV_VIEW_MATRIX, CAMERA_POSITION_WORLD, dir, hit);
	if (w.z < 0.5) {
		discard;
	}
	float eye = max(level - CAMERA_POSITION_WORLD.y, 0.0);
	// the water glows with the day above it: bright toward the surface, dim toward the bottom
	float up = dir.y * 0.5 + 0.5;
	vec3 day = exp(-absorb * eye * 0.6) * mix(0.35, 1.25, up * up) * light;
	float toward = pow(max(dot(dir, sun_dir), 0.0), 6.0);
	vec3 glow = scatter * day * (1.0 + sun_tint * toward * 1.1 * sun_k);
	vec3 col = glow * (1.0 - exp(-(absorb * 0.55 + 0.045) * w.x));
	if (sun_k > 0.02 && steps > 0.5) {
		float reach = min(w.x, 15.0);
		float n = steps;
		float jitter = fract(52.9829189 * fract(dot(FRAGCOORD.xy, vec2(0.06711056, 0.00583715))) + TIME * 7.13);
		vec2 slant = sun_dir.xz / max(sun_dir.y, 0.35) * 0.75;
		float rays = 0.0;
		for (float i = 0.0; i < n; i += 1.0) {
			float t = reach * (i + jitter) / n;
			vec3 p = CAMERA_POSITION_WORLD + dir * t;
			float deep = max(level - p.y, 0.0);
			vec2 q = p.xz + slant * deep;
			float a = textureLod(noise_tex, q * 0.11 + vec2(TIME * 0.012, 0.0), 0.0).r;
			float b = textureLod(noise_tex, q * 0.19 - vec2(0.0, TIME * 0.017), 0.0).r;
			rays += smoothstep(0.26, 0.42, a * b) * exp(-deep * 0.16 - t * 0.10);
		}
		col += scatter * sun_tint * rays / n * reach * 0.5 * sun_k * (0.45 + 1.8 * toward);
	}
	ALBEDO = col * smoothstep(0.0, 0.003, -w.w);
}
