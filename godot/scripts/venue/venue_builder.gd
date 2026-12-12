extends RefCounted
## T006: builds a complete venue under a root Node3D from a VenueDef (venue_def.gd).
## Common pieces live here (environment, key/fill/rim lights, floor, table + net in the venue
## palette, LED barrier boards, apron strip, crowd MultiMesh, reflection probe); the per-theme
## set dressing is in venue_themes.gd and uses the helper API below (batches, props, crowd rows).
##
## Draw-call strategy (brief: <= 120 on Medium): every family of static pieces that share a
## material goes into one MeshBatch surface; repeated props are MultiMeshes of single-surface
## meshes (tools/blender/venue_props.py); only the table, net and ball cast shadows.
##
## Layout (metres, table centre at the origin, +Z toward the player):
##   barriers at x = +-BX, z = +-BZ, height BH; court paint inside (def.court_half).

const MeshBatch := preload("res://scripts/venue/mesh_batch.gd")
const Themes := preload("res://scripts/venue/venue_themes.gd")

const SH_FLOOR := preload("res://assets/venues/shaders/venue_floor.gdshader")
const SH_BANNER := preload("res://assets/venues/shaders/banner.gdshader")
const SH_PROP := preload("res://assets/venues/shaders/prop_parts.gdshader")
const SH_CROWD := preload("res://assets/venues/shaders/crowd.gdshader")
const SH_SKY := preload("res://assets/venues/shaders/sky_hdri.gdshader")
const SH_CONE := preload("res://assets/venues/shaders/light_cone.gdshader")

const TABLE_GLB := "res://assets/models/table.glb"
const NET_GLB := "res://assets/models/net.glb"
const PROP_DIR := "res://assets/venues/"
const TEX_DIR := "res://assets/textures/venues/"

const BX := 4.8
const BZ := 7.2
## T010: 0.82 -> 0.66 m. The far boards filled the middle of the play view (11.4 % of the screen
## height right above the far table edge); lower boards leave the table and the opponent's bat
## dominating, with the stands / skyline above them (top ~20 % of the screen).
const BH := 0.66
## Banner face height (m) on a board; its width follows the atlas row's 8:1 aspect so the venue
## name is not stretched (the rest of the board is the dark frame).
const FACE_H := 0.48
const BOARD_LEN := 4.8

## Banner atlas rows (tools/blender/venue_banners.py): uv rects of the 2048 x 1024 atlas.
const ROW_NAME := Rect2(0.0, 0.0, 1.0, 0.25)
const ROW_BRAND := Rect2(0.0, 0.25, 1.0, 0.25)
const ROW_TAG := Rect2(0.0, 0.5, 1.0, 0.25)
const ROW_APRON := Rect2(0.0, 0.75, 1.0, 0.125)
const ROW_RIBBON := Rect2(0.0, 0.875, 1.0, 0.125)

## T015 name board on the table's end panels (tools/blender/table.py: panel face at
## y = HL - 0.16 - 0.0375 + 0.012 + 0.014, board 1.152 x 0.18 m centred at z 0.5475).
const NAME_PANEL_SIZE := Vector2(1.152, 0.18)
const NAME_PANEL_Y := 0.5475
const NAME_PANEL_Z := 1.1985 + 0.001
const NAME_PANEL_GLOW := 0.55
## TableSlab (the thick edge under the white line and the trim) = the top's colour, darkened.
const SLAB_DARKEN := 0.6
const SLAB_GLOW := 0.4
## The white legs stand in the top's shadow: a little self-light keeps them white.
const LEG_GLOW := 0.18

var root: Node3D
var d: Resource
var rng := RandomNumberGenerator.new()
var quality_high := false

var table: Node3D
var net: Node3D
var key_light: SpotLight3D
var environment: Environment
var crowd: MultiMeshInstance3D
var crowd_material: ShaderMaterial
var banner_material: ShaderMaterial
var name_panel_material: ShaderMaterial
var floor_mi: MeshInstance3D

var _crowd_xf: Array[Transform3D] = []
var _crowd_custom: Array[Color] = []
var _batches := {}   # key -> [MeshBatch, Material, shadows]
var _mesh_cache := {}


func _init(p_root: Node3D, p_def: Resource, p_quality_high := false) -> void:
	root = p_root
	d = p_def
	quality_high = p_quality_high
	rng.seed = hash(d.id)


func build() -> void:
	_environment()
	_lights()
	_floor()
	_table_and_net()
	_barriers()
	var themes = Themes.new()
	var fn: String = "build_" + d.theme
	if themes.has_method(fn):
		themes.call(fn, self)
	else:
		push_warning("venue_builder: no theme '%s'" % d.theme)
	_flush_batches()
	_crowd_commit()
	_probe()


# ------------------------------------------------------------------ helpers (theme API)

func node(name: String, parent: Node = null) -> Node3D:
	var n := Node3D.new()
	n.name = name
	(parent if parent else root).add_child(n)
	return n


func lin(c: Color) -> Color:
	return c.srgb_to_linear()


## StandardMaterial3D taking its colour from vertex colours (MeshBatch), optional textures.
func std_material(rough := 0.6, metal := 0.0, emission := 0.0, tex := "", tex_metres := 1.0,
		normal_scale := 1.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	m.roughness = rough
	m.metallic = metal
	if emission > 0.0:
		m.emission_enabled = true
		m.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY
		m.emission = Color.WHITE
		m.emission_energy_multiplier = emission
		m.emission_on_uv2 = false
	if tex != "":
		m.albedo_texture = load(TEX_DIR + tex + "_diff_1k.jpg")
		m.normal_enabled = true
		m.normal_texture = load(TEX_DIR + tex + "_nor_gl_1k.jpg")
		m.normal_scale = normal_scale
		m.roughness_texture = load(TEX_DIR + tex + "_rough_1k.jpg")
		m.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
		m.uv1_scale = Vector3(1.0 / tex_metres, 1.0 / tex_metres, 1.0)
		m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return m


## Emissive vertex-colour material (neon tubes, bulbs, LED strips). Unshaded keeps them cheap
## and exactly the palette colour.
func glow_material(energy := 2.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	m.emission_enabled = true
	m.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY
	m.emission = Color.WHITE
	m.emission_energy_multiplier = energy
	m.roughness = 0.4
	return m


## Returns the MeshBatch for `key`, creating it with `material` on first use. All batches are
## committed as one MeshInstance3D each at the end of build().
func batch(key: String, material: Material = null, shadows := false) -> MeshBatch:
	if not _batches.has(key):
		_batches[key] = [MeshBatch.new(), material, shadows]
	return _batches[key][0]


func _flush_batches() -> void:
	var holder := node("Static")
	for key in _batches:
		var e: Array = _batches[key]
		var mi: MeshInstance3D = e[0].commit(key, e[1], e[2])
		if mi:
			holder.add_child(mi)


## Single-surface prop mesh exported by venue_props.py.
func prop_mesh(name: String) -> Mesh:
	if _mesh_cache.has(name):
		return _mesh_cache[name]
	var scene: PackedScene = load(PROP_DIR + name + ".glb")
	var inst := scene.instantiate()
	var mesh: Mesh = null
	for mi in inst.find_children("*", "MeshInstance3D", true, false):
		mesh = (mi as MeshInstance3D).mesh
		break
	inst.free()
	_mesh_cache[name] = mesh
	return mesh


## Material for prop_parts.gdshader. colors: sRGB Colors per part; emission/rough/metal arrays.
func prop_material(colors: Array, emission: Array = [], rough: Array = [], metal: Array = [],
		tint_part := -1, glow_part := -1, screen_part := -1) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = SH_PROP
	var pc: Array[Vector4] = []
	var pe: Array[float] = []
	var pr: Array[float] = []
	var pm: Array[float] = []
	for i in 8:
		var c: Color = colors[i] if i < colors.size() else Color.GRAY
		var l := c.srgb_to_linear()
		pc.append(Vector4(l.r, l.g, l.b, 1.0))
		pe.append(emission[i] if i < emission.size() else 0.0)
		pr.append(rough[i] if i < rough.size() else 0.6)
		pm.append(metal[i] if i < metal.size() else 0.0)
	m.set_shader_parameter("part_color", pc)
	m.set_shader_parameter("part_emission", pe)
	m.set_shader_parameter("part_rough", pr)
	m.set_shader_parameter("part_metal", pm)
	m.set_shader_parameter("tint_part", tint_part)
	m.set_shader_parameter("glow_part", glow_part)
	m.set_shader_parameter("screen_part", screen_part)
	return m


## MultiMesh of a prop. customs: optional per-instance Color (rgb sRGB tint, a = random).
func props(name: String, mesh: Mesh, xforms: Array, material: Material, customs: Array = [],
		shadows := false) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = mesh
	mm.instance_count = xforms.size()
	for i in xforms.size():
		mm.set_instance_transform(i, xforms[i])
		var c: Color = customs[i] if i < customs.size() else Color(0, 0, 0, 0)
		if c.a > 0.0:
			var l := Color(c.r, c.g, c.b).srgb_to_linear()
			c = Color(l.r, l.g, l.b, c.a)
		mm.set_instance_custom_data(i, c)
	var mmi := MultiMeshInstance3D.new()
	mmi.name = name
	mmi.multimesh = mm
	mmi.material_override = material
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows \
			else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mmi)
	return mmi


## Transform facing `target` horizontally (the prop's front is +Z), uniform scale.
func facing(pos: Vector3, target: Vector3, scale := 1.0) -> Transform3D:
	var dir := Vector3(target.x - pos.x, 0.0, target.z - pos.z)
	var b := Basis()
	if dir.length() > 1e-3:
		b = Basis.looking_at(dir.normalized(), Vector3.UP, true)
	return Transform3D(b.scaled(Vector3.ONE * scale), pos)


## Adds crowd "spectators" along a->b (floor height y taken from a/b): floating fan paddles
## (user decision 2026-12-10: no figures anywhere), every `spacing` metres with probability
## `density` (scaled by def.crowd_density), facing the table, hovering over the row.
func crowd_row(a: Vector3, b: Vector3, spacing := 0.62, density := 1.0, seated := false,
		target := Vector3(0, 1.0, 0)) -> void:
	var n := int(a.distance_to(b) / spacing)
	var shirts: PackedColorArray = d.crowd_shirts
	for i in n + 1:
		if rng.randf() > density * d.crowd_density:
			continue
		var t := (i + rng.randf_range(-0.25, 0.25)) / float(maxi(n, 1))
		var p := a.lerp(b, clampf(t, 0.0, 1.0))
		p += Vector3(rng.randf_range(-0.06, 0.06), 0.0, rng.randf_range(-0.1, 0.1))
		p.y += (0.45 if seated else 0.85) + rng.randf_range(-0.08, 0.12)
		var s := rng.randf_range(0.9, 1.1)
		var xf := facing(p, target + Vector3(rng.randf_range(-2.0, 2.0), 0, 0), s)
		xf.basis = xf.basis * Basis(Vector3.RIGHT, -0.12) * Basis(Vector3.BACK, rng.randf_range(-0.12, 0.12))
		_crowd_xf.append(xf)
		var c: Color = shirts[rng.randi() % shirts.size()]
		c = c.darkened(rng.randf_range(0.0, 0.2))
		_crowd_custom.append(Color(c.r, c.g, c.b, rng.randf_range(0.01, 1.0)))


func crowd_count() -> int:
	return _crowd_xf.size()


func _crowd_commit() -> void:
	crowd_material = ShaderMaterial.new()
	crowd_material.shader = SH_CROWD
	crowd_material.set_shader_parameter("excitement", d.crowd_excitement)
	crowd_material.set_shader_parameter("rim_light", d.color_a)
	if _crowd_xf.is_empty():
		return
	crowd = props("Crowd", prop_mesh("fan_paddle"), _crowd_xf, crowd_material, [])
	var mm := crowd.multimesh
	for i in _crowd_custom.size():
		var c := _crowd_custom[i]
		var l := Color(c.r, c.g, c.b).srgb_to_linear()
		mm.set_instance_custom_data(i, Color(l.r, l.g, l.b, c.a))


## Open cone beam (light_cone.gdshader) from `from` toward `to`.
func light_cone(from: Vector3, to: Vector3, r_top: float, r_bottom: float, color: Color,
		intensity := 0.1) -> MeshInstance3D:
	var cm := CylinderMesh.new()
	var length := from.distance_to(to)
	cm.top_radius = r_top
	cm.bottom_radius = r_bottom
	cm.height = length
	cm.cap_top = false
	cm.cap_bottom = false
	cm.radial_segments = 20
	cm.rings = 1
	var m := ShaderMaterial.new()
	m.shader = SH_CONE
	m.set_shader_parameter("beam_color", color)
	m.set_shader_parameter("intensity", intensity)
	var mi := MeshInstance3D.new()
	mi.name = "Beam"
	mi.mesh = cm
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var dir := (to - from).normalized()
	var mid := (from + to) * 0.5
	# CylinderMesh is along +Y with the top at +Y: point +Y back toward `from`.
	var up := -dir
	var ref := Vector3.FORWARD if absf(up.dot(Vector3.FORWARD)) < 0.95 else Vector3.RIGHT
	var x := up.cross(ref).normalized()
	var z := x.cross(up).normalized()
	mi.transform = Transform3D(Basis(x, up, z), mid)
	root.add_child(mi)
	return mi


func spot(name: String, pos: Vector3, target: Vector3, color: Color, energy: float, angle: float,
		range_m: float, shadows := false) -> SpotLight3D:
	var l := SpotLight3D.new()
	l.name = name
	l.light_color = color
	l.light_energy = energy
	l.spot_angle = angle
	l.spot_range = range_m
	l.spot_attenuation = 0.8
	l.spot_angle_attenuation = 1.5
	l.shadow_enabled = shadows
	root.add_child(l)
	l.look_at_from_position(pos, target, Vector3.UP if absf((target - pos).normalized().y) < 0.99 else Vector3.FORWARD)
	return l


func omni(name: String, pos: Vector3, color: Color, energy: float, range_m: float) -> OmniLight3D:
	var l := OmniLight3D.new()
	l.name = name
	l.position = pos
	l.light_color = color
	l.light_energy = energy
	l.omni_range = range_m
	l.omni_attenuation = 1.2
	l.shadow_enabled = false
	root.add_child(l)
	return l


# ------------------------------------------------------------------ environment and lights

func _environment() -> void:
	var env := Environment.new()
	environment = env
	var sky := Sky.new()
	var sm := ShaderMaterial.new()
	sm.shader = SH_SKY
	if d.hdri != "":
		sm.set_shader_parameter("pano", load(d.hdri))
	sm.set_shader_parameter("exposure", d.sky_exposure)
	sm.set_shader_parameter("saturation", d.sky_saturation)
	sm.set_shader_parameter("tint", d.sky_tint)
	sm.set_shader_parameter("horizon_tint", d.sky_horizon_tint)
	sm.set_shader_parameter("rotation", d.sky_rotation)
	sm.set_shader_parameter("stars", d.sky_stars)
	sm.set_shader_parameter("radiance_scale", d.sky_radiance_scale)
	sm.set_shader_parameter("radiance_clamp", d.sky_radiance_clamp)
	sky.sky_material = sm
	sky.radiance_size = Sky.RADIANCE_SIZE_256
	sky.process_mode = Sky.PROCESS_MODE_QUALITY
	env.sky = sky
	if d.outdoor:
		env.background_mode = Environment.BG_SKY
	else:
		env.background_mode = Environment.BG_COLOR
		env.background_color = d.background_color
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_color = d.ambient_color
	env.ambient_light_energy = d.ambient_energy
	env.ambient_light_sky_contribution = d.ambient_sky_contribution
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = d.tonemap_exposure
	env.tonemap_white = d.tonemap_white
	env.fog_enabled = d.fog_density > 0.0
	env.fog_light_color = d.fog_color
	env.fog_density = d.fog_density
	env.fog_sky_affect = 0.0 if d.outdoor else 1.0
	env.fog_aerial_perspective = 0.0
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.08
	env.adjustment_contrast = 1.04
	_apply_quality(env)
	var we := WorldEnvironment.new()
	we.name = "WorldEnvironment"
	we.environment = env
	root.add_child(we)


## Medium: no SSR, no glow (PLAN section 6). High: SSR on the glossy floor + soft glow.
func _apply_quality(env: Environment) -> void:
	env.ssr_enabled = quality_high
	env.ssr_max_steps = 48
	env.ssr_fade_in = 0.15
	env.ssr_fade_out = 2.0
	env.glow_enabled = quality_high
	env.glow_intensity = 0.6
	env.glow_strength = 0.9
	env.glow_bloom = 0.02
	env.glow_hdr_threshold = 1.1
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
	if quality_high:
		env.ssao_enabled = true
		env.ssao_radius = 0.6
		env.ssao_intensity = 1.2
	else:
		env.ssao_enabled = false


func set_quality_high(on: bool) -> void:
	quality_high = on
	if environment:
		_apply_quality(environment)
	if key_light:
		key_light.shadow_blur = 1.5 if on else 1.0


func _lights() -> void:
	var lights := node("Lights")
	key_light = SpotLight3D.new()
	key_light.name = "KeySpot"
	key_light.light_color = d.key_color
	key_light.light_energy = d.key_energy
	key_light.spot_angle = d.key_angle
	key_light.spot_range = d.key_height + 4.0
	key_light.spot_attenuation = 0.35
	key_light.spot_angle_attenuation = 0.9
	key_light.shadow_enabled = true
	key_light.shadow_bias = 0.03
	key_light.shadow_normal_bias = 0.6
	key_light.shadow_blur = 1.0
	key_light.light_specular = 0.6
	lights.add_child(key_light)
	key_light.look_at_from_position(Vector3(0, d.key_height, 0.4), Vector3(0, 0, 0.1), Vector3.FORWARD)
	var fill := DirectionalLight3D.new()
	fill.name = "Fill"
	fill.light_color = d.fill_color
	fill.light_energy = d.fill_energy
	fill.light_specular = 0.0
	fill.shadow_enabled = false
	lights.add_child(fill)
	fill.look_at_from_position(Vector3(0, 6, 6), Vector3(0, 0, -2), Vector3.UP)
	if d.rim_energy > 0.0:
		var rl := spot("RimLeft", Vector3(-BX - 1.5, 5.5, -BZ - 1.0), Vector3(-0.5, 0.0, -1.0), d.rim_left_color,
				d.rim_energy, 32.0, 16.0)
		var rr := spot("RimRight", Vector3(BX + 1.5, 5.5, -BZ - 1.0), Vector3(0.5, 0.0, -1.0), d.rim_right_color,
				d.rim_energy, 32.0, 16.0)
		# rims light the stands and the bat edges; their highlight in the glossy court read as
		# stray white blobs in the bottom corners of the play view, so keep specular low
		rl.light_specular = 0.15
		rr.light_specular = 0.15
		rl.reparent(lights)
		rr.reparent(lights)


# ------------------------------------------------------------------ floor

func _floor() -> void:
	var m := ShaderMaterial.new()
	m.shader = SH_FLOOR
	var t: String = d.floor_texture
	m.set_shader_parameter("detail_albedo", load(TEX_DIR + t + "_diff_1k.jpg"))
	m.set_shader_parameter("detail_normal", load(TEX_DIR + t + "_nor_gl_1k.jpg"))
	m.set_shader_parameter("detail_rough", load(TEX_DIR + t + "_rough_1k.jpg"))
	m.set_shader_parameter("tex_metres", d.floor_tex_metres)
	m.set_shader_parameter("outer_color", d.outer_color)
	m.set_shader_parameter("outer_saturation", d.outer_tex_saturation)
	m.set_shader_parameter("outer_roughness", d.outer_roughness)
	m.set_shader_parameter("outer_normal", d.outer_normal)
	m.set_shader_parameter("court_color", d.court_color)
	m.set_shader_parameter("court_detail", d.court_detail)
	m.set_shader_parameter("court_roughness", d.court_roughness)
	m.set_shader_parameter("court_normal", d.court_normal)
	m.set_shader_parameter("court_half", d.court_half)
	m.set_shader_parameter("line_color", d.line_color)
	m.set_shader_parameter("line_width", d.line_width)
	m.set_shader_parameter("line_emission", d.line_emission)
	m.set_shader_parameter("border_color", d.border_color)
	m.set_shader_parameter("border_color_2", d.border_color_2)
	m.set_shader_parameter("border_width", d.border_width)
	m.set_shader_parameter("border_emission", d.border_emission)
	m.set_shader_parameter("border_mode", d.border_mode)
	m.set_shader_parameter("outer_pattern", d.outer_pattern)
	m.set_shader_parameter("confetti_a", d.color_a)
	m.set_shader_parameter("confetti_b", d.color_b)
	m.set_shader_parameter("vignette", d.vignette)
	m.set_shader_parameter("emblem_mode", d.emblem_mode)
	m.set_shader_parameter("emblem_color", d.emblem_color)
	m.set_shader_parameter("emblem_strength", d.emblem_strength)
	m.set_shader_parameter("emblem_emission", d.emblem_emission)
	var pm := PlaneMesh.new()
	var fr: Rect2 = d.floor_rect
	pm.size = fr.size
	floor_mi = MeshInstance3D.new()
	floor_mi.name = "Floor"
	floor_mi.mesh = pm
	floor_mi.position = Vector3(fr.position.x + fr.size.x * 0.5, 0.0, fr.position.y + fr.size.y * 0.5)
	floor_mi.material_override = m
	floor_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	floor_mi.add_to_group("venue_floor")
	root.add_child(floor_mi)


# ------------------------------------------------------------------ table and net

func _table_and_net() -> void:
	table = (load(TABLE_GLB) as PackedScene).instantiate()
	table.name = "Table"
	root.add_child(table)
	net = (load(NET_GLB) as PackedScene).instantiate()
	net.name = "Net"
	root.add_child(net)
	apply_to_table(table, net)
	_apron_strips()


## Recolours a table (and optionally a net) instance from table.glb / net.glb to this venue's
## palette: TableTop, TableSlab (the top's colour, darkened), TableApron (trim, frame, leg
## brackets), TableBase (feet) and NetPost (the clamp brackets) get duplicated materials. The
## white legs (TableLeg), the dark posts (NetPole), the tape and the mesh keep their own.
func apply_to_table(table_node: Node, net_node: Node = null) -> void:
	for mi in table_node.find_children("*", "MeshInstance3D", true, false):
		_recolour(mi)
	if net_node:
		for mi in net_node.find_children("*", "MeshInstance3D", true, false):
			_recolour(mi)


func _recolour(mi: MeshInstance3D) -> void:
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	for i in mi.mesh.get_surface_count():
		var src := mi.mesh.surface_get_material(i)
		if src == null:
			continue
		var mname := src.resource_name
		var m: Material = null
		match mname:
			"TableTop":
				var s := (src as BaseMaterial3D).duplicate() as BaseMaterial3D
				s.albedo_color = d.table_top_color
				# satin top: glossy enough for a sheen, rough enough that bright skies and bulbs
				# do not mirror in it and wash out the ball (ART_BIBLE section 7.1)
				s.roughness = 0.46
				s.metallic_specular = 0.25
				s.clearcoat_enabled = true
				s.clearcoat = 0.12
				s.clearcoat_roughness = 0.35
				m = s
			"TableSlab":
				# Dark shade of the top. The edge is vertical and the venue lights come from
				# above, so a little self-light keeps it a colour (navy), not a black band.
				var s5 := (src as BaseMaterial3D).duplicate() as BaseMaterial3D
				var tc: Color = d.table_top_color
				s5.albedo_color = Color(tc.r * SLAB_DARKEN, tc.g * SLAB_DARKEN, tc.b * SLAB_DARKEN)
				s5.emission_enabled = true
				s5.emission = tc
				s5.emission_energy_multiplier = SLAB_GLOW
				m = s5
			"TableLeg":
				var s6 := (src as BaseMaterial3D).duplicate() as BaseMaterial3D
				s6.emission_enabled = true
				s6.emission = s6.albedo_color
				s6.emission_energy_multiplier = LEG_GLOW
				m = s6
			"TableApron":
				var s2 := (src as BaseMaterial3D).duplicate() as BaseMaterial3D
				s2.albedo_color = d.apron_color
				s2.roughness = 0.35
				m = s2
			"TableBase":
				var s3 := (src as BaseMaterial3D).duplicate() as BaseMaterial3D
				s3.albedo_color = d.table_base_color
				m = s3
			"NetPost":
				var s4 := (src as BaseMaterial3D).duplicate() as BaseMaterial3D
				s4.albedo_color = d.net_post_color
				s4.metallic = 0.5
				m = s4
		if m:
			m.resource_name = mname
			mi.set_surface_override_material(i, m)


## T015: the venue name board on the table's two end panels (between the legs, set back under
## the top), facing the player and the opponent: name_panel_<id>.png, the venue name in big
## dark letters filling the board. Sizes follow tools/blender/table.py (it prints them).
func _apron_strips() -> void:
	banner_material = ShaderMaterial.new()
	banner_material.shader = SH_BANNER
	banner_material.set_shader_parameter("atlas", load(d.banner_texture))
	banner_material.set_shader_parameter("energy", d.banner_energy)
	var panel_tex := "%sname_panel_%s.png" % [TEX_DIR, d.id]
	if not ResourceLoader.exists(panel_tex):
		return
	name_panel_material = ShaderMaterial.new()
	name_panel_material.shader = SH_BANNER
	name_panel_material.set_shader_parameter("atlas", load(panel_tex))
	# a painted board under the top's shadow, not an LED wall: a soft glow keeps it readable
	name_panel_material.set_shader_parameter("energy", d.banner_energy * NAME_PANEL_GLOW)
	name_panel_material.set_shader_parameter("led_strength", 0.0)
	var mb := MeshBatch.new()
	var r := Vector3(NAME_PANEL_SIZE.x * 0.5, 0, 0)
	var u := Vector3(0, NAME_PANEL_SIZE.y * 0.5, 0)
	var full := Rect2(0, 0, 1, 1)
	mb.quad(Vector3(0, NAME_PANEL_Y, NAME_PANEL_Z), r, u, Color.WHITE, full)
	mb.quad(Vector3(0, NAME_PANEL_Y, -NAME_PANEL_Z), -r, u, Color.WHITE, full)
	var mi := mb.commit("NamePanels", name_panel_material)
	mi.add_to_group("venue_banner")
	table.add_child(mi)


# ------------------------------------------------------------------ barriers

## LED boards around the court: dark frame boxes, banner face toward the court (atlas rows
## 0..2), coloured top rail. One batch for frames, one for banner faces, one for rails.
func _barriers() -> void:
	var frame := batch("BarrierFrames", std_material(0.45, 0.2))
	var rail := batch("BarrierRails", glow_material(1.2))
	var faces := batch("BarrierBoards", banner_material)
	var frame_col := Color(d.background_color).lerp(Color("1a1d2b"), 0.6)
	var rows := [ROW_NAME, ROW_BRAND, ROW_TAG]
	# far end (z = -BZ), facing +Z: two boards
	var far_rows := [ROW_NAME, ROW_TAG]
	for i in 2:
		var cx := -BX + BOARD_LEN * (i + 0.5)
		_board(frame, rail, faces, Vector3(cx, 0, -BZ), Vector3.RIGHT, far_rows[i], frame_col)
	# near end (behind the player), facing -Z
	for i in 2:
		var cx := BX - BOARD_LEN * (i + 0.5)
		_board(frame, rail, faces, Vector3(cx, 0, BZ), Vector3.LEFT, rows[(i + 1) % 3], frame_col)
	# sides: three boards each
	for i in 3:
		var cz := -BZ + BOARD_LEN * (i + 0.5)
		_board(frame, rail, faces, Vector3(-BX, 0, cz), Vector3.FORWARD, rows[(i + 1) % 3], frame_col)
		_board(frame, rail, faces, Vector3(BX, 0, cz), Vector3.BACK, rows[(i + 2) % 3], frame_col)
	# corner posts
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			frame.box(Vector3(sx * BX, BH * 0.5, sz * BZ), Vector3(0.14, BH, 0.14), frame_col)


## One board centred at `c` (floor level) running along `along`; the banner faces the court
## (normal = up x along).
func _board(frame, rail, faces, c: Vector3, along: Vector3, row: Rect2, frame_col: Color) -> void:
	var n := along.cross(Vector3.UP).normalized()   # toward the court
	var basis := Basis(along, Vector3.UP, along.cross(Vector3.UP).normalized())
	var len := BOARD_LEN
	frame.box(c + Vector3(0, BH * 0.5, 0) - n * 0.05, Vector3(len - 0.02, BH, 0.09), frame_col, basis)
	# feet
	frame.box(c + Vector3(0, 0.03, 0) - n * 0.12, Vector3(len - 0.3, 0.06, 0.3), frame_col, basis)
	rail.box(c + Vector3(0, BH + 0.012, 0) - n * 0.05, Vector3(len - 0.02, 0.024, 0.1), d.color_b, basis)
	var fh := FACE_H
	var aspect := row.size.x * 2048.0 / (row.size.y * 1024.0)
	var fw := minf(len - 0.1, fh * aspect)
	var center := c + Vector3(0, (BH - fh) * 0.5 + fh * 0.5, 0) + n * 0.002
	faces.quad(center, along * fw * 0.5, Vector3.UP * fh * 0.5, Color.WHITE, row)


# ------------------------------------------------------------------ reflection probe

func _probe() -> void:
	var p := ReflectionProbe.new()
	p.name = "FloorReflections"
	p.update_mode = ReflectionProbe.UPDATE_ONCE
	p.size = Vector3(2.0 * BX + 10.0, 10.0, 2.0 * BZ + 10.0)
	p.position = Vector3(0, 1.6, 0)
	p.origin_offset = Vector3(0, 0.0, 0)
	p.box_projection = true
	p.interior = not d.outdoor
	p.enable_shadows = false
	p.intensity = d.reflection_energy
	p.ambient_mode = ReflectionProbe.AMBIENT_DISABLED
	p.max_distance = 80.0
	root.add_child(p)
