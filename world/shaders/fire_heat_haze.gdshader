shader_type spatial;
// Heat shimmer above a fire (FireFX, nearest LOD only): the scene behind is offset by rising noise, strongest
// just above the flames and fading out at the edges of the quad. Invisible itself.
render_mode blend_mix, unshaded, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform sampler2D noise_tex : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform float strength = 0.006;
instance uniform float intensity = 1.0;

void vertex() {
	// upright billboard
	vec3 cam_fwd = INV_VIEW_MATRIX[2].xyz;
	vec3 up = vec3(0.0, 1.0, 0.0);
	vec3 right = normalize(cross(up, cam_fwd));
	float sx = length(MODEL_MATRIX[0].xyz);
	float sy = length(MODEL_MATRIX[1].xyz);
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(vec4(right * sx, 0.0), vec4(up * sy, 0.0), vec4(cross(right, up), 0.0), MODEL_MATRIX[3]);
}

void fragment() {
	vec2 uv = UV;
	float edge = smoothstep(0.0, 0.3, uv.x) * smoothstep(1.0, 0.7, uv.x) * smoothstep(0.0, 0.25, 1.0 - uv.y) * smoothstep(1.0, 0.55, 1.0 - uv.y);
	vec2 n = vec2(texture(noise_tex, uv * vec2(2.0, 1.2) + vec2(0.0, TIME * 0.9)).r,
		texture(noise_tex, uv * vec2(1.7, 1.0) + vec2(0.37, TIME * 1.15)).r) - 0.5;
	// weaker with distance so a far fire does not ripple the hills behind it
	float dist_k = clamp(2.5 / max(-VERTEX.z, 0.5), 0.0, 1.0);
	vec2 off = n * strength * edge * clamp(intensity, 0.0, 1.5) * dist_k;
	ALBEDO = textureLod(screen_tex, SCREEN_UV + off, 0.0).rgb;
	ALPHA = edge * 0.999;
}
