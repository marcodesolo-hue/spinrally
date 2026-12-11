// T006 sea for Sunset Boardwalk: a large plane; procedural wave normals from summed sines,
// glossy so it mirrors the graded sunset sky (Fresnel from the renderer).
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back;

uniform vec3 deep_color : source_color = vec3(0.02, 0.12, 0.14);
uniform float roughness = 0.07;
uniform float wave_scale = 1.0;
uniform float wave_strength = 0.25;

varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

vec2 grad_waves(vec2 p, float t) {
	vec2 g = vec2(0.0);
	vec2 dirs[5] = vec2[](vec2(1.0, 0.2), vec2(0.6, 0.8), vec2(-0.3, 1.0), vec2(0.9, -0.5), vec2(-0.8, 0.4));
	float freqs[5] = float[](0.35, 0.6, 1.1, 1.9, 3.1);
	float amps[5] = float[](1.0, 0.6, 0.35, 0.2, 0.12);
	for (int i = 0; i < 5; i++) {
		vec2 d = normalize(dirs[i]);
		float ph = dot(d, p) * freqs[i] * wave_scale + t * (0.6 + 0.3 * float(i));
		g += d * cos(ph) * amps[i] * freqs[i];
	}
	return g;
}

void fragment() {
	vec2 g = grad_waves(wpos.xz, TIME) * wave_strength;
	// fade normals with distance to avoid shimmering on the horizon
	float dist = length(wpos.xz);
	g *= 1.0 - smoothstep(60.0, 250.0, dist);
	vec3 n_world = normalize(vec3(-g.x, 1.0, -g.y));
	NORMAL = normalize((VIEW_MATRIX * vec4(n_world, 0.0)).xyz);
	ALBEDO = deep_color;
	ROUGHNESS = roughness;
	SPECULAR = 0.5;
	METALLIC = 0.0;
}
