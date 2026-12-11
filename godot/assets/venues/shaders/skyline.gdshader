// T006 skyline buildings (MeshBatch boxes, metric UVs): dark facades with a grid of lit
// windows. COLOR.rgb = facade colour, COLOR.a = building seed (0..1) that picks the window
// layout and which windows are lit. Emissive so the city glows at night.
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back;

uniform vec3 window_warm : source_color = vec3(1.0, 0.78, 0.45);
uniform vec3 window_cool : source_color = vec3(0.55, 0.85, 1.0);
uniform vec3 window_accent : source_color = vec3(1.0, 0.2, 0.6);
uniform float window_energy = 2.2;
uniform float lit_fraction = 0.45;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

void fragment() {
	float seed = COLOR.a;
	vec2 cell = mix(vec2(1.6, 2.6), vec2(2.4, 3.2), seed);
	vec2 g = UV / cell;
	vec2 id = floor(g);
	vec2 f = fract(g);
	float win = step(0.22, f.x) * step(f.x, 0.78) * step(0.25, f.y) * step(f.y, 0.75);
	float h = hash12(id + seed * 113.0);
	float lit = step(1.0 - lit_fraction, h);
	float hc = hash12(id * 1.7 + seed * 31.0);
	vec3 wc = hc < 0.6 ? window_warm : (hc < 0.92 ? window_cool : window_accent);
	vec3 facade = COLOR.rgb;
	ALBEDO = mix(facade, vec3(0.05), win);
	ROUGHNESS = mix(0.8, 0.15, win);
	// fade windows near the very bottom and on roofs (normal up)
	float side = 1.0 - step(0.7, abs(NORMAL.y));
	EMISSION = wc * win * lit * window_energy * (0.6 + 0.4 * h) * side;
}
