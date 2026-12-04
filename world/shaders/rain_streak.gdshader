// A raindrop as a soft streak. The particle's Y axis is its fall, so wind slants the line.
shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never, shadows_disabled;

uniform float strength = 0.5;

varying float v_dist;

void vertex() {
	vec3 origin = MODEL_MATRIX[3].xyz;
	v_dist = length(origin - CAMERA_POSITION_WORLD);
	vec3 y = normalize(MODEL_MATRIX[1].xyz);
	vec3 to_cam = CAMERA_POSITION_WORLD - origin;
	vec3 x = cross(y, to_cam);
	float xl = length(x);
	x = xl > 0.0001 ? x / xl : normalize(INV_VIEW_MATRIX[0].xyz);
	vec3 z = normalize(cross(x, y));
	float sx = length(MODEL_MATRIX[0].xyz);
	float sy = length(MODEL_MATRIX[1].xyz);
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(vec4(x * sx, 0.0), vec4(y * sy, 0.0), vec4(z * sx, 0.0), vec4(origin, 1.0));
}

void fragment() {
	float along = UV.y;
	float across = smoothstep(0.0, 0.18, UV.x) * smoothstep(1.0, 0.82, UV.x);
	float head = smoothstep(0.0, 0.05, along) * smoothstep(0.34, 0.08, along);
	float tail = smoothstep(0.0, 0.03, along) * smoothstep(1.0, 0.12, along);
	// A streak a metre from the lens fills the view. Keep those faint; the rain you read sits a few metres out.
	float fade = smoothstep(1.4, 3.2, v_dist);
	ALBEDO = vec3(0.82, 0.87, 0.92);
	ALPHA = (head * 0.85 + tail * 0.55) * across * strength * fade;
}
