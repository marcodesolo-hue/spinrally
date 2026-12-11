extends SceneTree
## T006 render-compare captures + acceptance steps 3 and 4, in a minimized window (TestWindow).
##   Godot --path godot -s res://tests/visual/t006_capture.gd -- [--venue=id[,id]] [--tag=v1] [--high]
##          [--wide] [--show] [--excitement=0.6]
## For each venue: loads res://scenes/venue_preview.tscn with that venue, lets the reflection
## probe and sky radiance settle, captures the play camera to docs/inspection/T006/<id>_<tag>.png
## (tag "final" for the final set), and with --wide also an overview from high behind the player.
## Gates per venue (exit 1 if any fails):
##   ball_contrast   mean luminance of the ball disc vs the table annulus around it >= 3:1
##   no_default_mat  no visible surface without a material / with a default white StandardMaterial
##   no_name_floor   every surface using the banner atlas is vertical (|normal.y| < 0.2), the
##                   floor material has no atlas texture

const TestWindow := preload("res://tests/test_window.gd")
const OUT_DIR := "res://../docs/inspection/T006/"
const ALL := ["neon_rooftop", "sunset_boardwalk", "snow_lodge", "grand_dome", "arcade_hall"]
const BALL_R := 0.0198

var _fail := 0


func _initialize() -> void:
	create_timer(240.0, true, false, true).timeout.connect(func() -> void:
		print("T006_CAPTURE FAIL watchdog")
		quit(2))
	_run.call_deferred()


func _gate(name: String, ok: bool, detail: String) -> void:
	if not ok:
		_fail += 1
	print("%s %s: %s" % ["PASS" if ok else "FAIL", name, detail])


func _run() -> void:
	TestWindow.prepare(root)
	var ids: Array = ALL.duplicate()
	var tag := "v1"
	var high := false
	var wide := false
	var ex := -1.0
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--venue="):
			ids = Array(a.trim_prefix("--venue=").split(","))
		elif a.begins_with("--tag="):
			tag = a.trim_prefix("--tag=")
		elif a == "--high":
			high = true
		elif a == "--wide":
			wide = true
		elif a.begins_with("--excitement="):
			ex = float(a.trim_prefix("--excitement="))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	var preview = (load("res://scenes/venue_preview.tscn") as PackedScene).instantiate()
	preview.auto_load = false
	root.add_child(preview)
	for id in ids:
		preview.load_venue(id, high)
		if ex >= 0.0:
			preview.venue.set_excitement(ex)
		# reflection probe (UPDATE_ONCE renders over several frames) + sky radiance
		for i in 24:
			RenderingServer.force_draw()
			await process_frame
		var vp := root
		var img := TestWindow.capture(vp)
		var path := ProjectSettings.globalize_path(OUT_DIR + "%s_%s.png" % [id, tag])
		img.save_png(path)
		print("== %s saved %s (%dx%d)" % [id, path, img.get_width(), img.get_height()])
		_ball_contrast(id, preview, img)
		_materials(id, preview.venue)
		_floor_name(id, preview.venue)
		if wide:
			var cam := Camera3D.new()
			cam.fov = 60.0
			preview.add_child(cam)
			cam.look_at_from_position(Vector3(4.2, 4.4, 8.6), Vector3(0, 0.6, -3.0), Vector3.UP)
			cam.current = true
			for i in 3:
				RenderingServer.force_draw()
				await process_frame
			var img2 := TestWindow.capture(vp)
			img2.save_png(ProjectSettings.globalize_path(OUT_DIR + "%s_%s_wide.png" % [id, tag]))
			cam.free()
			preview.camera.make_current()
	print("T006_CAPTURE %s (%d gate failures)" % ["PASS" if _fail == 0 else "FAIL", _fail])
	quit(0 if _fail == 0 else 1)


## Ball pixels vs the table pixels around it (ART_BIBLE section 7.1).
func _ball_contrast(id: String, preview, img: Image) -> void:
	var cam: Camera3D = preview.camera
	var bp: Vector3 = preview.ball.global_position
	var size := Vector2(img.get_size())
	var vs := root.get_visible_rect().size
	var k := size / vs
	var c := cam.unproject_position(bp) * k
	var edge := cam.unproject_position(bp + cam.global_transform.basis.x * BALL_R) * k
	var r := c.distance_to(edge)
	var ball_sum := 0.0
	var ball_n := 0
	var ring: Array[float] = []
	var R := int(ceil(r * 4.0))
	for y in range(-R, R + 1):
		for x in range(-R, R + 1):
			var p := Vector2i(int(c.x) + x, int(c.y) + y)
			if p.x < 0 or p.y < 0 or p.x >= img.get_width() or p.y >= img.get_height():
				continue
			var d := Vector2(x, y).length()
			var l := _lum(img.get_pixelv(p))
			if d <= r * 0.6:
				ball_sum += l
				ball_n += 1
			elif d >= r * 2.0 and d <= r * 4.0:
				ring.append(l)
	ring.sort()
	var table_l: float = ring[ring.size() / 2] if not ring.is_empty() else 1.0
	var ball_l := ball_sum / maxf(ball_n, 1)
	var contrast := (ball_l + 0.05) / (table_l + 0.05)
	_gate("%s ball_contrast" % id, contrast >= 3.0 and r * 2.0 >= 6.0,
			"ball %.1f px across at (%.0f, %.0f), ball luminance %.3f (%d px), table annulus median %.3f (%d px), contrast %.2f:1 (gate >= 3)" % [
			r * 2.0, c.x, c.y, ball_l, ball_n, table_l, ring.size(), contrast])


## Every visible geometry has a real material: no surface without a material (renders the
## engine's default grey) and no untouched default StandardMaterial3D (white, no texture, no
## vertex colour).
func _materials(id: String, venue: Node) -> void:
	var checked := 0
	var bad: Array[String] = []
	for g in venue.find_children("*", "GeometryInstance3D", true, false):
		var gi := g as GeometryInstance3D
		if not gi.is_visible_in_tree():
			continue
		var mats: Array = []
		if gi.material_override:
			mats.append(gi.material_override)
		else:
			var mesh: Mesh = null
			if gi is MeshInstance3D:
				mesh = (gi as MeshInstance3D).mesh
			elif gi is MultiMeshInstance3D:
				mesh = (gi as MultiMeshInstance3D).multimesh.mesh
			elif gi is GPUParticles3D:
				mesh = (gi as GPUParticles3D).draw_pass_1
			if mesh == null:
				continue
			for i in mesh.get_surface_count():
				var m: Material = null
				if gi is MeshInstance3D:
					m = (gi as MeshInstance3D).get_active_material(i)
				else:
					m = mesh.surface_get_material(i)
				if m == null:
					bad.append("%s surface %d: no material" % [gi.name, i])
				mats.append(m)
		for m in mats:
			if m == null:
				continue
			checked += 1
			if m is StandardMaterial3D:
				var s := m as StandardMaterial3D
				var default_white: bool = s.albedo_texture == null and s.albedo_color.is_equal_approx(Color.WHITE) \
						and not s.vertex_color_use_as_albedo and not s.emission_enabled
				if default_white:
					bad.append("%s: default StandardMaterial3D (white, no texture/colour)" % gi.name)
	_gate("%s no_default_mat" % id, bad.is_empty(), "%d materials checked, %d default/missing%s" % [
			checked, bad.size(), (": " + ", ".join(bad.slice(0, 6))) if not bad.is_empty() else ""])


## The venue name (banner atlas) appears only on vertical boards and the apron, never on the
## floor (PLAN section 2).
func _floor_name(id: String, venue: Node) -> void:
	var atlas_surfaces := 0
	var flat := 0
	for g in venue.find_children("*", "MeshInstance3D", true, false):
		var mi := g as MeshInstance3D
		var m := mi.material_override if mi.material_override else mi.mesh.surface_get_material(0)
		if not (m is ShaderMaterial and (m as ShaderMaterial).get_shader_parameter("atlas") != null):
			continue
		atlas_surfaces += 1
		var arr := mi.mesh.surface_get_arrays(0)
		var normals: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
		var basis := mi.global_transform.basis
		for n in normals:
			if absf((basis * n).normalized().y) >= 0.2:
				flat += 1
	var floor_mi: MeshInstance3D = venue.find_child("Floor", true, false)
	var fm := floor_mi.material_override as ShaderMaterial
	var floor_has_atlas := fm.get_shader_parameter("atlas") != null
	_gate("%s no_name_floor" % id, flat == 0 and atlas_surfaces > 0 and not floor_has_atlas,
			"%d banner-atlas meshes, %d non-vertical banner vertices, floor uses atlas: %s" % [atlas_surfaces, flat, floor_has_atlas])


static func _lum(c: Color) -> float:
	var l := c.srgb_to_linear()
	return 0.2126 * l.r + 0.7152 * l.g + 0.0722 * l.b
