// T006 props exported by tools/blender/venue_props.py: one surface, the part index is
// floor(UV.x), local UV = (fract(UV.x), UV.y). Per-part colour (linear rgb), emission,
// roughness and metalness come from uniform arrays, so one material per prop type serves a
// whole MultiMesh (one draw call). INSTANCE_CUSTOM (MultiMesh custom data) can recolour one
// part (tint_part) and drives the arcade screen pattern (screen_part).
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled;

uniform vec4 part_color[8];     // rgb linear, a unused
uniform float part_emission[8];
uniform float part_rough[8];
uniform float part_metal[8];
uniform int tint_part = -1;     // part coloured by INSTANCE_CUSTOM.rgb (when custom.a > 0)
uniform int glow_part = -1;     // emissive part that also takes the instance tint
uniform int screen_part = -1;   // arcade screen: animated pixel pattern
uniform float screen_energy = 2.2;
uniform float sway = 0.0;       // palms: frond sway amplitude (m at the tips)

varying vec4 v_custom;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

void vertex() {
	v_custom = INSTANCE_CUSTOM;
	if (sway > 0.0) {
		float h = max(VERTEX.y - 4.5, 0.0);
		float ph = INSTANCE_CUSTOM.a * 6.2832;
		VERTEX.x += sway * h * h * 0.08 * sin(TIME * 0.9 + ph);
		VERTEX.z += sway * h * h * 0.05 * sin(TIME * 0.7 + ph * 1.7);
	}
}

vec3 screen(vec2 luv, vec4 cst) {
	// retro game screen: dark field, scrolling block "sprites", scanlines, hue per cabinet
	float seed = cst.a * 97.0;
	vec2 px = floor(luv * vec2(24.0, 18.0));
	float t = floor(TIME * 3.0 + seed);
	float row = px.y;
	float block = step(0.82, hash12(vec2(px.x + floor(t * (0.3 + 0.2 * mod(row, 3.0))), row + seed)));
	float bar = step(0.9, hash12(vec2(row, seed))) * step(abs(px.x - 12.0), 8.0);
	vec3 hue = cst.a > 0.0 ? cst.rgb : vec3(0.2, 0.9, 1.0);
	vec3 base = vec3(0.02, 0.02, 0.06) + hue * 0.12;
	vec3 c = base + hue * block * 0.9 + vec3(1.0, 0.95, 0.6) * bar * 0.5;
	float scan = 0.75 + 0.25 * sin(luv.y * 18.0 * 6.2832);
	return c * scan;
}

void fragment() {
	int part = clamp(int(floor(UV.x + 0.0005)), 0, 7);
	vec2 luv = vec2(fract(UV.x), UV.y);
	vec3 col = part_color[part].rgb;
	bool tinted = v_custom.a > 0.0 && (part == tint_part || part == glow_part);
	if (tinted) {
		col = v_custom.rgb;
	}
	vec3 emi = col * part_emission[part];
	if (part == screen_part) {
		emi = screen(luv, v_custom) * screen_energy;
		col = vec3(0.02);
	}
	ALBEDO = col;
	ROUGHNESS = part_rough[part];
	METALLIC = part_metal[part];
	EMISSION = emi;
}
