// WILDBOUND sky: colour gradient from DayNight, the sun's disc and halo, and a layer of drifting fractal clouds
// (cover from the weather) lit from the sun's side — bright silver edges toward it, grey-blue undersides,
// warm at sunrise/sunset. Distant clouds flatten and fade into the horizon haze.
shader_type sky;
render_mode use_debanding;

uniform vec3 top_color : source_color = vec3(0.2, 0.42, 0.78);
uniform vec3 mid_color : source_color = vec3(0.40, 0.58, 0.82);  // the band of air above the horizon
uniform vec3 horizon_color : source_color = vec3(0.64, 0.75, 0.87);
uniform vec3 horizon_away : source_color = vec3(0.64, 0.75, 0.87);  // the same two, on the side away from the sun
uniform vec3 mid_away : source_color = vec3(0.40, 0.58, 0.82);
uniform float sun_warmth = 0.0;  // 0 a cool noon … 1 the low sun (horizon and halo warm; the zenith stays blue)
uniform vec3 ground_horizon : source_color = vec3(0.5, 0.55, 0.6);
uniform vec3 ground_bottom : source_color = vec3(0.2, 0.22, 0.17);
uniform float energy = 1.0;
uniform float cloud_cover = 0.3;
uniform vec3 cloud_lit : source_color = vec3(1.0, 0.98, 0.94);
uniform vec3 cloud_shade : source_color = vec3(0.52, 0.58, 0.68);
uniform vec2 cloud_offset = vec2(0.0);
uniform vec2 cloud_origin = vec2(0.0);
uniform sampler2D cloud_noise : filter_linear_mipmap, repeat_enable;
uniform float day = 1.0;  // 0 night … 1 day (clouds go dark at night)
uniform float overcast = 0.0;  // 0 broken cloud … 1 a closed grey deck (rain weather): no sun, no blue
uniform vec3 moon_dir = vec3(0.0, 1.0, 0.0);
uniform vec3 moon_color : source_color = vec3(0.78, 0.84, 0.96);
uniform float moon_glow = 0.0;  // 0 by day, up to 1 under a clear full moon
uniform float milky = 0.0;      // the Milky Way, only on a clear night

float fbm(vec2 p) {
	float v = texture(cloud_noise, p).r * 0.55;
	v += texture(cloud_noise, p * 2.13 + vec2(0.17, 0.41)).r * 0.28;
	v += texture(cloud_noise, p * 4.7 + vec2(0.63, 0.29)).r * 0.17;
	return v;
}

void sky() {
	vec3 d = EYEDIR;
	float y = d.y;
	vec3 col;
	float side = smoothstep(-0.35, 0.95, dot(normalize(d.xz + vec2(1e-5)), normalize(LIGHT0_DIRECTION.xz + vec2(1e-5))));
	vec3 rim_col = mix(horizon_away, horizon_color, side);
	if (y >= 0.0) {
		// a luminous band above the horizon, then the deep zenith: air, not a two-colour ramp
		float low = smoothstep(0.0, 0.16, y);
		float high = smoothstep(0.1, 0.82, y);
		col = mix(rim_col, mix(mid_away, mid_color, side), low);
		col = mix(col, top_color, high);
	} else {
		col = mix(ground_horizon, ground_bottom, clamp(-y * 6.0, 0.0, 1.0));
	}
	// sun: a wide soft halo (the air near it), a tighter one, and the disc
	float sd = dot(d, LIGHT0_DIRECTION);
	vec3 sun = LIGHT0_COLOR * LIGHT0_ENERGY;
	// The sun's disc and halo only where the eye sees the sky: in the radiance/ambient cubemap they would be
	// blurred over every rough surface as a grey sheen (the DirectionalLight already lights and highlights them).
	if (LIGHT0_ENABLED && !AT_CUBEMAP_PASS) {
		float halo = pow(max(sd, 0.0), 3.0) * 0.03 * (0.4 + sun_warmth) + pow(max(sd, 0.0), 8.0) * 0.14 + pow(max(sd, 0.0), 64.0) * 0.26;
		col += sun * halo * day * (1.0 - overcast * 0.85);
		float disc = smoothstep(cos(radians(1.55)), cos(radians(0.85)), sd);
		col += sun * disc * 7.0 * step(0.0, y) * (1.0 - overcast);
		// Added light near the sun, low in the sky. Multiplying the blue by orange turned the zenith mauve.
		vec3 mie = mix(vec3(1.0, 0.78, 0.5), vec3(1.0, 0.45, 0.16), sun_warmth);
		float band = pow(clamp(1.0 - y, 0.0, 1.0), 4.0) * pow(max(sd, 0.0), 1.4);
		col += mie * band * sun_warmth * day * 0.22 * (1.0 - overcast);
	}
	// Moon: a short silver wash (it also fills the ambient sky) and a tight aureole only for the eye.
	float md = dot(d, normalize(moon_dir));
	col += moon_color * moon_glow * pow(max(md, 0.0), 12.0) * 0.045 * step(0.0, y + 0.02);
	if (!AT_CUBEMAP_PASS) {
		col += moon_color * moon_glow * pow(max(md, 0.0), 64.0) * 0.4 * step(0.0, y);
	}
	// Milky Way: a faint tilted band, dusty, gone in cloud and in a bright moon.
	if (milky > 0.001 && y > 0.0 && !AT_CUBEMAP_PASS) {
		vec3 axis = normalize(vec3(0.42, 0.48, 0.77));
		float latitude = dot(d, axis) * 6.5;
		float band = exp(-latitude * latitude);
		float dust = fbm(d.xy * 0.85 + d.zx * 0.35);
		col += vec3(0.11, 0.13, 0.20) * band * (0.35 + dust) * milky * smoothstep(0.0, 0.2, y);
	}
	// clouds on a plane overhead
	if (y > 0.0) {
		vec2 projected = d.xz / max(0.075, y);
		vec2 uv = projected * 0.055 + cloud_offset + cloud_origin;
		// Thin, wind-sheared high cloud seen through breaks in the lower deck.
		vec2 high_uv = projected * vec2(0.038, 0.13) + cloud_offset * 0.48 + cloud_origin * 0.27;
		high_uv.y += sin(high_uv.x * 17.0) * 0.028;
		float veil = smoothstep(0.54, 0.76, texture(cloud_noise, high_uv).r);
		float clear = day * (1.0 - overcast) * smoothstep(0.075, 0.24, y);
		col = mix(col, cloud_lit * mix(vec3(0.87, 0.94, 1.0), LIGHT0_COLOR, sun_warmth), veil * clear * 0.1);
		// Fine wisps break the edges of the larger drifting cloud banks.
		float wisps = texture(cloud_noise, uv * 10.3 - cloud_offset * 3.0).r - 0.5;
		float n = fbm(uv) + wisps * 0.16;
		float cover = clamp(cloud_cover, 0.0, 1.0);
		float density = smoothstep(0.56 - cover * 0.36, 0.69 - cover * 0.21, n);
		density = mix(density, 0.75 + 0.25 * density, overcast);  // the gaps close into one deck
		// (below 0.075 the projection stops stretching and the noise runs in upright bars: over open sea they showed)
		density *= smoothstep(mix(0.06, 0.0, overcast), mix(0.2, 0.04, overcast), y);  // thin out toward the horizon
		vec2 to_sun = normalize(LIGHT0_DIRECTION.xz + vec2(1e-4)) * 0.02;
		float n2 = fbm(uv + to_sun);
		float lit = clamp(0.55 + (n - n2) * 6.0, 0.0, 1.0);   // thinner toward the sun = brighter edge
		float edge = 4.0 * density * (1.0 - density);
		lit = clamp(lit + (edge * 0.26 - density * 0.12) * (1.0 - overcast), 0.0, 1.0);
		lit = mix(lit, 0.3 + 0.25 * lit, overcast);  // a rain deck has no bright side
		float pocket = smoothstep(0.42, 0.72, texture(cloud_noise, uv * 1.37 + to_sun * 0.5).r);
		vec3 belly = cloud_shade * mix(vec3(1.0), vec3(0.65, 0.73, 0.85), pocket * density);
		vec3 c = mix(belly, cloud_lit, lit);
		c += sun * edge * pow(max(sd, 0.0), 6.0) * 0.25 * day * (1.0 - overcast);
		c = mix(c, c * LIGHT0_COLOR, mix(0.32, 0.85, sun_warmth));  // white at noon, gold when the sun is low
		c += sun * pow(max(sd, 0.0), 12.0) * 0.4 * (1.0 - density) * (1.0 - overcast);  // silver lining near the sun
		c *= 1.0 - overcast * 0.3 * smoothstep(0.35, 0.75, n);  // heavier, darker bellies in a rain sky
		c *= mix(0.07, 1.0, day);
		c += moon_color * moon_glow * (0.03 + lit * 0.16 + edge * 0.1);
		c = mix(c, rim_col, (1.0 - smoothstep(0.0, 0.25, y)) * 0.6);
		col = mix(col, c, density * 0.95);
	}
	// The last of the air on the horizon. Cool and thin at noon, warm when the sun is low.
	float rim = pow(clamp(1.0 - max(y, 0.0), 0.0, 1.0), 4.0);
	vec3 rim_tint = mix(vec3(0.94, 1.02, 1.06), vec3(1.18, 0.88, 0.66), sun_warmth);
	col = mix(col, col * rim_tint, rim * day * 0.32 * (1.0 - overcast));
	COLOR = col * energy;
}
