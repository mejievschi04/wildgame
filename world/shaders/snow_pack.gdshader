shader_type spatial;
render_mode cull_back, diffuse_burley, depth_prepass_alpha;
#include "res://world/shaders/cloud_shadow.gdshaderinc"
uniform sampler2D ground : filter_nearest, repeat_disable;
uniform sampler2D marks : filter_linear, repeat_disable;
uniform sampler2DArray grain : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray snow_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
global uniform vec2 wind_direction;
global uniform float wind_strength;
uniform float cells;
uniform float tile;
uniform float recovery;
uniform float loading;
uniform vec4 heat;
uniform vec2 anchor;
varying vec3 wp;
varying float pressed;
varying float thickness;

varying float opacity;
vec2 contact(vec2 uv) {
	return max(textureLod(marks,(uv*cells+1.5)/(cells+3.0),0.0).rg-vec2(recovery),vec2(0));
}
float pack_offset(vec2 mark) {
	return 1.0-0.94*mark.r+0.20*mark.g;
}
void vertex() {
	vec2 grid = UV*4.0;
	ivec2 i = ivec2(floor(grid))+ivec2(1);
	vec2 f = fract(grid);
	vec2 a = texelFetch(ground,i,0).rg;
	vec2 b = texelFetch(ground,i+ivec2(1,0),0).rg;
	vec2 c = texelFetch(ground,i+ivec2(0,1),0).rg;
	vec2 d = texelFetch(ground,i+1,0).rg;
	bool upper = f.x+f.y<1.0;
	vec2 s = upper ? a+(b-a)*f.x+(c-a)*f.y : d+(c-d)*(1.0-f.x)+(b-d)*(1.0-f.y);
	vec2 slope = (upper ? vec2(b.x-a.x,c.x-a.x) : vec2(d.x-c.x,d.x-b.x))*(4.0/tile);
	float dist = distance(anchor+UV*tile,CAMERA_POSITION_WORLD.xz);
	float fade = 1.0-smoothstep(tile*0.55,tile*0.98,dist);
	float melt = mix(mix(heat.x,heat.y,UV.x),mix(heat.z,heat.w,UV.x),UV.y);
	float lee = clamp(1.0+dot(normalize(vec3(-slope.x,1,-slope.y)).xz,wind_direction)*wind_strength*0.35,0.75,1.25);
	thickness = max(0.0,s.y*(1.0+loading*lee)-melt)*fade;
	vec2 mark = contact(UV);
	pressed = mark.r;
	VERTEX.y = s.x+thickness*pack_offset(mark);
	vec2 e = vec2(1.0/cells,0);
	slope += vec2(pack_offset(contact(UV+e.xy))-pack_offset(contact(UV-e.xy)),
	              pack_offset(contact(UV+e.yx))-pack_offset(contact(UV-e.yx)))*(cells/(2.0*tile))*thickness;
	NORMAL = normalize(vec3(-slope.x,1.0,-slope.y));
	TANGENT = normalize(vec3(1.0,slope.x,0));
	BINORMAL = normalize(cross(TANGENT,NORMAL));
	wp = (MODEL_MATRIX*vec4(VERTEX,1)).xyz;
	opacity = fade*smoothstep(0.012,0.07,thickness);
}
void fragment(){
	if(opacity < 0.01) discard;
	ALPHA = opacity;
	vec3 micro = texture(grain,vec3(wp.xz*1.8,5)).rgb;
	NORMAL_MAP = micro;
	NORMAL_MAP_DEPTH = mix(0.34,0.12,pressed);
	float crystals = smoothstep(0.48,0.67,micro.g);
	float luminance = dot(texture(snow_albedo,vec3(wp.xz*0.22,5)).rgb,vec3(0.299,0.587,0.114));
	// the same white as the terrain's snow (terrain.gdshader), or the blanket ends in a bright rim
	ALBEDO = mix(vec3(0.6,0.645,0.7),vec3(0.42,0.49,0.56),pressed)
			* clamp(0.82+(luminance-0.6)*0.5,0.75,1.0)*mix(1.0,0.58,cloud_shadow(wp));
	AO = 1.0-0.24*pressed;
	ROUGHNESS = clamp(0.89-0.17*pressed-0.09*crystals,0.54,0.93);
	SPECULAR = 0.23;
}
