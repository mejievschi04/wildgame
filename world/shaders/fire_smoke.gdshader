shader_type spatial;
// Smoke puff on a particle quad (FireFX). A soft, noise-eroded billow that turns slowly while it rises; lit by the
// scene (the sun by day, the fire's own light from below at night) and translucent to it. Soft against the
// ground and walls, faded out close to the camera so walking through a plume never fills the screen.
render_mode blend_mix, depth_draw_never, cull_disabled, shadows_disabled, diffuse_lambert_wrap, specular_disabled;

uniform sampler2D noise_tex : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
uniform vec3 smoke_color : source_color = vec3(0.32, 0.31, 0.3);
uniform vec3 steam_color : source_color = vec3(0.78, 0.78, 0.8);
uniform float soft_distance = 0.6;
uniform float near_fade = 1.2;       // fully gone this close to the camera (m)
instance uniform float density = 1.0;   // heavier from wet wood
instance uniform float steam = 0.0;     // rain on the fire: white steam mixed in

varying float v_age;
varying float v_seed;
varying float v_spin;

void vertex() {
	v_age = INSTANCE_CUSTOM.y;
	v_seed = fract(sin(float(INSTANCE_ID) * 78.233 + 1.7) * 43758.547);
	v_spin = INSTANCE_CUSTOM.x;
	// full billboard, keeping the particle's scale (the puffs grow as they rise)
	float s = length(MODEL_MATRIX[0].xyz);
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0] * s, INV_VIEW_MATRIX[1] * s, INV_VIEW_MATRIX[2] * s, MODEL_MATRIX[3]);
	MODELVIEW_NORMAL_MATRIX = mat3(MODELVIEW_MATRIX);
}

void fragment() {
	vec2 p = UV - 0.5;
	float c = cos(v_spin), s = sin(v_spin);
	p = mat2(vec2(c, -s), vec2(s, c)) * p;
	float r = length(p) * 2.0;
	float t = TIME * 0.05;
	float n = texture(noise_tex, p * 0.9 + vec2(v_seed * 5.0, v_seed * 3.0 - t)).r * 0.65
		+ texture(noise_tex, p * 2.1 + vec2(v_seed * 2.0 + t, v_seed * 7.0)).r * 0.35;
	// billow: a soft blob whose edge is eaten by the noise, thinner as it spreads with age
	float blob = 1.0 - smoothstep(0.25, 1.0, r + (0.55 - n) * 0.9);
	float life = smoothstep(0.0, 0.12, v_age) * (1.0 - smoothstep(0.45, 1.0, v_age));
	float a = blob * life * clamp(density, 0.0, 2.0) * (0.7 + 0.3 * n);
	// soft against geometry
	float scene_depth = texture(depth_tex, SCREEN_UV).r;
	vec4 ndc = vec4(SCREEN_UV * 2.0 - 1.0, scene_depth, 1.0);
	vec4 view_pos = INV_PROJECTION_MATRIX * ndc;
	view_pos.xyz /= view_pos.w;
	a *= clamp((VERTEX.z - view_pos.z) / soft_distance, 0.0, 1.0);
	a *= smoothstep(near_fade * 0.3, near_fade, -VERTEX.z);
	vec3 col = mix(smoke_color, steam_color, clamp(steam, 0.0, 1.0));
	ALBEDO = col * (0.85 + 0.3 * n);
	ALPHA = clamp(a, 0.0, 1.0) * 0.55;
	ROUGHNESS = 1.0;
	// (translucency is in light())
	// a rounded billow, lit on the side facing the light rather than flat like a card
	NORMAL = normalize(vec3(p.x * 1.3, -p.y * 1.3, 0.6));
}

// The fire lights only the foot of its plume: a puff that has risen (older) leaves the glow, and by day the column
// is sun- and sky-lit grey, not the salmon pink the orange omni light painted it from top to bottom.
void light() {
	float from_fire = LIGHT_IS_DIRECTIONAL ? 1.0 : 1.0 - smoothstep(0.04, 0.3, v_age);
	float wrap = clamp(dot(NORMAL, LIGHT) * 0.5 + 0.5, 0.0, 1.0);
	float through = clamp(dot(-NORMAL, LIGHT), 0.0, 1.0) * 0.45;  // light shining through the thin edge
	DIFFUSE_LIGHT += (wrap + through) * ATTENUATION * LIGHT_COLOR * from_fire / PI;
}
