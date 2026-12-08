// A shaft of daylight down a chimney in the rock: a soft cone, brightest along its core, fading out at the edges
// (seen side-on), toward its foot and when looked straight along. Dust drifts in it. No volumetric fog needed.
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

uniform sampler2D noise_tex : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
uniform vec3 color = vec3(1.0, 0.95, 0.85);
uniform float intensity = 0.0;   // CaveLighting: daylight down the shaft (0 at night)
uniform float top_y = 0.0;
uniform float bottom_y = 0.0;

varying vec3 wpos;
varying vec3 wnrm;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 v = normalize(CAMERA_POSITION_WORLD - wpos);
	float side = abs(dot(normalize(wnrm), v));          // 1 at the core of the cone, 0 at its silhouette
	float core = smoothstep(0.15, 1.0, side);
	core *= core;  // a soft edge, not the rim of a cone
	float along = clamp((wpos.y - bottom_y) / max(top_y - bottom_y, 0.01), 0.0, 1.0);
	float fade = smoothstep(0.0, 0.25, along) * mix(0.55, 1.0, along) * (1.0 - smoothstep(0.8, 1.0, along));
	float dust = texture(noise_tex, vec2(wpos.x * 0.35 + wpos.z * 0.2, wpos.y * 0.08 - TIME * 0.015)).r;
	dust = mix(0.7, 1.25, dust);
	// soft where it meets the rock and the floor
	float depth_raw = texture(depth_tex, SCREEN_UV).r;
	vec4 ndc = vec4(SCREEN_UV * 2.0 - 1.0, depth_raw, 1.0);
	vec4 vw = INV_PROJECTION_MATRIX * ndc;
	vw.xyz /= vw.w;
	float soft = clamp((VERTEX.z - vw.z) / 1.5, 0.0, 1.0);
	float near = smoothstep(0.5, 3.0, length(VERTEX));
	// unshaded: what is written to ALBEDO is what is added to the screen (EMISSION is not used without lighting)
	ALBEDO = color * intensity * core * fade * dust * soft * near * 0.06;
}
