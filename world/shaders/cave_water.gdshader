// Still and flowing water under the hill (tools/gen_cave.py water.bin). COLOR: rg flow direction (0.5 = none),
// b speed, a depth / 4 m. Dark, clear water: the floor shows through the shallows (refraction of the screen), the
// deep goes black-green; ripples run with the flow; the torch and the shaft of daylight glint on it. It gets no sky
// light of its own (the reflections of the sky would glow in the dark).
shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx, depth_draw_always;

uniform sampler2D noise_tex : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
uniform vec3 deep_color = vec3(0.0);  // deep water shows nothing of its own: in the dark it is black, by a light it glints
uniform vec3 shallow_tint = vec3(0.55, 0.68, 0.62);
uniform float sky_light = 0.0;     // CaveDressing: daylight on this water (under the chimney)
uniform vec4 falls[2];             // xz of a fall's foot, radius, strength: foam and broken water

varying vec3 wpos;
varying vec4 wflow;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wflow = COLOR;
}

vec2 ripple(vec2 uv) {
	float e = 0.02;
	float a = texture(noise_tex, uv).r;
	float b = texture(noise_tex, uv + vec2(e, 0.0)).r;
	float c = texture(noise_tex, uv + vec2(0.0, e)).r;
	return vec2(a - b, a - c) / e;
}

void fragment() {
	vec2 dir = wflow.rg * 2.0 - 1.0;
	float speed = wflow.b;
	vec2 flow = dir * speed;
	float t = TIME;
	// two ripple layers sliding with the current (half a period apart, crossfaded: no visible reset)
	float ph0 = fract(t * 0.25);
	float ph1 = fract(t * 0.25 + 0.5);
	vec2 base = wpos.xz * 0.18;
	vec2 r0 = ripple(base - flow * ph0 * 2.0) * 0.5 + ripple(base * 2.7 + vec2(t * 0.013, -t * 0.011)) * 0.25;
	vec2 r1 = ripple(base - flow * ph1 * 2.0 + 0.37) * 0.5 + ripple(base * 2.7 - vec2(t * 0.011, t * 0.017)) * 0.25;
	float k = abs(ph0 * 2.0 - 1.0);
	vec2 rp = mix(r0, r1, k) * (0.25 + speed * 0.9);
	// broken water at the foot of a fall
	float foam = 0.0;
	for (int i = 0; i < 2; i++) {
		if (falls[i].z > 0.0) {
			float d = distance(wpos.xz, falls[i].xy);
			float f = (1.0 - smoothstep(0.0, falls[i].z, d)) * falls[i].w;
			rp += ripple(wpos.xz * 0.9 + vec2(t * 0.7, t * 0.5)) * f * 1.6;
			foam = max(foam, f * smoothstep(0.45, 0.7, texture(noise_tex, wpos.xz * 0.5 + vec2(t * 0.3, -t * 0.2)).r + f * 0.3));
		}
	}
	vec3 nw = normalize(vec3(-rp.x * 0.08, 1.0, -rp.y * 0.08));
	NORMAL = normalize((VIEW_MATRIX * vec4(nw, 0.0)).xyz);
	// depth of water along the view ray: how much of the floor shows through
	float depth_raw = texture(depth_tex, SCREEN_UV).r;
	vec4 ndc = vec4(SCREEN_UV * 2.0 - 1.0, depth_raw, 1.0);
	vec4 view = INV_PROJECTION_MATRIX * ndc;
	view.xyz /= view.w;
	float thickness = max(-view.z - (-VERTEX.z), 0.0);
	float clarity = exp(-thickness * 0.55);
	vec2 refr_uv = SCREEN_UV + rp * 0.012 * clamp(thickness, 0.0, 1.0);
	vec3 below = textureLod(screen_tex, refr_uv, 0.0).rgb;
	vec3 col = mix(deep_color, below * shallow_tint, clarity);
	ALBEDO = mix(vec3(0.0), vec3(0.75), foam * 0.6);
	EMISSION = col + vec3(0.7, 0.75, 0.75) * foam * 0.05 * sky_light;
	ROUGHNESS = mix(0.04, 0.35, foam);
	SPECULAR = 0.55;
	METALLIC = 0.0;
	ALPHA = 1.0;  // drawn after the rock, so the screen behind it is there to refract
	AO = 0.0;  // no sky in here
	AO_LIGHT_AFFECT = 0.0;
}
