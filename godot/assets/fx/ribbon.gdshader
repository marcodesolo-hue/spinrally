shader_type spatial;
// T008 bat ribbon / ball trail: unshaded, camera-facing strip written by
// scripts/fx/ribbon_strip.gd. COLOR = side colour with the taper alpha; UV.x = 1 at the head,
// UV.y = 0..1 across the strip. A white-hot core runs down the middle toward the head.
//
// Blending: premultiplied alpha used as "additive with a floor". The colour is ADDED like
// light (out = src + dst * (1 - cover)); `cover` dims a fraction of what is behind so the side
// colour stays itself on the saturated venue tables. With cover = 0 this is pure additive
// (pure additive turned the coral ribbon pink on the purple/blue tables, T008 iteration 1).
render_mode unshaded, blend_premul_alpha, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

uniform float intensity = 1.0;
uniform float core = 0.35; // how white the centre line gets at the head
uniform float edge_soft = 0.55;
uniform float cover = 0.6;
// T012: pushes the strip back along each view ray by this many metres. The screen position is
// unchanged; only the depth moves, so the bat's own blade (within that distance in front)
// hides the part of the ribbon that would otherwise be drawn across its face: the ribbon reads
// as trailing behind the bat. 0 = no push (ball trail).
uniform float depth_push = 0.0;

// Colours arrive as sRGB palette values (UiPalette); unshaded ALBEDO is linear.
vec3 to_linear(vec3 c) {
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
}

void vertex() {
	vec4 v = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	float d = max(length(v.xyz), 1e-4);
	v.xyz *= (d + depth_push) / d;
	POSITION = PROJECTION_MATRIX * v;
}

void fragment() {
	float across = 1.0 - abs(UV.y * 2.0 - 1.0); // 0 at the edges, 1 in the middle
	float body = smoothstep(0.0, edge_soft, across);
	float hot = pow(across, 6.0) * core * UV.x;
	vec3 c = mix(to_linear(COLOR.rgb), vec3(1.0), hot);
	float a = clamp(COLOR.a * body, 0.0, 1.0);
	ALBEDO = c * intensity * a;
	ALPHA = a * cover;
}
