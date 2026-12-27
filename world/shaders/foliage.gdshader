// Alpha-tested foliage with translucency and wind sway (trees, grass, ferns, shrubs).
// Wind is driven globally by the weather system (wind_strength, wind_direction).
shader_type spatial;
#include "res://world/shaders/cloud_shadow.gdshaderinc"
#include "res://world/shaders/biome.gdshaderinc"
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 albedo_tint : source_color = vec4(1.0);
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap;
uniform bool use_normal = false;
uniform sampler2D rough_tex : hint_roughness_g, filter_linear_mipmap;   // ORM: roughness in G
uniform bool use_rough = false;
// Past this distance a leaf's normal and roughness detail is under a pixel: those fetches are skipped.
uniform float detail_dist = 35.0;
uniform float alpha_cut = 0.42;
uniform vec3 backlight_color : source_color = vec3(0.28, 0.31, 0.22);
uniform float sway = 0.5;        // metres of top displacement at wind_strength = 1
uniform float height_ref = 12.0; // local height where sway reaches full strength
// Trees: shade the crown as one soft volume (normals pointing out from the trunk axis) instead of per leaf card,
// darken its inside and underside, and pull the leaf colour toward a deeper green.
uniform bool crown = false;
uniform bool snow_crown = false;   // conifers: snow sits on the upper boughs, the trunk stays dark
uniform float crown_center = 9.0;    // model-space height of the crown's middle
uniform float crown_radius = 3.5;
uniform vec3 color_mul = vec3(1.0);
uniform bool upright = false;      // cards whose normals point up on purpose: both faces are lit the same
uniform float far_begin = 0.0;   // FarForest copies: hidden closer than this (the streamed, fellable trees are there)
uniform bool shadow_caster = false;  // the shadow-only copy: same wind and the same alpha cut, nothing else

varying float v_ao;
varying vec3 v_growth;
varying vec3 v_branch;
varying float v_cloud;
global uniform float snow_loading;
varying float v_snow;  // snow lying on the branches (the cold north): more on top, on upward-facing cards

global uniform float wind_strength;
global uniform vec2 wind_direction;
global uniform float rain_amount;
global uniform vec3 canopy_transmit;  // DayNight: yellow-green at noon, gold when the sun is low, black at night

void vertex() {
	v_ao = 1.0;
	v_growth = vec3(1.0);
	v_branch = VERTEX;
	v_snow = 0.0;
	v_cloud = 0.0;
	// The shadow map only needs the swayed silhouette. Snow, crown normals and cloud shade never reach it.
	if (!shadow_caster) {
		vec3 wpos0 = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
		vec2 buv = biome_uv(wpos0.xz);
		float cold = max(max(textureLod(biome_a, buv, 0.0).r, textureLod(biome_b, buv, 0.0).r), smoothstep(230.0, 300.0, wpos0.y));
		float crown_h = smoothstep(0.22, 0.62, clamp(VERTEX.y / max(height_ref, 0.1), 0.0, 1.0));
		v_snow = snow_crown ? smoothstep(0.2, 0.65, cold) * crown_h : 0.0;
		if (crown) {
			float tree = fract(sin(dot(MODEL_MATRIX[3].xz, vec2(12.9898, 78.233))) * 43758.5453);
			float tips = smoothstep(0.45, 1.0, VERTEX.y / max(height_ref, 0.1));
			v_growth = mix(vec3(0.88, 0.95, 0.98), vec3(1.14, 1.02, 0.86), tree);
			float bough = dot(VERTEX, vec3(1.3, 1.68, 1.92));
			float flush = smoothstep(-0.6, 0.8, sin(bough) + 0.45 * cos(bough * 2.7));
			v_growth *= mix(vec3(0.78, 0.84, 0.84), vec3(1.26, 1.17, 0.96), tips * 0.58 + flush * 0.42);
			vec3 out_dir = vec3(VERTEX.x, (VERTEX.y - crown_center) * 0.45, VERTEX.z);
			float r = length(VERTEX.xz);
			NORMAL = normalize(mix(NORMAL, normalize(out_dir + vec3(0.0, 0.15, 0.0)), 0.6));
			// the crown's inside and underside are shaded, but light still filters through needles: not black
			v_ao = mix(0.62, 1.0, clamp(r / crown_radius, 0.0, 1.0)) * mix(0.8, 1.0, clamp((VERTEX.y - crown_center) / crown_radius * 0.5 + 0.5, 0.0, 1.0));
		}
	}
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	if (!shadow_caster) {
		// A crown is small against the cloud layer, so one sample at the trunk matches a sample on every leaf.
		v_cloud = cloud_shadow(MODEL_MATRIX[3].xyz);
	}
	float h = clamp(VERTEX.y / height_ref, 0.0, 1.0);
	h *= h; // the base stays put; the crown travels further than the trunk
	float dist = distance(MODEL_MATRIX[3].xz, INV_VIEW_MATRIX[3].xz);
	float detail = smoothstep(90.0, 28.0, dist);
	vec2 wind = wind_direction;
	float along = dot(wp.xz, wind);
	float phase = dot(wp.xz, vec2(0.07, 0.05));
	// A gust rolls through the forest along the wind, then the leaves shiver on top of it.
	float gust = smoothstep(0.25, 0.82, sin(TIME * 0.33 - along * 0.045 + phase) * 0.5 + 0.5);
	gust = mix(gust, 1.0, smoothstep(0.72, 1.0, wind_strength) * 0.5);
	float flutter = sin(TIME * 3.2 + phase * 2.4 + VERTEX.x * 5.0 + VERTEX.z * 4.0) * detail;
	float amount = wind_strength * (0.32 + 0.68 * gust) * h * sway;
	vec3 offset_world = vec3(wind.x, 0.0, wind.y) * amount;
	offset_world.y += flutter * 0.045 * wind_strength * h * sway;
	offset_world.xz += vec2(-wind.y, wind.x) * flutter * 0.035 * wind_strength * h * sway;
	VERTEX += inverse(mat3(MODEL_MATRIX)) * offset_world;
	if (far_begin > 0.0 && dist < far_begin) {
		VERTEX = vec3(0.0);
	}
}

void fragment() {
	if (upright && !FRONT_FACING) {
		NORMAL = -NORMAL;
	}
	vec4 c = texture(albedo_tex, UV) * albedo_tint;
	ALPHA = c.a;
	// Mip levels average a leaf's alpha with the gaps around it, so a fixed cut thins a far crown into a lace of
	// holes. The cut is lowered as the mip level rises: the far crown keeps the coverage it has up close.
	float mip = textureQueryLod(albedo_tex, UV).x;
	ALPHA_SCISSOR_THRESHOLD = alpha_cut * mix(1.0, 0.7, clamp(mip * 0.2, 0.0, 1.0));
	// Leaves right in front of the eye thin out (standing at a trunk you'd push the branches aside): the
	// screen no longer fills with dark needles while chopping. The shadow copy uses the same cut, so the
	// shadow still matches the crown.
	float eye = length(VERTEX);
	ALPHA *= smoothstep(0.5, 1.9, eye);
	if (shadow_caster) {
		ALBEDO = c.rgb;
	} else {
		// The outside of the crown keeps the leaf. The inside is darker and sky-lit (blue-green), so a stand
		// reads as a volume with cold shade, not a flat card.
		vec3 leaf = c.rgb * color_mul * v_growth;
		float shade = clamp(1.0 - v_ao, 0.0, 1.0);
		leaf *= mix(1.0, v_ao, crown ? 0.55 : 0.35);
		leaf = mix(leaf, leaf * vec3(0.84, 0.94, 1.04), shade * 0.4);
		ALBEDO = leaf * mix(1.0, 0.58, v_cloud);
		// White clumps on the upper boughs. The lower needles stay dark, so the tree reads as a black comb.
		// A warm crown has no snow on any leaf, so the clump hash is skipped for the whole tree.
		float snow = 0.0;
		if (v_snow > 0.001) {
			float clump = smoothstep(0.33, 0.65, texture(cloud_noise, (v_branch.xz + v_branch.y * vec2(0.45, 0.27)) * 0.15).r);
			snow = clamp(v_snow * (0.55 + 0.55 * clump) * (0.8 + 0.25 * snow_loading), 0.0, 0.95);
		}
		ALBEDO = mix(ALBEDO, vec3(0.62, 0.66, 0.71), snow);
		AO = v_ao;
		AO_LIGHT_AFFECT = 0.35;
		bool near_leaf = eye < detail_dist;
		if (use_normal && near_leaf) {
			NORMAL_MAP = texture(normal_tex, UV).rgb;
		}
		// Sun through the leaf. canopy_transmit carries the hour: gold in the afternoon, a yellower green at noon.
		// It is the leaf's own colour that comes through. A fixed green here washed the texture out of every back-lit
		// crown and left flat, fluorescent patches.
		BACKLIGHT = (1.0 - snow) * leaf * (backlight_color + vec3(0.25)) * canopy_transmit * (crown ? 4.2 : 3.4) * (crown ? v_ao : 1.0);
		float wet = clamp(rain_amount, 0.0, 1.0);
		ALBEDO *= mix(1.0, 0.78, wet);
		float dry_rough = (use_rough && near_leaf) ? texture(rough_tex, UV).g : 0.86;
		ROUGHNESS = mix(dry_rough, 0.58 * min(dry_rough / 0.86, 1.0), wet * 0.65);
		SPECULAR = mix(0.08, 0.2, wet);
	}
}
