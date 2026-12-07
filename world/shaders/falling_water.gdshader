// Moving water on a ribbon (Waterfall): the creek over the plateau and the fall down the cliff. UV.y runs with the
// flow (0 at the source), UV.x across. Streaks scroll down at the water's speed; the sheet is torn into ropes of
// white water and thins at its edges; foam gathers where it hits the pool. Lit and backlit, a little emissive so
// the falls glow white in shade.
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform float speed = 1.5;
uniform float length_m = 12.0;       // ribbon length in metres (streak scale)
uniform float whiteness = 1.0;       // 0 calm creek … 1 free fall
uniform vec3 water_color : source_color = vec3(0.20, 0.38, 0.36);
uniform vec3 foam_color : source_color = vec3(0.92, 0.95, 0.97);
uniform float glow = 1.0;            // 0 underground: no light of its own in the dark
global uniform vec3 water_zenith;

void fragment() {
	vec2 uv = vec2(UV.x * 1.6, UV.y * length_m * 0.18 - TIME * speed * 0.18);
	float n = texture(noise_tex, uv * vec2(1.0, 0.35)).r;
	float n2 = texture(noise_tex, uv * vec2(3.0, 0.8) + vec2(0.37, -TIME * speed * 0.1)).r;
	float n3 = texture(noise_tex, uv * vec2(0.4, 1.4) + vec2(TIME * speed * 0.05, -TIME * speed * 0.22)).g;
	float streak = smoothstep(0.32, 0.78, n * 0.45 + n2 * 0.4 + n3 * 0.35);
	float edge = 1.0 - pow(abs(UV.x - 0.5) * 2.0, 3.0);
	float aeration = whiteness * smoothstep(0.02, 0.85, UV.y);
	float white = clamp(streak * (0.18 + aeration * 0.82) + aeration * 0.18, 0.0, 1.0);
	vec3 col = mix(mix(water_color, water_zenith * 0.85, 0.4 * glow), foam_color, white);
	ALBEDO = col;
	EMISSION = foam_color * white * 0.035 * glow;
	ROUGHNESS = mix(0.08, 0.5, white);
	SPECULAR = 0.6;
	BACKLIGHT = col * 0.5;
	ALPHA = clamp(edge * mix(0.55, 0.97, white), 0.0, 1.0);
}
