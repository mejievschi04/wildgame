// Used only by shadow proxies. A single perforated hull keeps sunlight between
// branches without drawing each leaf into all four shadow cascades.
shader_type spatial;
render_mode unshaded, cull_back;
global uniform sampler2D cloud_noise : filter_linear_mipmap, repeat_enable;
global uniform vec2 wind_direction;
global uniform float wind_strength;
varying vec3 branch_pos;

void vertex() {
	branch_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 uv = branch_pos.xz + branch_pos.y * vec2(0.45, 0.29);
	uv -= wind_direction * sin(TIME * 1.4 + uv.x * 0.85) * wind_strength * 0.11;
	float groups = texture(cloud_noise, uv * 0.11).r;
	float leaves = texture(cloud_noise, uv * 0.48).r;
	if (mix(groups, leaves, 0.38) < 0.43) {
		discard;
	}
}
