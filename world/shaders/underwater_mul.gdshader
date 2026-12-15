shader_type spatial;
render_mode unshaded, blend_mul, depth_test_disabled, depth_draw_never, cull_disabled, fog_disabled, shadows_disabled;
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
	vec3 k = exp(-absorb * w.x);
	if (w.y < 0.5) {
		float deep = max(level - hit.y, 0.0);
		k *= exp(-absorb * deep * 0.55) * mix(0.55, 1.0, light);
		float near = exp(-w.x * 0.09) * smoothstep(0.0, 0.35, deep) * exp(-deep * 0.14);
		if (near > 0.02 && sun_k > 0.02) {
			vec2 p = hit.xz + sun_dir.xz / max(sun_dir.y, 0.3) * deep * 0.75;
			k *= 1.0 + caustic(p) * sun_tint * sun_k * near * 6.5 - 0.3 * near * sun_k;
		}
	}
	// the meniscus: a dark lip where the surface cuts the lens
	k *= mix(0.35, 1.0, smoothstep(0.0, 0.0022, -w.w));
	ALBEDO = k;
}
