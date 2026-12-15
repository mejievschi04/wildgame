// Opaque bark on the existing tree models. Reuses their albedo, normal and roughness maps.
// The trunk leans with the same gust as the leaves, but less, and the root stays on the ground.
shader_type spatial;
#include "res://world/shaders/cloud_shadow.gdshaderinc"
render_mode diffuse_burley, specular_schlick_ggx;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 albedo_tint : source_color = vec4(1.0);
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;
uniform bool use_normal = false;
uniform sampler2D rough_tex : filter_linear_mipmap, repeat_enable;
uniform bool use_rough = false;
uniform int rough_channel = 1;
uniform float roughness = 1.0;
uniform float sway = 0.16;
uniform float height_ref = 14.0;

varying float v_cloud;
varying float v_vary;
varying vec3 v_trunk;
varying float v_base;  // 0 at the root (cool, damp) … 1 up the trunk

global uniform float wind_strength;
global uniform vec2 wind_direction;
global uniform float rain_amount;

void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_cloud = cloud_shadow(wp);
	v_trunk = wp;
	v_vary = fract(sin(dot(floor(wp.xz * 0.12), vec2(12.9898, 78.233))) * 43758.5453);
	v_base = smoothstep(0.0, 0.28, clamp(VERTEX.y / height_ref, 0.0, 1.0));
	float h = clamp(VERTEX.y / height_ref, 0.0, 1.0);
	h *= h;
	float dist = distance(MODEL_MATRIX[3].xz, INV_VIEW_MATRIX[3].xz);
	float detail = smoothstep(120.0, 40.0, dist);
	vec2 wind = wind_direction;
	float along = dot(wp.xz, wind);
	float phase = dot(wp.xz, vec2(0.07, 0.05));
	float gust = smoothstep(0.25, 0.82, sin(TIME * 0.33 - along * 0.045 + phase) * 0.5 + 0.5);
	gust = mix(gust, 1.0, smoothstep(0.72, 1.0, wind_strength) * 0.5);
	float amount = wind_strength * (0.32 + 0.68 * gust) * h * sway * mix(0.45, 1.0, detail);
	VERTEX += inverse(mat3(MODEL_MATRIX)) * vec3(wind.x, 0.0, wind.y) * amount;
}

void fragment() {
	vec3 alb = texture(albedo_tex, UV).rgb * albedo_tint.rgb;
	alb *= mix(0.94, 1.05, v_vary);
	// the root sits in the cool shade of the litter; the trunk above it keeps the bark
	alb *= mix(0.82, 1.0, v_base);
	alb = mix(alb * vec3(0.8, 0.9, 1.02), alb, v_base);
	// Damp moss follows fissures around the shaded foot of a trunk.
	float moss = 0.0;
	if (v_base < 0.95 && length(VERTEX) < 45.0) {
		vec2 bark_uv = v_trunk.xz + v_trunk.y * vec2(0.38, 0.65);
		float stain = texture(cloud_noise, bark_uv * 0.19).r;
		float grain = dot(alb, vec3(0.3, 0.58, 0.12));
		float shade = 1.0 - max(0.0, dot(mat3(INV_VIEW_MATRIX) * NORMAL, cloud_sun_dir));
		moss = smoothstep(0.44, 0.67, stain + shade * 0.19 - grain * 0.32 - v_base * 0.44);
		moss *= (1.0 - smoothstep(0.5, 0.95, v_base)) * (1.0 - smoothstep(25.0, 45.0, length(VERTEX)));
		alb = mix(alb, vec3(0.072, 0.11, 0.031) * (0.55 + 3.4 * grain), moss * 0.86);
	}
	alb *= mix(1.0, 0.58, v_cloud);
	float wet = clamp(rain_amount, 0.0, 1.0);
	ALBEDO = alb * mix(1.0, 0.72, wet);
	if (use_normal) {
		NORMAL_MAP = texture(normal_tex, UV).rgb;
		NORMAL_MAP_DEPTH = mix(1.18, 0.74, wet) * (1.0 - moss * 0.27);
	}
	float rough = roughness;
	if (use_rough) {
		vec4 rt = texture(rough_tex, UV);
		float chan = rt.g;
		if (rough_channel == 0) {
			chan = rt.r;
		} else if (rough_channel == 2) {
			chan = rt.b;
		} else if (rough_channel == 3) {
			chan = rt.a;
		} else if (rough_channel == 4) {
			chan = dot(rt.rgb, vec3(0.3333));
		}
		rough *= chan;
	}
	ROUGHNESS = mix(rough, rough * 0.72, wet);
	SPECULAR = mix(0.04, 0.16, wet);
	METALLIC = 0.0;
}
