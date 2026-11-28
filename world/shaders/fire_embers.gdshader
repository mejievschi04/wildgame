shader_type spatial;
// Glowing coals and charred wood (FireFX). Black-grey char with cracks of live heat that breathe slowly: where
// `heat` is high the cracks run orange to yellow, as it falls they shrink to a dull red and go out.
// Used on the ember bed and, with `log_mode`, on the logs (bark near the ends, char and glow toward the heart).
render_mode cull_back;

uniform sampler2D noise_tex : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D bark_tex : source_color, hint_default_white, filter_linear_mipmap, repeat_enable;
uniform float log_mode = 0.0;
uniform float crack_scale = 6.0;
instance uniform float heat = 1.0;       // 0 cold .. 1 burning
instance uniform float charred = 1.0;    // 0 fresh wood .. 1 all char (logs)
instance uniform float wet = 0.0;

varying vec3 v_obj;

void vertex() {
	v_obj = VERTEX;
}

void fragment() {
	vec3 p = v_obj * crack_scale;
	// triplanar-ish noise on the object's own coordinates: the pattern stays on the coal as it is
	float n = texture(noise_tex, p.xz * 0.35).r * 0.5 + texture(noise_tex, p.xy * 0.35 + 0.37).r * 0.3
		+ texture(noise_tex, p.yz * 0.35 + 0.71).r * 0.2;
	float pulse = texture(noise_tex, p.xz * 0.12 + vec2(TIME * 0.035, TIME * 0.021)).r;
	// how much of this point is char: the logs keep their bark toward their (outer) ends
	float char_amt = charred;
	if (log_mode > 0.5) {
		float along = abs(v_obj.y);                         // log cylinders run along their own Y
		char_amt = clamp(charred * 1.4 - along * 2.2 + (n - 0.5) * 0.5, 0.0, 1.0);
	}
	vec3 bark = texture(bark_tex, UV * vec2(1.0, 3.0)).rgb;
	vec3 char_col = mix(vec3(0.035, 0.03, 0.028), vec3(0.16, 0.15, 0.14), smoothstep(0.55, 0.85, n));  // ash-grey ridges
	ALBEDO = mix(bark, char_col, char_amt);
	ROUGHNESS = mix(0.85, 0.95, char_amt);
	// live cracks: the valleys of the noise, wider and hotter the more heat there is
	float h = clamp(heat * (1.0 - wet * 0.6), 0.0, 1.2);
	float crack = 1.0 - smoothstep(0.0, 0.025 + 0.06 * h, abs(n - 0.48));
	float glow = crack * h * (0.55 + 0.9 * pulse) * char_amt;
	glow += h * h * 0.05 * char_amt * pulse;                // a dull red gleam over the whole coal
	vec3 hot = mix(vec3(0.7, 0.07, 0.01), vec3(1.0, 0.42, 0.06), smoothstep(0.25, 0.8, glow));
	hot = mix(hot, vec3(1.0, 0.78, 0.35), smoothstep(0.85, 1.3, glow));
	EMISSION = hot * glow * 3.2;
}
