// T006 venue sky: a CC0 Poly Haven HDRI (equirectangular) graded per venue: exposure,
// saturation, overall tint, extra tint toward the horizon, optional procedural stars.
// Used both as the visible background (outdoor venues) and for ambient/reflections.
// No TIME here on purpose: a time-dependent sky would re-bake radiance every frame.
shader_type sky;

uniform sampler2D pano : filter_linear, repeat_enable;
uniform float exposure = 1.0;
uniform float saturation = 1.0;
uniform vec3 tint : source_color = vec3(1.0);
uniform vec3 horizon_tint : source_color = vec3(1.0);
uniform float rotation = 0.0; // 0..1 of a turn
uniform float stars = 0.0;
// Radiance (ambient + reflections) can be scaled and clamped separately from the visible
// background, so a bright HDRI sun does not wash out the glossy table top.
uniform float radiance_scale = 1.0;
uniform float radiance_clamp = 64.0;

float hash13(vec3 p3) {
	p3 = fract(p3 * 0.1031);
	p3 += dot(p3, p3.zyx + 31.32);
	return fract((p3.x + p3.y) * p3.z);
}

void sky() {
	vec3 d = normalize(EYEDIR);
	float u = atan(d.x, -d.z) / 6.2831853 + 0.5 + rotation;
	float v = acos(clamp(d.y, -1.0, 1.0)) / 3.1415927;
	vec3 c = texture(pano, vec2(u, v)).rgb * exposure;
	float l = dot(c, vec3(0.2126, 0.7152, 0.0722));
	c = max(mix(vec3(l), c, saturation), vec3(0.0));
	float hz = 1.0 - smoothstep(0.0, 0.35, abs(d.y));
	c *= tint * mix(vec3(1.0), horizon_tint, hz);
	if (stars > 0.0 && d.y > 0.05 && AT_CUBEMAP_PASS == false) {
		vec3 cell = floor(d * 380.0);
		float h = hash13(cell);
		float s = smoothstep(0.9975, 1.0, h) * smoothstep(0.05, 0.3, d.y);
		c += vec3(0.85, 0.9, 1.0) * s * stars * (0.4 + 0.6 * fract(h * 91.7));
	}
	if (AT_CUBEMAP_PASS) {
		c = min(c * radiance_scale, vec3(radiance_clamp));
	}
	COLOR = c;
}
