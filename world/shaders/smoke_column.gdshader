shader_type spatial;
// A far column of smoke on one upright sheet that turns to the eye (world/smoke_sign.gd). UV.y 1 is the fire.
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

uniform vec3 smoke : source_color = vec3(0.2, 0.19, 0.19);
uniform float strength : hint_range(0.0, 1.0) = 1.0;
uniform sampler2D noise : filter_linear_mipmap, repeat_enable;

void vertex() {
	vec3 at = MODEL_MATRIX[3].xyz;
	vec3 to = CAMERA_POSITION_WORLD - at;
	vec3 f = normalize(vec3(to.x, 0.0, to.z) + vec3(0.0001, 0.0, 0.0));
	vec3 r = vec3(f.z, 0.0, -f.x);
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(vec4(r, 0.0), vec4(0.0, 1.0, 0.0, 0.0), vec4(f, 0.0), vec4(at, 1.0));
}

void fragment() {
	float h = 1.0 - UV.y;
	float t = TIME * 0.018;
	float sway = (texture(noise, vec2(0.31, h * 0.35 - t * 0.8)).r - 0.5) * 0.34 * h + h * h * 0.16;
	float x = (UV.x - 0.5) - sway;
	float wide = mix(0.008, 0.17, pow(h, 0.7));
	float puff = texture(noise, vec2(x * 1.3, h * 1.5 - t * 2.2)).r * 0.65 + texture(noise, vec2(x * 3.6 + 0.4, h * 4.0 - t * 5.0)).r * 0.35;
	float body = 1.0 - smoothstep(0.25, 1.0, abs(x) / wide + (0.5 - puff) * 1.5);
	float fade = smoothstep(0.0, 0.01, h) * (1.0 - smoothstep(0.6, 0.98, h));
	ALBEDO = smoke * mix(0.75, 1.35, puff);
	ALPHA = clamp(body * fade * mix(0.95, 0.75, h), 0.0, 1.0) * strength;
}
