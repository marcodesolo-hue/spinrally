// T006 LED barrier boards and apron strip: the banner atlas glows (emission), with a faint
// LED pixel grid that fades out with distance so it never shimmers, and a glossy cover sheet
// that still catches the venue lights.
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back;

uniform sampler2D atlas : source_color, filter_linear_mipmap_anisotropic;
uniform float energy = 1.6;
uniform float led_pitch = 220.0; // LED cells per atlas-width unit of U
uniform float led_strength = 0.22;
uniform float scroll = 0.0; // reserved for T008 (animated boards)

void fragment() {
	vec2 uv = UV;
	vec3 c = texture(atlas, uv).rgb;
	// LED grid: dark gaps between cells, faded by screen-space density
	vec2 g = uv * vec2(led_pitch, led_pitch * 0.5);
	vec2 fw = fwidth(g);
	float fade = 1.0 - smoothstep(0.25, 0.6, max(fw.x, fw.y));
	vec2 f = abs(fract(g) - 0.5);
	float cellmask = smoothstep(0.5, 0.36, max(f.x, f.y));
	float led = mix(1.0, mix(1.0 - led_strength, 1.0, cellmask), fade);
	ALBEDO = c * 0.12;
	EMISSION = c * energy * led;
	ROUGHNESS = 0.22;
	SPECULAR = 0.4;
}
