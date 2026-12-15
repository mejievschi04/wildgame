// The water the eye is in, drawn over the finished frame by two full-screen quads (world/underwater.gd): one multiplies
// (what the water swallows, red first, and the caustics on the bed), one adds (the light it scatters, the sun's shafts).
// Blending, not a screen copy, so the surface, the fish and the plants are all seen through the same water.
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform float level = 0.0;                         // height of the surface over the eye
uniform vec3 absorb = vec3(0.30, 0.095, 0.105);    // per metre
uniform vec3 scatter : source_color = vec3(0.10, 0.30, 0.29);
uniform float light = 1.0;                         // how much day comes through the surface
uniform vec3 sun_dir = vec3(0.3, 0.8, 0.2);
uniform vec3 sun_tint = vec3(1.0);
uniform float sun_k = 1.0;                         // direct sun: none at night, under cloud or in a cave
uniform float steps = 8.0;

float ripple(vec2 p) {
	return (sin(p.x * 9.0 + TIME * 2.1) + sin(p.y * 7.0 - TIME * 1.7 + p.x * 3.0)) * 0.0006;
}

// Bright, thin, crossing lines: where the waves focus the sun.
float caustic(vec2 p) {
	vec2 q = mod(p * 1.15, 6.2831853) - 250.0;
	vec2 i = q;
	float c = 1.0;
	for (int n = 0; n < 3; n++) {
		float t = TIME * 0.55 * (1.0 - 3.5 / float(n + 1));
		i = q + vec2(cos(t - i.x) + sin(t + i.y), sin(t - i.y) + cos(t + i.x));
		c += 1.0 / length(vec2(q.x / (sin(i.x + t) / 0.005), q.y / (cos(i.y + t) / 0.005)));
	}
	c = 1.17 - pow(c / 3.0, 1.4);
	return clamp(pow(abs(c), 8.0), 0.0, 2.5);
}

// x: metres of water on this pixel's ray · y: 1 = the ray ends at the surface · z: 1 = this pixel's lens is under water
// · w: lens height over the water line
vec4 water_path(vec2 uv, mat4 inv_proj, mat4 inv_view, vec3 cam, out vec3 dir, out vec3 hit) {
	float raw = texture(depth_tex, uv).r;
	vec4 v = inv_proj * vec4(uv * 2.0 - 1.0, max(raw, 0.00001), 1.0);
	v.xyz /= v.w;
	float dist = min(length(v.xyz), 400.0);
	dir = normalize(mat3(inv_view) * v.xyz);
	// the water line runs where the surface is cut by the near plane
	vec4 glass = inv_proj * vec4(uv * 2.0 - 1.0, 1.0, 1.0);
	vec3 lens = cam + mat3(inv_view) * (glass.xyz / glass.w);
	float over = lens.y - level - ripple(lens.xz);
	float from = 0.0;
	float to = dist;
	float top = 0.0;
	if (cam.y > level) {
		from = dir.y < -0.0001 ? (cam.y - level) / -dir.y : dist;
	} else if (dir.y > 0.0001) {
		float up = (level - cam.y) / dir.y;
		if (up < dist) {
			to = up;
			top = 1.0;
		}
	}
	hit = cam + dir * to;
	return vec4(max(to - from, 0.0), top, over < 0.0 ? 1.0 : 0.0, over);
}
