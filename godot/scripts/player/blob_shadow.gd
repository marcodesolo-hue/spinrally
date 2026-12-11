extends RefCounted
## Soft blob shadow (T003) straight under an object (ball, bat) on the table top or the floor:
## a depth cue on top of the key light's angled shadow. Fades and spreads with height.
## Preload it: const BlobShadow := preload("res://scripts/player/blob_shadow.gd")

const TS := preload("res://scripts/sim/table_spec.gd")

static var _tex: GradientTexture2D


static func make(name: String) -> MeshInstance3D:
	if _tex == null:
		var g := Gradient.new()
		g.set_color(0, Color(0, 0, 0, 1))
		g.set_color(1, Color(0, 0, 0, 0))
		g.add_point(0.45, Color(0, 0, 0, 0.75))
		_tex = GradientTexture2D.new()
		_tex.gradient = g
		_tex.fill = GradientTexture2D.FILL_RADIAL
		_tex.fill_from = Vector2(0.5, 0.5)
		_tex.fill_to = Vector2(1.0, 0.5)
		_tex.width = 64
		_tex.height = 64
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_texture = _tex
	m.albedo_color = Color(0.02, 0.0, 0.06, 0.55)
	m.no_depth_test = false
	m.render_priority = 1
	var mi := MeshInstance3D.new()
	mi.name = name
	var pm := PlaneMesh.new()
	pm.size = Vector2(1, 1)
	mi.mesh = pm
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


## Places the blob under p. size = blob diameter at zero height (m); strength = max alpha.
static func place(mi: MeshInstance3D, p: Vector3, size: float, strength: float) -> void:
	var on_table := TS.on_table(p.x, p.z) and p.y >= TS.TOP_Y - 0.01
	var ground := TS.TOP_Y + 0.0015 if on_table else 0.004
	var h := maxf(0.0, p.y - ground)
	var s := size * (1.0 + h * 1.2)
	mi.position = Vector3(p.x, ground, p.z)
	mi.scale = Vector3(s, 1.0, s)
	var a := strength * clampf(1.0 - h / 1.6, 0.0, 1.0)
	(mi.material_override as StandardMaterial3D).albedo_color.a = a
	mi.visible = a > 0.01 and p.y > -0.5
