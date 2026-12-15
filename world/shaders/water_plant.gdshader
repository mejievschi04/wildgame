// River weed on the bed (world/underwater.gd). COLOR.r tone, COLOR.g height along the blade.
shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

varying float v_t;
varying float v_tone;

void vertex() {
	v_t = UV.y;
	v_tone = COLOR.r;
	vec3 w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float k = UV.y * UV.y;
	float a = TIME * 0.9 + w.x * 0.45 + w.z * 0.6;
	vec3 push = vec3(sin(a) * 0.16 + sin(a * 0.43 + 1.7) * 0.2, 0.0, cos(a * 0.8) * 0.13 + 0.22) * k;
	VERTEX += (inverse(MODEL_MATRIX) * vec4(push, 0.0)).xyz;
	// melts into the bed at the edge of the planted ring
	float d = distance(w.xz, CAMERA_POSITION_WORLD.xz);
	VERTEX.y *= 1.0 - smoothstep(19.0, 26.0, d);
}

void fragment() {
	vec3 low = vec3(0.028, 0.045, 0.012);
	vec3 tip = vec3(0.12, 0.19, 0.045);
	ALBEDO = mix(low, tip, v_t) * v_tone;
	BACKLIGHT = ALBEDO * 0.9;
	ROUGHNESS = 0.55;
	SPECULAR = 0.3;
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}
}
