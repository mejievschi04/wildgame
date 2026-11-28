shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled;

uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform vec3 ash_light : source_color = vec3(1.0);

void vertex() {
	// Face the camera while preserving each puff's growth and rotation.
	float angle = INSTANCE_CUSTOM.x;
	vec2 rot = vec2(cos(angle), sin(angle));
	vec3 pos = (MODELVIEW_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	vec2 corner = mat2(vec2(rot.x, rot.y), vec2(-rot.y, rot.x)) * VERTEX.xy;
	pos.xy += corner * length(MODEL_MATRIX[0].xyz);
	POSITION = PROJECTION_MATRIX * vec4(pos, 1.0);
}

void fragment() {
	vec2 q = UV * 2.0 - 1.0;
	float curl = texture(noise_tex, UV * 0.82 + vec2(0.0, TIME * 0.011)).r;
	float detail = texture(noise_tex, UV * 2.1 + vec2(curl * 0.21, -TIME * 0.009)).r;
	float density = 1.0 - smoothstep(0.22, 0.92, length(q) + (curl - 0.5) * 0.8);
	ALBEDO = COLOR.rgb * ash_light * (0.65 + 0.65 * detail);
	ALPHA = COLOR.a * density * (0.55 + 0.42 * detail);
}
