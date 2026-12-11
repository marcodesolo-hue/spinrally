shader_type spatial;
// T008 hit FX: every spark, ring and puff is one instance of a unit quad in a single
// MultiMesh (scripts/fx/hit_fx.gd), so all hit effects together are one draw call.
// Per instance: COLOR = colour * alpha (alpha already faded by age in the script);
// INSTANCE_CUSTOM.x = kind (0 spark streak, 1 ring, 2 soft disc), .y = ring band
// thickness (fraction of the radius), .z = core whiteness.
render_mode unshaded, blend_premul_alpha, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

uniform float intensity = 1.4;
// Premultiplied blend used as additive light with a small floor (see ribbon.gdshader).
uniform float cover = 0.3;

varying vec4 v_custom;

void vertex() {
	v_custom = INSTANCE_CUSTOM;
}

// Colours arrive as sRGB palette values (UiPalette); unshaded ALBEDO is linear.
vec3 to_linear(vec3 c) {
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
}

void fragment() {
	vec2 q = UV * 2.0 - 1.0;
	float kind = v_custom.x;
	float shape = 0.0;
	float hot = 0.0;
	if (kind < 0.5) {
		// Spark streak along local X: head at UV.x = 1, soft round tail.
		float across = 1.0 - abs(q.y);
		float along = UV.x;
		shape = smoothstep(0.0, 0.7, across) * smoothstep(0.0, 0.35, along);
		hot = pow(across, 4.0) * along;
	} else if (kind < 1.5) {
		// Ring: band at r = 1 - th/2 .. 1, open centre (never covers the ball).
		float r = length(q);
		float th = max(v_custom.y, 0.02);
		float mid = 1.0 - th * 0.5;
		shape = 1.0 - smoothstep(0.0, th * 0.5, abs(r - mid));
		hot = shape * shape;
	} else {
		// Soft disc (puff / dust).
		float r = length(q);
		shape = pow(clamp(1.0 - r * r, 0.0, 1.0), 2.0);
		hot = shape * 0.3;
	}
	vec3 c = mix(to_linear(COLOR.rgb), vec3(1.0), clamp(hot * v_custom.z, 0.0, 1.0));
	float a = clamp(shape * COLOR.a, 0.0, 1.0);
	ALBEDO = c * intensity * a;
	ALPHA = a * cover;
}
