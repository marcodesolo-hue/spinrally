// T006 fake stage-light beam: open cone mesh, additive, soft edges (view-angle fade) and a
// falloff along its length (UV.y: 0 at the fixture, 1 at the floor). Cheap stand-in for
// volumetrics; never drawn into shadows.
shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded, shadows_disabled;

uniform vec3 beam_color : source_color = vec3(1.0, 0.95, 0.85);
uniform float intensity = 0.12;

void fragment() {
	float facing = abs(dot(normalize(NORMAL), normalize(VIEW)));
	float edge = pow(facing, 2.0);
	float along = mix(1.0, 0.15, UV.y);
	ALBEDO = beam_color * intensity * edge * along;
}
