// The air between the eye and the land, in one full-screen pass (AtmosphereFX):
//  · shafts: the sky seen past the crowns, smeared away from the sun. Works on every preset, unlike the froxel fog.
//  · low mist: an exponential layer lying on the lowest ground around the camera, in slow drifting banks.
// Premultiplied: ALBEDO is what the air adds, ALPHA is how much of the land it hides.
shader_type spatial;
render_mode unshaded, blend_premul_alpha, depth_test_disabled, depth_draw_never, cull_disabled, fog_disabled, shadows_disabled;

uniform sampler2D depth_tex : hint_depth_texture, repeat_disable, filter_nearest;
global uniform sampler2D cloud_noise : filter_linear_mipmap, repeat_enable;
uniform vec3 sun_dir = vec3(0.0, 1.0, 0.0);  // toward the sun, world space
uniform vec3 ray_color : source_color = vec3(1.0, 0.85, 0.6);
uniform float ray_strength = 0.0;
uniform vec3 mist_color : source_color = vec3(0.7, 0.76, 0.82);
uniform float mist_density = 0.0;  // per metre at mist_base
uniform float mist_base = 0.0;     // world height the layer lies on
uniform float mist_height = 5.0;   // metres over which it thins to a third
uniform vec2 drift = vec2(0.0);

const int STEPS = 12;

varying flat vec3 v_sun;  // xy = the sun on the screen, z = how squarely it is faced (0 = behind the eye)

void vertex() {
	POSITION = vec4(VERTEX.xy, 1.0, 1.0);
	vec3 s = (VIEW_MATRIX * vec4(sun_dir, 0.0)).xyz;
	vec4 clip = PROJECTION_MATRIX * vec4(s, 1.0);
	v_sun = vec3(clip.xy / max(clip.w, 0.05) * 0.5 + 0.5, smoothstep(0.1, 0.5, -s.z));
}

void fragment() {
	float raw = textureLod(depth_tex, SCREEN_UV, 0.0).r;
	bool open_sky = raw < 1e-6;
	vec4 v = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, max(raw, 1e-6), 1.0);
	vec3 view = v.xyz / v.w;
	float dist = open_sky ? 700.0 : min(length(view), 700.0);
	vec3 dir = normalize((INV_VIEW_MATRIX * vec4(view, 0.0)).xyz);
	float toward = max(dot(dir, sun_dir), 0.0);
	vec3 add = vec3(0.0);
	float hide = 0.0;

	if (mist_density > 0.00005) {
		float h0 = max(CAMERA_POSITION_WORLD.y - mist_base, 0.0) / mist_height;
		float dy = max(dir.y * dist / mist_height, -h0 - 0.5);
		float column = exp(-h0) * (abs(dy) < 0.01 ? 1.0 : (1.0 - exp(-dy)) / dy);
		vec2 at = CAMERA_POSITION_WORLD.xz + dir.xz * min(dist, 160.0);
		float bank = textureLod(cloud_noise, at * 0.0016 + drift, 0.0).r;
		float thick = mist_density * mix(0.35, 1.65, smoothstep(0.32, 0.68, bank));
		hide = 1.0 - exp(-thick * column * max(dist - 9.0, 0.0));
		hide = min(hide, 0.86);
		add = mix(mist_color, ray_color, pow(toward, 6.0) * 0.45 * smoothstep(0.0, 0.1, ray_strength)) * hide;  // no sun under the horizon
	}

	if (ray_strength > 0.001 && v_sun.z > 0.0) {
		float jitter = fract(52.9829189 * fract(dot(FRAGCOORD.xy, vec2(0.06711056, 0.00583715))) + TIME * 7.13);
		vec2 leg = (v_sun.xy - SCREEN_UV) * 0.85 / float(STEPS);
		float lit = 0.0;
		float total = 0.0;
		for (int i = 0; i < STEPS; i++) {
			float t = float(i) + jitter;
			vec2 p = clamp(SCREEN_UV + leg * t, vec2(0.002), vec2(0.998));
			float w = 1.0 - 0.6 * t / float(STEPS);
			lit += step(textureLod(depth_tex, p, 0.0).r, 1e-6) * w;
			total += w;
		}
		lit /= total;
		float air = open_sky ? 0.3 : 1.0 - exp(-dist / 38.0);  // the trunk at arm's length has no air in front of it
		add += ray_color * ray_strength * lit * lit * air * pow(toward, 5.0) * v_sun.z;
	}
	ALBEDO = add;
	ALPHA = hide;
}
