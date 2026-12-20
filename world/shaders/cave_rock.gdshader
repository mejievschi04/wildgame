// Cave rock (tools/gen_cave.py meshes and the formations). Scanned CC0 layers (T_Cave_*, tools/blender/cave_arrays.py):
// 0 limestone · 1 calcite / flowstone · 2 dark wet rock · 3 sedimentary · 4 mud · 5 gravel · 6 sand / silt
// Biplanar mapping (the two best-facing projections, no stretching on walls), a second scale against tiling, macro
// colour drift, a fine detail normal. Vertex data from the bake:
//   COLOR   r wetness · g sky light reaching the surface · b soot · a ambient occlusion
//   CUSTOM0 r flowstone · g pale (smoothed by hands and water) · b rock family / 2 · a floor kind / 2
// Light: the sky's ambient only where the bake says the sky is seen (AO), and the sun only there too (light()):
// no daylight leaks through the hill, whatever the shadow map does. Torches and fires light it fully.
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

uniform sampler2DArray albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray arm_tex : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D noise_tex : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2DArray hillside_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float scale = 0.36;          // repeats per metre
uniform bool instanced = false;      // MultiMesh formations: sky / wet / flowstone come from INSTANCE_CUSTOM
uniform vec3 tint = vec3(1.0);
global uniform float rain_amount;

varying vec3 wpos;
varying vec3 wnrm;
varying vec4 vcol;
varying vec4 vcus;
varying float v_sky;
varying float v_wet;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	vcol = COLOR;
	vcus = CUSTOM0;
	if (instanced) {
		// formations: x sky, y wet, z flowstone, w pale
		vcol = vec4(INSTANCE_CUSTOM.y, INSTANCE_CUSTOM.x, 0.0, 1.0);
		vcus = vec4(INSTANCE_CUSTOM.z, INSTANCE_CUSTOM.w, 0.0, 0.0);
	}
}

// Biplanar sample of one layer: albedo, world-space normal, ARM.
void biplanar(int layer, vec3 p, vec3 n, float sc, out vec3 alb, out vec3 nw, out vec3 arm) {
	vec3 a = abs(n);
	// major and median axes
	ivec3 ma = (a.x > a.y && a.x > a.z) ? ivec3(0, 1, 2) : (a.y > a.z) ? ivec3(1, 2, 0) : ivec3(2, 0, 1);
	ivec3 mi = (a.x < a.y && a.x < a.z) ? ivec3(0, 1, 2) : (a.y < a.z) ? ivec3(1, 2, 0) : ivec3(2, 0, 1);
	ivec3 me = ivec3(3) - mi - ma;
	vec2 uv0 = vec2(p[ma.y], p[ma.z]) * sc;
	vec2 uv1 = vec2(p[me.y], p[me.z]) * sc;
	float w0 = pow(a[ma.x], 6.0);
	float w1 = pow(a[me.x], 6.0);
	float ws = w0 + w1;
	w0 /= ws;
	w1 /= ws;
	alb = texture(albedo_tex, vec3(uv0, float(layer))).rgb * w0 + texture(albedo_tex, vec3(uv1, float(layer))).rgb * w1;
	arm = texture(arm_tex, vec3(uv0, float(layer))).rgb * w0 + texture(arm_tex, vec3(uv1, float(layer))).rgb * w1;
	vec3 t0 = texture(normal_tex, vec3(uv0, float(layer))).rgb * 2.0 - 1.0;
	vec3 t1 = texture(normal_tex, vec3(uv1, float(layer))).rgb * 2.0 - 1.0;
	// whiteout blend: the tangent normal's xy along the projection's two axes, z along the surface normal
	vec3 n0 = vec3(0.0);
	n0[ma.y] = t0.x;
	n0[ma.z] = t0.y;
	n0[ma.x] = t0.z * sign(n[ma.x]) * a[ma.x];
	vec3 n1 = vec3(0.0);
	n1[me.y] = t1.x;
	n1[me.z] = t1.y;
	n1[me.x] = t1.z * sign(n[me.x]) * a[me.x];
	nw = normalize(n0 * w0 + n1 * w1 + n * 0.6);
}

void layer_mix(int layer, vec3 p, vec3 n, float macro, out vec3 alb, out vec3 nw, out vec3 arm) {
	vec3 a0;
	vec3 n0;
	vec3 r0;
	biplanar(layer, p, n, scale, a0, n0, r0);
	vec3 a1;
	vec3 n1;
	vec3 r1;
	// a second, larger scale rotated across the first breaks the repeat
	vec3 q = vec3(p.x * 0.8 + p.z * 0.6, p.y, -p.x * 0.6 + p.z * 0.8) + 13.7;
	biplanar(layer, q, n, scale * 0.37, a1, n1, r1);
	float k = smoothstep(0.3, 0.7, macro);
	alb = mix(a0, a1, k * 0.65);
	nw = normalize(mix(n0, n1, k * 0.5));
	arm = mix(r0, r1, k * 0.5);
}

void fragment() {
	vec3 n = normalize(wnrm);
	float macro = texture(noise_tex, wpos.xz * 0.021 + wpos.y * 0.013).r;
	float macro2 = texture(noise_tex, wpos.xz * 0.11 - wpos.y * 0.07 + 0.31).r;
	float fam = vcus.b * 2.0;
	float fl = vcus.a * 2.0;
	// wall: rock family (limestone / dark wet rock / sedimentary), blended where two meet
	int lay_a = fam < 0.5 ? 0 : (fam < 1.5 ? 2 : 3);
	vec3 alb;
	vec3 nw;
	vec3 arm;
	layer_mix(lay_a, wpos, n, macro, alb, nw, arm);
	float fam_t = abs(fam - round(fam));
	if (fam_t > 0.06) {
		int lay_b = fam < 0.5 ? 2 : (fam < 1.5 ? (fam > 1.0 ? 3 : 0) : 2);
		vec3 ab;
		vec3 nb;
		vec3 rb;
		biplanar(lay_b, wpos, n, scale, ab, nb, rb);
		float k = smoothstep(0.06, 0.5, fam_t);
		alb = mix(alb, ab, k * 0.5);
		nw = normalize(mix(nw, nb, k * 0.5));
		arm = mix(arm, rb, k * 0.5);
	}
	if (fam < 0.5) {
		alb = mix(alb, vec3(dot(alb, vec3(0.3, 0.59, 0.11))), 0.35) * vec3(1.02, 1.0, 0.96);  // limestone: grey-cream
	}
	// flowstone: calcite sheets and draperies on the walls where the water ran
	float flow = vcus.r * smoothstep(0.25, 0.6, macro2 + vcus.r * 0.4);
	if (flow > 0.02) {
		vec3 ac;
		vec3 nc;
		vec3 rc;
		biplanar(1, wpos * vec3(1.0, 0.35, 1.0), n, scale * 1.4, ac, nc, rc);
		ac = mix(ac, vec3(dot(ac, vec3(0.33))), 0.4) * vec3(1.05, 1.0, 0.92);
		alb = mix(alb, ac, flow);
		nw = normalize(mix(nw, normalize(n * 2.0 + nc), flow));
		arm.g = mix(arm.g, 0.45, flow);
	}
	// floors: sediment where it settles (mud, gravel, sand), rock still showing through on the bumps
	float floor_k = smoothstep(0.55, 0.85, n.y + (macro2 - 0.5) * 0.3);
	if (floor_k > 0.01) {
		int lay_f = fl < 0.5 ? 4 : (fl < 1.5 ? 5 : 6);
		vec3 af;
		vec3 nf;
		vec3 rf;
		layer_mix(lay_f, wpos, n, macro2, af, nf, rf);
		if (lay_f == 4) {
			af *= vec3(0.78, 0.72, 0.66);  // cave clay: greyer and colder than forest mud
		}
		alb = mix(alb, af, floor_k);
		nw = normalize(mix(nw, nf, floor_k));
		arm = mix(arm, rf, floor_k);
	}
	// macro variation: mineral staining and dust, so no two metres of wall match
	alb *= mix(0.82, 1.12, macro) * mix(vec3(1.0, 0.96, 0.9), vec3(0.94, 0.97, 1.02), macro2);
	alb = mix(alb, alb * vec3(1.08, 1.06, 1.03) + 0.04, vcus.g * 0.6);  // pale, smoothed rock (the painted halls)
	// moss and lichen only where daylight reaches (the mouths, under the chimney)
	float sky = vcol.g;
	// Continue the hill's loose stone over sunlit shelves, fading into the
	// cave's own sediment in shelter. Leave vertical faces and deep rooms alone.
	float bank = smoothstep(0.34, 0.95, sky) * smoothstep(0.48, 0.9, n.y) * (1.0 - flow);
	if (bank > 0.01 && !instanced) {
		vec3 grit = texture(hillside_tex, vec3(wpos.xz * 0.3, 8.0)).rgb;
		alb = mix(alb, grit, bank * smoothstep(0.23, 0.7, macro2) * 0.78);
	}
	float moss = smoothstep(0.06, 0.3, sky) * smoothstep(0.35, 0.65, macro2 + vcol.r * 0.25) * (0.4 + 0.6 * smoothstep(-0.3, 0.6, n.y));
	alb = mix(alb, alb * vec3(0.55, 0.72, 0.38) + vec3(0.01, 0.03, 0.0), moss * 0.8);
	// soot over old hearths
	alb *= 1.0 - vcol.b * 0.85;
	// wetness: darker, glossier, puddles in the hollows of wet floors
	float wet = clamp(vcol.r + rain_amount * smoothstep(0.15, 0.5, sky) * 0.6, 0.0, 1.0);
	float puddle = floor_k * smoothstep(0.7, 0.9, wet) * smoothstep(0.55, 0.75, macro2);
	float porosity = mix(0.55, 0.35, flow);
	alb *= mix(1.0, porosity, wet * 0.85);
	alb *= mix(1.0, 0.75, puddle);
	float rough = mix(arm.g, 0.22, wet * 0.85);
	rough = mix(rough, 0.04, puddle);
	nw = normalize(mix(nw, n, puddle * 0.9));
	// fine detail normal (grain the torch catches at arm's length)
	vec3 dn = texture(normal_tex, vec3(wpos.xz * 2.3 + wpos.y * 0.7, float(lay_a))).rgb * 2.0 - 1.0;
	nw = normalize(nw + (dn.x * vec3(1.0, 0.0, 0.0) + dn.y * vec3(0.0, 0.0, 1.0)) * 0.12 * (1.0 - puddle));
	ALBEDO = alb * tint;
	ROUGHNESS = rough;
	SPECULAR = mix(0.35, 0.6, wet);
	NORMAL = normalize((VIEW_MATRIX * vec4(nw, 0.0)).xyz);
	// ambient: the texture's cavities, the bake's occlusion, and the sky only where it is seen
	float sky_amb = smoothstep(0.0, 0.45, sky);
	AO = clamp(arm.r * mix(0.55, 1.0, vcol.a) * sky_amb, 0.0, 1.0);
	AO_LIGHT_AFFECT = 0.0;
	v_sky = sky;
	v_wet = wet;
}

void light() {
	float ndl = clamp(dot(NORMAL, LIGHT), 0.0, 1.0);
	float vis = 1.0;
	if (LIGHT_IS_DIRECTIONAL) {
		vis = smoothstep(0.03, 0.4, v_sky);  // sun and moon only on rock that sees the sky
	}
	if (ndl > 0.0 && vis > 0.0) {
		vec3 h = normalize(VIEW + LIGHT);
		float ndh = clamp(dot(NORMAL, h), 0.0, 1.0);
		float ndv = clamp(dot(NORMAL, VIEW), 1e-4, 1.0);
		float r = max(ROUGHNESS, 0.035);
		float a2 = r * r * r * r;
		float dd = ndh * ndh * (a2 - 1.0) + 1.0;
		float D = a2 / (PI * dd * dd);
		float k = (r + 1.0) * (r + 1.0) / 8.0;
		float G = (ndl / (ndl * (1.0 - k) + k)) * (ndv / (ndv * (1.0 - k) + k));
		float f0 = mix(0.035, 0.06, v_wet);
		float F = f0 + (1.0 - f0) * pow(1.0 - clamp(dot(h, VIEW), 0.0, 1.0), 5.0);
		float spec = D * G * F / (4.0 * ndl * ndv + 1e-4);
		// Burley-ish wrap for rough stone: a soft roll-off rather than a hard terminator
		float diff = ndl * (1.0 / PI);
		DIFFUSE_LIGHT += LIGHT_COLOR * ATTENUATION * diff * vis;
		SPECULAR_LIGHT += LIGHT_COLOR * ATTENUATION * spec * ndl * vis;
	}
}
