shader_type spatial;
// One tongue of flame on a particle quad (FireFX). Procedural, no flipbook: two layers of scrolling noise
// distort and erode a tapered body; the colour comes from a temperature ramp (white-yellow core, orange body,
// deep red edges that fade to nothing), so no tongue ever reads as a disc or a sprite.
// Premultiplied alpha: emissive light adds like fire does, while a little opacity keeps the tongues readable in
// daylight. Soft against the logs and the ground (depth fade), so quads never show a hard seam.
render_mode blend_premul_alpha, unshaded, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform sampler2D noise_tex : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
uniform float energy = 1.6;           // HDR brightness of the core (glow picks it up)
uniform float opacity = 0.32;         // how much a tongue hides what is behind it
uniform float rise_speed = 1.5;       // how fast the noise climbs through the tongue
uniform float soft_distance = 0.12;   // metres over which a tongue fades where it meets geometry
uniform float base_tongue = 0.0;      // 1 = the short broad flames licking at the base of the logs
instance uniform float intensity = 1.0;
instance uniform float wetness = 0.0;

varying float v_age;
varying float v_seed;

void vertex() {
	v_age = INSTANCE_CUSTOM.y;
	v_seed = fract(sin(float(INSTANCE_ID) * 12.9898 + 4.1) * 43758.547);
	// Billboard about the world's up axis (a flame stands upright), turning into a full billboard as the camera
	// looks down on the fire so the tongues never go edge-on.
	vec3 cam_fwd = INV_VIEW_MATRIX[2].xyz;
	float down = smoothstep(0.55, 0.92, abs(cam_fwd.y));
	vec3 up = normalize(mix(vec3(0.0, 1.0, 0.0), INV_VIEW_MATRIX[1].xyz, down));
	vec3 right = normalize(cross(up, cam_fwd));
	vec3 fwd = cross(right, up);
	float sx = length(MODEL_MATRIX[0].xyz);
	float sy = length(MODEL_MATRIX[1].xyz);
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(vec4(right * sx, 0.0), vec4(up * sy, 0.0), vec4(fwd * sx, 0.0), MODEL_MATRIX[3]);
	MODELVIEW_NORMAL_MATRIX = mat3(MODELVIEW_MATRIX);
}

float fbm(vec2 p) {
	float a = texture(noise_tex, p).r * 0.6;
	a += texture(noise_tex, p * 2.13 + vec2(0.31, 0.17)).r * 0.28;
	a += texture(noise_tex, p * 4.37 + vec2(0.71, 0.53)).r * 0.12;
	return a;
}

void fragment() {
	float h = 1.0 - UV.y;                       // 0 at the base of the tongue, 1 at its tip
	float x = UV.x - 0.5;
	float t = TIME * rise_speed;
	vec2 seed_off = vec2(v_seed * 7.3, v_seed * 3.1);
	// sideways lick: the tongue sways more the higher up it is
	float sway = (fbm(vec2(h * 0.55, -t * 0.45) + seed_off) - 0.5) * 0.55 * h;
	float xd = x + sway;
	// body: broad at the base, tapering to a ragged point
	float width = mix(base_tongue > 0.5 ? 0.48 : 0.44, 0.05, pow(h, base_tongue > 0.5 ? 0.8 : 0.9));
	float body = 1.0 - smoothstep(width * 0.25, width, abs(xd));
	// erosion: climbing noise eats into the tongue from the top, splitting it into flickering wisps
	float n = fbm(vec2(xd * 1.6, h * 1.1 - t) * vec2(1.0, 0.9) + seed_off);
	float n2 = fbm(vec2(xd * 3.4, h * 2.2 - t * 1.7) + seed_off.yx);
	float erode = n * 0.7 + n2 * 0.45 - h * 1.05 + 0.32;
	body *= smoothstep(0.0, 0.28, erode);
	body *= smoothstep(0.0, 0.1, h);            // soft root
	// age: the tongue swells into being and thins away (the particle also shrinks, set on the emitter)
	float life = smoothstep(0.0, 0.15, v_age) * (1.0 - smoothstep(0.55, 1.0, v_age));
	float heat = body * life * clamp(intensity, 0.0, 1.5);
	// temperature: hotter low and in the middle of the tongue; wet wood burns duller and redder
	// the core is hot only near the root and the axis: most of a tongue reads orange, its edges red
	float core = 1.0 - smoothstep(0.0, width * 0.8, abs(xd));
	float temp = heat * (0.55 + core * 0.45) * (1.05 - h * 0.85) * (1.0 - wetness * 0.35);
	vec3 deep = vec3(0.55, 0.06, 0.01);
	vec3 orange = vec3(1.0, 0.36, 0.05);
	vec3 yellow = vec3(1.0, 0.72, 0.25);
	vec3 white = vec3(1.0, 0.93, 0.78);
	vec3 col = mix(deep, orange, smoothstep(0.05, 0.35, temp));
	col = mix(col, yellow, smoothstep(0.35, 0.7, temp));
	col = mix(col, white, smoothstep(0.8, 1.1, temp));
	// soft where the quad cuts through logs or ground
	float scene_depth = texture(depth_tex, SCREEN_UV).r;
	vec4 ndc = vec4(SCREEN_UV * 2.0 - 1.0, scene_depth, 1.0);
	vec4 view_pos = INV_PROJECTION_MATRIX * ndc;
	view_pos.xyz /= view_pos.w;
	float soft = clamp((VERTEX.z - view_pos.z) / soft_distance, 0.0, 1.0);
	float a = clamp(heat * 1.6, 0.0, 1.0) * soft;
	// brightness saturates: a bigger fire is more and taller flames, not a whiter blob
	ALBEDO = col * energy * a * (0.35 + min(temp, 0.85));
	ALPHA = a * opacity;
}
