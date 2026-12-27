// Far trees (FarForest): two crossed cards textured with an unlit capture of the tree model. Lit as a soft
// volume (normals bent out from the trunk axis), hidden closer than far_begin where the real trees stand.
shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;
#include "res://world/shaders/biome.gdshaderinc"

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_disable;
uniform float far_begin = 165.0;
uniform float height = 16.0;
uniform vec3 backlight_color : source_color = vec3(0.25, 0.3, 0.12);
global uniform vec3 canopy_transmit;

varying float v_y;
varying vec3 v_tone;
varying float v_snow;
varying float v_transition;

global uniform float wind_strength;
global uniform vec2 wind_direction;

void vertex() {
	v_y = clamp(VERTEX.y / height, 0.0, 1.0);
	// Preserve crown variation when crossing from real trees to distant cards.
	vec2 root = MODEL_MATRIX[3].xz;
	float seed = fract(sin(dot(root, vec2(12.9898, 78.233))) * 43758.5453);
	// Neighbouring trees share a dominant hue, with smaller variation per crown.
	float stand = 0.5 + 0.26 * sin(dot(root, vec2(0.028, 0.016))) + 0.24 * sin(dot(root, vec2(-0.017, 0.041)));
	v_tone = mix(vec3(0.68, 0.85, 0.99), vec3(1.18, 1.10, 0.78), mix(stand, seed, 0.36));
	v_tone *= 0.93 + 0.15 * seed;
	vec3 at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_snow = max(max(taiga_at(at.xz), tundra_at(at.xz)), smoothstep(230.0, 300.0, at.y));
	// bent a little skyward, so the sky's fill reaches the far side too (rows of black cards from a ridge)
	NORMAL = normalize(vec3(VERTEX.x, (VERTEX.y - height * 0.55) * 0.3 + height * 0.12, VERTEX.z) + NORMAL * 0.3);
	float start = far_begin - 13.0 + 9.0 * seed;
	v_transition = smoothstep(start, start + 19.0, distance(root, INV_VIEW_MATRIX[3].xz));
	if (v_transition <= 0.0) {
		VERTEX = vec3(0.0);
	} else {
		float bend = v_y * v_y;
		float along = dot(MODEL_MATRIX[3].xz, wind_direction);
		float gust = sin(TIME * 0.33 - along * 0.045);
		// Instance yaw varies. Transform the same world wind into each card's local frame.
		vec3 wind = vec3(wind_direction.x, 0.0, wind_direction.y);
		vec2 local_wind = vec2(dot(normalize(MODEL_MATRIX[0].xyz), wind), dot(normalize(MODEL_MATRIX[2].xyz), wind));
		VERTEX.xz += local_wind * gust * wind_strength * 0.22 * bend;
	}
}

void fragment() {
	vec4 c = texture(albedo_tex, UV);
	// dark at the foot, lit on the crown, so a distant stand reads as a mass rather than a row of flat cards
	ALBEDO = c.rgb * v_tone * mix(0.49, 1.04, smoothstep(0.12, 0.72, v_y));
	ALBEDO = mix(ALBEDO * vec3(0.72, 0.86, 0.98), ALBEDO, smoothstep(0.2, 0.65, v_y));
	// dark needles below, a white load on the top of the crown
	float snow = v_snow * smoothstep(0.32, 0.8, v_y);
	ALBEDO = mix(ALBEDO, vec3(0.62, 0.665, 0.72) * (0.7 + 0.3 * v_y), snow * 0.88);
	// Thin the canopy along its natural alpha edges as the near trees take over.
	ALPHA = c.a;
	float cutoff = mix(0.47, 0.32, smoothstep(150.0, 760.0, length(VERTEX)));
	ALPHA_SCISSOR_THRESHOLD = mix(0.99, cutoff, v_transition);
	ROUGHNESS = 0.85;
	SPECULAR = 0.08;
	BACKLIGHT = ALBEDO * (backlight_color + vec3(0.25)) * canopy_transmit * 3.6 * (1.0 - 0.95 * v_snow * smoothstep(0.1, 0.6, v_y));  // the leaf's own colour, as up close; none through a load of snow
}
