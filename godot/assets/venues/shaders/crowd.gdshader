// T006 crowd: MultiMesh of floating fan paddles (tools/blender/venue_props.py fan_paddle).
// User decision 2026-12-10: no characters or figures anywhere, so the "spectators" are the
// paddles themselves, hovering over the seats like the floating-bat players.
// Parts by floor(UV.x): 0 face (INSTANCE_CUSTOM.rgb, linear), 1 rim, 2 handle, 3 ball emblem.
// UV.y = normalised height (0 handle end .. 1 top). INSTANCE_CUSTOM.a = random 0..1 per paddle.
// `excitement` (0..1, venue.gd set_excitement): calm = slow hover; excited = fast bouncing,
// big side-to-side waves and the odd full spin.
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled;

uniform float excitement : hint_range(0.0, 1.0) = 0.25;
uniform vec3 rim : source_color = vec3(0.95, 0.95, 1.0);
uniform vec3 handle : source_color = vec3(0.55, 0.36, 0.2);
uniform float face_glow = 0.12;
uniform vec3 rim_light : source_color = vec3(0.4, 0.3, 1.0);
uniform float rim_strength = 0.3;

varying vec4 v_custom;

void vertex() {
	v_custom = INSTANCE_CUSTOM;
	float r = INSTANCE_CUSTOM.a;
	float r2 = fract(r * 13.17);
	float r3 = fract(r * 71.31);
	float ex = excitement;
	float ph = r * 6.2832;
	float speed = 1.2 + 6.0 * ex * (0.7 + 0.6 * r2);
	// wave: tilt left/right around the handle end
	float keen = clamp(ex * 1.5 - 0.35 + r3 * 0.7, 0.0, 1.0);
	float wave = sin(TIME * speed * 0.7 + ph) * (0.06 + 0.55 * keen);
	float c = cos(wave), s = sin(wave);
	vec3 v = VERTEX;
	v = vec3(v.x * c - v.y * s, v.x * s + v.y * c, v.z);
	vec3 n = vec3(NORMAL.x * c - NORMAL.y * s, NORMAL.x * s + NORMAL.y * c, NORMAL.z);
	// occasional spin about the vertical axis when excited
	float spin = smoothstep(0.92, 1.0, sin(TIME * 0.9 + ph * 3.0)) * step(0.5, r2) * ex * 6.2832;
	float cs = cos(spin), ss = sin(spin);
	v = vec3(v.x * cs + v.z * ss, v.y, -v.x * ss + v.z * cs);
	n = vec3(n.x * cs + n.z * ss, n.y, -n.x * ss + n.z * cs);
	// bounce
	float bob = (0.015 + 0.16 * ex * (0.4 + 0.6 * r2)) * abs(sin(TIME * speed + ph));
	v.y += bob + 0.03 * sin(TIME * 0.8 + ph);
	VERTEX = v;
	NORMAL = n;
}

void fragment() {
	int part = clamp(int(floor(UV.x + 0.0005)), 0, 3);
	vec3 col;
	float glow = 0.0;
	if (part == 0) {
		col = v_custom.rgb;
		glow = face_glow;
	} else if (part == 1) {
		col = rim;
	} else if (part == 2) {
		col = handle;
	} else {
		col = vec3(0.97);
		glow = 0.1;
	}
	ALBEDO = col;
	ROUGHNESS = part == 0 ? 0.45 : 0.6;
	float fres = pow(1.0 - clamp(abs(dot(NORMAL, VIEW)), 0.0, 1.0), 3.0);
	EMISSION = col * glow + rim_light * fres * rim_strength;
}
