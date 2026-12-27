shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;
#include "res://world/shaders/cloud_shadow.gdshaderinc"
// The earth a spade lays open (GroundDig): dark humus under the turf, brown loam below it, pale clay at the bottom.
// UV2: x metres below the untouched ground, y distance from the middle of the hole (1 = its edge).
uniform sampler2DArray albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D macro_noise : hint_default_white, filter_linear_mipmap, repeat_enable;
varying vec3 wp;
varying vec3 wn;

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wn = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

vec3 tri(sampler2DArray tex, vec3 p, vec3 w, float layer) {
	return texture(tex, vec3(p.zy, layer), -0.7).rgb * w.x + texture(tex, vec3(p.xz, layer), -0.7).rgb * w.y
		+ texture(tex, vec3(p.xy, layer), -0.7).rgb * w.z;
}

void fragment() {
	vec3 w = pow(abs(normalize(wn)), vec3(4.0));
	w /= w.x + w.y + w.z;
	vec3 p = wp * 0.8;
	vec3 stony = tri(albedo_tex, p, w, 0.0);
	vec3 fine = tri(albedo_tex, p * 1.3, w, 7.0);
	float lum = dot(stony, vec3(0.299, 0.587, 0.114));
	float n = texture(macro_noise, wp.xz * 0.9).r;
	float n2 = texture(macro_noise, vec2(wp.x + wp.z, wp.y * 2.0) * 0.55).r;
	// thrown earth lies in crumbs: it thins out over the grass instead of ending in a line
	float thin = smoothstep(1.12, 1.5, UV2.y);
	if (thin > 0.02 && thin > lum * 1.5 + (n - 0.5) * 1.3) {
		discard;
	}
	float d = UV2.x + (n2 - 0.5) * 0.16;
	// the scans are ochre, and the warm sun reddens them further: earth is greyer
	fine = mix(vec3(dot(fine, vec3(0.299, 0.587, 0.114))), fine, 0.3);
	stony = mix(vec3(lum), stony, 0.45);
	float grit = clamp(0.45 + lum * 2.4, 0.55, 1.6);
	vec3 humus = stony * vec3(0.31, 0.275, 0.22) * grit;
	vec3 loam = mix(stony, fine, 0.35) * vec3(0.52, 0.465, 0.36) * grit;
	vec3 clay = mix(fine, stony, 0.3) * vec3(0.70, 0.64, 0.51) * grit;
	vec3 a = mix(humus, loam, smoothstep(0.3, 0.55, d));
	a = mix(a, clay, smoothstep(0.95, 1.3, d));
	// the spoil round the edge is a mix of what came up
	a = mix(a, mix(humus, loam, smoothstep(0.3, 0.7, n)), smoothstep(1.0, 1.1, UV2.y));
	a *= 0.86 + 0.28 * n;
	float inside = 1.0 - smoothstep(0.55, 1.0, UV2.y);
	a *= 1.0 - 0.3 * inside * smoothstep(0.1, 0.9, UV2.x);   // little sky reaches the bottom
	a *= 1.0 - 0.45 * smoothstep(0.55, 0.78, UV2.y) * (1.0 - smoothstep(0.86, 0.98, UV2.y));   // and less the foot of the wall
	ALBEDO = a * mix(1.0, 0.58, cloud_shadow(wp));
	NORMAL_MAP = tri(normal_tex, p, w, 0.0);
	NORMAL_MAP_DEPTH = 1.3;
	AO = 1.0 - 0.45 * inside * smoothstep(0.1, 1.0, UV2.x);
	ROUGHNESS = 0.95;
	SPECULAR = 0.12;
}
