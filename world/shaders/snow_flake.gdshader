// A flake: a soft mote with a faint six-point sparkle, always facing the eye.
shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never, shadows_disabled;

uniform float strength = 0.75;

varying float v_dist;

void vertex() {
	vec3 origin = MODEL_MATRIX[3].xyz;
	v_dist = length(origin - CAMERA_POSITION_WORLD);
	float sx = length(MODEL_MATRIX[0].xyz);
	float sy = length(MODEL_MATRIX[1].xyz);
	vec3 right = normalize(INV_VIEW_MATRIX[0].xyz) * sx;
	vec3 up = normalize(INV_VIEW_MATRIX[1].xyz) * sy;
	vec3 fwd = normalize(INV_VIEW_MATRIX[2].xyz) * sx;
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(vec4(right, 0.0), vec4(up, 0.0), vec4(fwd, 0.0), vec4(origin, 1.0));
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float d = length(p);
	float body = smoothstep(1.0, 0.15, d);
	float arm = pow(abs(sin(atan(p.y, p.x) * 3.0)), 12.0) * smoothstep(1.0, 0.35, d);
	float fade = smoothstep(0.06, 0.4, v_dist);
	ALBEDO = vec3(0.96, 0.97, 0.99);
	ALPHA = body * (0.78 + arm * 0.12) * strength * fade;
}
