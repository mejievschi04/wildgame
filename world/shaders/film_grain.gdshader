// Optional film grain (Settings video.grain): fine luminance noise over the 3D view, under the HUD.
// Strongest in the mid-tones, as with film; it changes every frame so it never reads as a dirty screen.
shader_type canvas_item;
render_mode blend_mix, unshaded;

uniform sampler2D screen_tex : hint_screen_texture, filter_nearest;
uniform float amount = 0.035;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

void fragment() {
	vec3 c = texture(screen_tex, SCREEN_UV).rgb;
	float l = dot(c, vec3(0.299, 0.587, 0.114));
	float n = hash(floor(FRAGCOORD.xy) + fract(TIME * 7.13) * 91.7) - 0.5;
	float mid = 1.0 - abs(l * 2.0 - 1.0);
	COLOR = vec4(c + n * amount * (0.35 + 0.65 * mid), 1.0);
}
