// T006 venue floor: one big plane, world-space UVs. Court rectangle in a saturated venue colour
// (texture detail shows faintly through the paint), white court line, optional border band
// (solid / checker / stripes), textured surround that falls off darker away from the court.
// Surround patterns: 1 = arcade-carpet confetti, 2 = wet patches (low roughness puddles).
// No text is ever drawn on the floor (PLAN section 2).
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back;

uniform sampler2D detail_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D detail_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D detail_rough : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float tex_metres = 2.0;
uniform float tex_mean_lum = 0.3;

uniform vec3 outer_color : source_color = vec3(0.5);
uniform float outer_saturation = 1.0;
uniform float outer_roughness = 0.35;
uniform float outer_normal = 0.6;
uniform vec3 court_color : source_color = vec3(0.35, 0.2, 0.9);
uniform float court_detail = 0.15;
uniform float court_roughness = 0.18;
uniform float court_normal = 0.25;
uniform vec2 court_half = vec2(3.1, 6.0);
uniform vec3 line_color : source_color = vec3(1.0);
uniform float line_width = 0.05;
uniform float line_emission = 0.0;
uniform vec3 border_color : source_color = vec3(1.0, 0.8, 0.25);
uniform vec3 border_color_2 : source_color = vec3(0.0);
uniform float border_width = 0.0;
uniform float border_emission = 0.0;
uniform int border_mode = 0;
uniform int outer_pattern = 0;
uniform vec3 confetti_a : source_color = vec3(0.7, 1.0, 0.2);
uniform vec3 confetti_b : source_color = vec3(0.55, 0.17, 0.9);
uniform vec3 confetti_c : source_color = vec3(0.1, 0.9, 1.0);
// Court emblem (no text, PLAN section 2): 0 none, 1 rings + rays (dome), 2 sunburst
// (boardwalk), 3 snowflake (lodge), 4 neon grid (rooftop), 5 pixel checker (arcade).
uniform int emblem_mode = 0;
uniform vec3 emblem_color : source_color = vec3(1.0);
uniform float emblem_strength = 0.12;
uniform float emblem_emission = 0.0;
uniform float vignette = 0.55;
uniform float vignette_start = 0.6;
uniform float vignette_end = 9.0;

varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash12(i), hash12(i + vec2(1, 0)), u.x), mix(hash12(i + vec2(0, 1)), hash12(i + vec2(1, 1)), u.x), u.y);
}

// anti-aliased step for procedural edges
float aastep(float edge, float x) {
	float w = max(fwidth(x), 1e-4) * 0.75;
	return smoothstep(edge - w, edge + w, x);
}

// Arcade carpet: per 0.7 m cell a random neon shape (ring, triangle, zigzag, dot).
vec4 confetti(vec2 p) {
	float cell = 0.7;
	vec2 id = floor(p / cell);
	vec2 f = fract(p / cell) - 0.5;
	float h = hash12(id);
	float h2 = hash12(id + 17.3);
	vec2 off = (vec2(hash12(id + 3.1), hash12(id + 7.7)) - 0.5) * 0.35;
	vec2 q = f - off;
	float ang = h2 * 6.2832;
	q = mat2(vec2(cos(ang), sin(ang)), vec2(-sin(ang), cos(ang))) * q;
	float m = 0.0;
	if (h < 0.3) {
		float r = length(q);
		m = aastep(0.11, r) * (1.0 - aastep(0.16, r));
	} else if (h < 0.55) {
		vec2 a = abs(q);
		float tri = max(a.x * 0.866 + q.y * 0.5, -q.y);
		m = aastep(0.07, tri) * (1.0 - aastep(0.11, tri));
	} else if (h < 0.8) {
		float z = abs(q.y - 0.06 * sin(q.x * 40.0));
		m = (1.0 - aastep(0.022, z)) * (1.0 - aastep(0.2, abs(q.x)));
	} else {
		m = 1.0 - aastep(0.05, length(q));
	}
	vec3 c = h2 < 0.33 ? confetti_a : (h2 < 0.66 ? confetti_b : confetti_c);
	return vec4(c, m);
}

float emblem(vec2 p) {
	float r = length(p);
	float ang = atan(p.y, p.x);
	float m = 0.0;
	if (emblem_mode == 1) {
		m += aastep(2.12, r) * (1.0 - aastep(2.2, r));
		m += aastep(2.5, r) * (1.0 - aastep(2.66, r));
		float rays = aastep(0.5, fract(ang / 6.2832 * 16.0));
		m += rays * aastep(0.9, r) * (1.0 - aastep(2.05, r)) * 0.6;
	} else if (emblem_mode == 2) {
		float rays = aastep(0.5, fract(ang / 6.2832 * 28.0));
		m += rays * aastep(1.0, r) * (1.0 - smoothstep(2.4, 3.4, r));
		m += aastep(0.85, r) * (1.0 - aastep(1.0, r));
	} else if (emblem_mode == 3) {
		float a6 = mod(ang + 3.14159, 1.0472) - 0.5236;
		vec2 q = r * vec2(cos(a6), sin(a6));
		float arm = (1.0 - aastep(0.07, abs(q.y))) * (1.0 - aastep(2.3, q.x));
		vec2 br = vec2(q.x - 1.5, abs(q.y));
		float twig = (1.0 - aastep(0.05, abs(br.x * 0.6 - br.y * 0.8 + 0.0))) * step(0.0, br.x) * (1.0 - aastep(0.55, br.x + br.y));
		vec2 br2 = vec2(q.x - 0.9, abs(q.y));
		float twig2 = (1.0 - aastep(0.05, abs(br2.x * 0.6 - br2.y * 0.8))) * step(0.0, br2.x) * (1.0 - aastep(0.4, br2.x + br2.y));
		m += max(max(arm, twig), twig2);
		m += aastep(2.55, r) * (1.0 - aastep(2.63, r));
	} else if (emblem_mode == 4) {
		vec2 g = abs(fract(p / 0.9) - 0.5);
		m += 1.0 - aastep(0.018, min(g.x, g.y) - 0.0);
		m *= 1.0 - smoothstep(1.5, 5.5, abs(p.y));
	} else if (emblem_mode == 5) {
		vec2 c = floor(p / 0.45);
		m += mod(c.x + c.y, 2.0) * (1.0 - smoothstep(1.8, 3.2, r)) * 0.8;
		m += aastep(2.7, r) * (1.0 - aastep(2.9, r));
	}
	return clamp(m, 0.0, 1.0);
}

void fragment() {
	vec2 p = wpos.xz;
	vec2 uv = p / tex_metres;
	vec3 tex = texture(detail_albedo, uv).rgb;
	float tl = dot(tex, vec3(0.299, 0.587, 0.114));
	vec3 nrm = texture(detail_normal, uv).rgb;
	float trough = texture(detail_rough, uv).r;

	// signed distance to the court rectangle (negative inside)
	vec2 dq = abs(p) - court_half;
	float sd = length(max(dq, 0.0)) + min(max(dq.x, dq.y), 0.0);

	// surround
	vec3 outer = mix(vec3(tl), tex, outer_saturation) * outer_color * 2.0;
	float rough = mix(outer_roughness, trough, 0.35);
	float nstr = outer_normal;
	vec3 emi = vec3(0.0);
	if (outer_pattern == 1) {
		vec4 cf = confetti(p);
		float outside = aastep(0.0, sd);
		outer = mix(outer, cf.rgb * 0.8, cf.a);
		emi += cf.rgb * cf.a * 0.35 * outside;
	} else if (outer_pattern == 2) {
		float wet = smoothstep(0.52, 0.62, vnoise(p * 0.35) * 0.7 + vnoise(p * 1.3) * 0.3);
		rough = mix(rough, 0.04, wet);
		outer *= mix(1.0, 0.55, wet);
		nstr *= mix(1.0, 0.1, wet);
	}
	float fall = mix(1.0, vignette, smoothstep(vignette_start, vignette_end, max(sd, 0.0)));
	outer *= fall;

	// court paint
	vec3 court = court_color * mix(1.0, clamp(tl / tex_mean_lum, 0.4, 1.8), court_detail);
	float in_court = 1.0 - aastep(0.0, sd);
	if (emblem_mode > 0) {
		float em = emblem(p) * emblem_strength;
		court = mix(court, emblem_color, em);
		emi += emblem_color * em * emblem_emission * in_court;
	}
	vec3 col = mix(outer, court, in_court);
	rough = mix(rough, mix(court_roughness, trough, 0.15), in_court);
	nstr = mix(nstr, court_normal, in_court);

	// border band just outside the court line
	if (border_width > 0.0) {
		float in_border = aastep(0.0, sd) * (1.0 - aastep(border_width, sd));
		vec3 bc = border_color;
		if (border_mode == 1) {
			vec2 c = floor(p / 0.4);
			float chk = mod(c.x + c.y, 2.0);
			bc = mix(border_color, border_color_2, chk);
		} else if (border_mode == 2) {
			float s = fract((p.x + p.y) / 0.5);
			bc = mix(border_color, border_color_2, aastep(0.5, s));
		}
		bc *= mix(1.0, clamp(tl / tex_mean_lum, 0.6, 1.4), 0.3);
		col = mix(col, bc, in_border);
		emi += bc * border_emission * in_border;
		rough = mix(rough, 0.25, in_border);
		nstr = mix(nstr, 0.15, in_border);
	}

	// court line, centred on the court edge, inside
	float in_line = aastep(-line_width, sd) * (1.0 - aastep(0.0, sd));
	col = mix(col, line_color, in_line);
	emi += line_color * line_emission * in_line;
	rough = mix(rough, 0.3, in_line);

	ALBEDO = col;
	ROUGHNESS = clamp(rough, 0.02, 1.0);
	SPECULAR = 0.5;
	NORMAL_MAP = nrm;
	NORMAL_MAP_DEPTH = nstr;
	EMISSION = emi;
}
