// The little spray where a drop hits the ground near the camera.
shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never, shadows_disabled;

void vertex() {
	vec3 origin = MODEL_MATRIX[3].xyz;
	float s = length(MODEL_MATRIX[0].xyz);
	vec3 right = normalize(INV_VIEW_MATRIX[0].xyz) * s;
	vec3 up = normalize(INV_VIEW_MATRIX[1].xyz) * s;
	vec3 fwd = normalize(INV_VIEW_MATRIX[2].xyz) * s;
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(vec4(right, 0.0), vec4(up, 0.0), vec4(fwd, 0.0), vec4(origin, 1.0));
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float d = length(p);
	ALBEDO = vec3(0.8, 0.86, 0.9);
	ALPHA = smoothstep(1.0, 0.15, d) * 0.55;
}
