extends SceneTree
## T014a acceptance 2 and 3: windowed, minimized (TestWindow) captures from the play camera
## (match vs the AI, auto bat height), saved to docs/inspection/T014a/ (suffix --tag=):
##   compare_refs.png   references/fury_ref_1.png (bat right) and fury_ref_2.png (bat left) next
##                      to our frames with the bat in the same screen spots, plus ours at the
##                      centre and the opponent's bat (cropped, upscaled); neon_rooftop
##   roll_strip.png     the player's bat at 7 x positions (full reach left, table edge, half,
##                      centre, ...), cropped; per position the on-screen handle angle from
##                      vertical and the handle / blade on-screen length ratio are printed
##   faces_<venue>.png  per venue: the player's bat left / centre / right and the opponent's
##                      bat (cropped)
## On-screen measures (projected model points; blade y -0.0695 .. 0.079, handle end
## -0.0695 - 0.1074 * Tuning.bat_handle_length):
##   handle angle  angle of (handle end - blade centre) from straight down, + = handle to the
##                 right of the screen
##   ratio         |blade bottom -> handle end| / |blade top -> blade bottom|
## Gates:
##   roll_angles        |angle| 35-50 deg at the table's side edges, 60-75 deg at full reach,
##                      < 2 deg at the centre, handle toward the centre (sign opposite to x)
##   handle_ratio       0.45-0.65 at all 7 positions
##   black_face_<v>     mean linear luminance of the black face pixels <= 0.12 at left, centre
##                      and right, per venue
##   red_face_<v>       opponent red face (mean colour of its pixels): hue within +-15 deg of
##                      red, saturation >= 0.45, per venue; also value (HSV, sRGB) >= 0.65
##                      (added: the T014 dark maroon has saturation 1.0 and hue ~356, so hue
##                      and saturation alone pass it; its value is 0.22-0.60)
## Negative check (--negative): the T014 roll dials (60 deg, softness 0.6), the T014 opponent
## handle tilt (scale 1) and the bat.glb rubber materials (overrides removed) on the same
## frames; roll_angles, black_face (and red_face where the T014 maroon falls outside the band)
## are expected to FAIL there (exit 1).
##   Godot --path godot -s res://tests/visual/t014a_capture.gd [-- --tag=v1] [--venue=id[,id]] [--negative] [--show]

const TestWindow := preload("res://tests/test_window.gd")
const TS := preload("res://scripts/sim/table_spec.gd")
const AutoHeight := preload("res://scripts/player/auto_height.gd")
const OUT_DIR := "res://../docs/inspection/T014a/"
const REF_DIR := "res://../references/"
const VENUES := ["neon_rooftop", "sunset_boardwalk", "snow_lodge", "grand_dome", "arcade_hall"]
const DT := 1.0 / 60.0
const BLADE_TOP := 0.079
const BLADE_BOT := -0.0695
const BLADE_C := Vector3(0.0, 0.0048, 0.0)
const HANDLE_LEN := 0.1074
## Rubber surface depth (model z) of the red (+) and black (-) faces.
const FACE_Z := 0.0054
## Minimum HSV value of the opponent's red face (see the header).
const RED_MIN_VALUE := 0.65

var _fail := 0
var _tag := ""
var main
var cam: Camera3D


func _initialize() -> void:
	create_timer(500.0, true, false, true).timeout.connect(func() -> void:
		print("T014A_CAPTURE FAIL watchdog")
		quit(2))
	_run.call_deferred()


func _gate(name: String, ok: bool, detail: String) -> void:
	if not ok:
		_fail += 1
	print("%s %s: %s" % ["PASS" if ok else "FAIL", name, detail])


func _arg(name: String, def: String) -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--%s=" % name):
			return a.trim_prefix("--%s=" % name)
	return def


func _save(img: Image, name: String) -> void:
	var path := ProjectSettings.globalize_path(OUT_DIR + name + _tag + ".png")
	img.save_png(path)
	print("saved %s" % path)


func _grab() -> Image:
	await process_frame
	var im := TestWindow.capture(root.get_viewport())
	im.convert(Image.FORMAT_RGBA8)
	return im


func _scale(im: Image) -> Vector2:
	return Vector2(im.get_size()) / root.get_visible_rect().size


func _crop(im: Image, centre: Vector2, size: Vector2i) -> Image:
	var c := centre * _scale(im)
	var r := Rect2i(Vector2i(int(c.x) - size.x / 2, int(c.y) - size.y / 2), size)
	r.position = r.position.clamp(Vector2i.ZERO, im.get_size() - size)
	return im.get_region(r)


## Fits an image into a w x h cell (keeps the aspect, dark letterbox).
func _fit(im: Image, w: int, h: int) -> Image:
	var out := Image.create(w, h, false, Image.FORMAT_RGBA8)
	out.fill(Color(0.05, 0.05, 0.08))
	var s := minf(float(w) / im.get_width(), float(h) / im.get_height())
	var c := im.duplicate()
	c.convert(Image.FORMAT_RGBA8)
	c.resize(int(im.get_width() * s), int(im.get_height() * s), Image.INTERPOLATE_BILINEAR)
	out.blit_rect(c, Rect2i(Vector2i.ZERO, c.get_size()), Vector2i((w - c.get_width()) / 2, (h - c.get_height()) / 2))
	return out


func _load_main(venue: String) -> void:
	if main:
		main.queue_free()
		await process_frame
		await process_frame
	main = load("res://scenes/main.tscn").instantiate()
	main.mode = "match"
	main.autoplay = false
	main.capture_mouse = false
	main.venue_id = venue
	main.ai_level = 1
	main.ai_style = "allround"
	main.machine_seed = 21
	main.intro = false
	main.sound = false
	root.add_child(main)
	cam = main.play_camera
	main.sim.tuning.height_mode = "auto"
	# Let the reflection probe / sky radiance settle.
	for i in 20:
		RenderingServer.force_draw(false, DT)
		await process_frame
	main.ball.visible = false
	if "--negative" in OS.get_cmdline_user_args():
		main.sim.tuning.bat_max_roll_deg = 60.0
		main.sim.tuning.bat_roll_softness = 0.6
		main.opp_bat.handle_tilt_scale = 1.0
		for b in [main.bat, main.opp_bat]:
			for mi in b.find_children("*", "MeshInstance3D", true, false):
				for i in (mi as MeshInstance3D).get_surface_override_material_count():
					(mi as MeshInstance3D).set_surface_override_material(i, null)


func _run() -> void:
	TestWindow.prepare(root)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	_tag = _arg("tag", "")
	if _tag != "":
		_tag = "_" + _tag
	var venues: Array = VENUES.duplicate()
	var va := _arg("venue", "")
	if va != "":
		venues = Array(va.split(","))
	await _load_main("neon_rooftop")
	var t = main.sim.tuning
	print("viewport %s; roll max %.1f deg softness %.2f; handle tilt %.1f deg, handle length x%.2f; opponent handle tilt scale %.2f; black tint %.2f spec %.2f rim %.2f; red emission %.2f" % [
			root.get_visible_rect().size, t.bat_max_roll_deg, t.bat_roll_softness, t.bat_handle_tilt_deg,
			t.bat_handle_length, main.opp_bat.handle_tilt_scale, t.bat_black_tint, t.bat_black_specular,
			t.bat_black_rim, t.bat_red_emission])
	await _compare()
	await _roll_strip()
	for v in venues:
		if v != "neon_rooftop":
			await _load_main(v)
		await _faces(v)
	print("T014A_CAPTURE %s (%d failures)" % ["PASS" if _fail == 0 else "FAIL", _fail])
	quit(0 if _fail == 0 else 1)


## Settles the player's bat under a cursor at screen fraction f with no ball (rest pose).
func _settle(f: Vector2) -> void:
	var bat = main.bat
	bat.cursor = root.get_visible_rect().size * f
	bat.set_ball(null, AutoHeight.NONE)
	for i in 24:
		bat.update_pose(0.0, {}, DT)


## Settles the player's bat at world x at its neutral height and a fixed depth (roll strip).
func _settle_x(x: float) -> void:
	var bat = main.bat
	var p := Vector3(x, TS.TOP_Y + main.sim.tuning.auto_neutral_height, TS.HALF_L + 0.25)
	for i in 24:
		bat.update_pose_at(p, {}, DT)


func _opp_settle() -> void:
	for i in 10:
		main.opp_bat.update_view(DT)


## On-screen measures of a drawn bat: handle angle from straight down (deg, + = handle to the
## right), handle / blade length ratio, blade px, handle px.
func _measure(pv: Node3D) -> Dictionary:
	var tr := pv.global_transform
	var hl: float = HANDLE_LEN * main.sim.tuning.bat_handle_length
	var c := cam.unproject_position(tr * BLADE_C)
	var top := cam.unproject_position(tr * Vector3(0, BLADE_TOP, 0))
	var bot := cam.unproject_position(tr * Vector3(0, BLADE_BOT, 0))
	var he := cam.unproject_position(tr * Vector3(0, BLADE_BOT - hl, 0))
	var d := he - c
	var blade := top.distance_to(bot)
	var handle := bot.distance_to(he)
	return {"angle": rad_to_deg(atan2(d.x, d.y)), "ratio": handle / maxf(1.0, blade), "blade": blade, "handle": handle}


## Pixels of one face of a drawn bat (rubber disc, inner radius r_frac of the blade): mean
## linear luminance and mean sRGB colour. side +1 = red face, -1 = black face.
func _face_px(im: Image, pv: Node3D, side: float, r_frac: float) -> Dictionary:
	var tr := pv.global_transform
	var sc := _scale(im)
	var rad := 0.074 * r_frac
	var seen := {}
	var lum := 0.0
	var col := Color(0, 0, 0, 0)
	var n := 0
	for i in 41:
		for j in 41:
			var u := (i - 20) / 20.0
			var v := (j - 20) / 20.0
			if u * u + v * v > 1.0:
				continue
			var q := tr * (BLADE_C + Vector3(u * rad, v * rad, side * FACE_Z))
			var sp := cam.unproject_position(q) * sc
			var key := Vector2i(int(sp.x), int(sp.y))
			if seen.has(key) or key.x < 0 or key.y < 0 or key.x >= im.get_width() or key.y >= im.get_height():
				continue
			seen[key] = true
			var c := im.get_pixelv(key)
			var l := c.srgb_to_linear()
			lum += 0.2126 * l.r + 0.7152 * l.g + 0.0722 * l.b
			col += c
			n += 1
	return {"lum": lum / maxf(1, n), "col": col / maxf(1, n), "n": n}


func _compare() -> void:
	var refs := []
	for n in ["fury_ref_1.png", "fury_ref_2.png"]:
		refs.append(Image.load_from_file(ProjectSettings.globalize_path(REF_DIR + n)))
	# Where the bat sits in each reference (screen fractions, measured on the images), and the
	# centre.
	var spots := [Vector2(0.66, 0.53), Vector2(0.27, 0.74), Vector2(0.5, 0.62)]
	var names := ["right", "left", "centre"]
	var w := 720
	var h := 450
	var out := Image.create(w * 2, h * 3, false, Image.FORMAT_RGBA8)
	out.fill(Color(0.05, 0.05, 0.08))
	for k in 3:
		_settle(spots[k])
		_opp_settle()
		var im: Image = await _grab()
		if k < 2:
			out.blit_rect(_fit(refs[k], w, h), Rect2i(0, 0, w, h), Vector2i(0, k * h))
			out.blit_rect(_fit(im, w, h), Rect2i(0, 0, w, h), Vector2i(w, k * h))
		else:
			out.blit_rect(_fit(im, w, h), Rect2i(0, 0, w, h), Vector2i(0, k * h))
			var opv: Node3D = main.opp_bat.get_node("Pivot")
			var oc := _crop(im, cam.unproject_position(opv.global_position), Vector2i(200, 200))
			out.blit_rect(_fit(oc, w, h), Rect2i(0, 0, w, h), Vector2i(w, k * h))
		_save(im, "full_%s" % names[k])
		var m := _measure(main.bat.get_node("Pivot"))
		print("  compare %s: cursor %s, bat x %.3f, roll %.1f deg, handle angle on screen %.1f deg from vertical, handle/blade %.2f (%.0f / %.0f px)" % [
				names[k], main.bat.cursor, main.bat.contact_pos.x, main.bat.roll_deg, m.angle, m.ratio, m.handle, m.blade])
	_save(out, "compare_refs")


func _roll_strip() -> void:
	var w := 300
	var h := 360
	var xs := [-1.35, -TS.HALF_W, -0.38, 0.0, 0.38, TS.HALF_W, 1.35]
	var strip := Image.create(w * xs.size(), h, false, Image.FORMAT_RGBA8)
	var ok_angle := true
	var ok_ratio := true
	var lines := []
	for k in xs.size():
		var x: float = xs[k]
		_settle_x(x)
		var pv: Node3D = main.bat.get_node("Pivot")
		var im: Image = await _grab()
		strip.blit_rect(_crop(im, cam.unproject_position(pv.global_position) + Vector2(0, 30), Vector2i(w, h)), Rect2i(0, 0, w, h), Vector2i(k * w, 0))
		var m := _measure(pv)
		var a := absf(m.angle)
		var want := ""
		if absf(x) > 1.0:
			want = "60-75"
			ok_angle = ok_angle and a >= 60.0 and a <= 75.0
		elif absf(x) > 0.7:
			want = "35-50"
			ok_angle = ok_angle and a >= 35.0 and a <= 50.0
		elif absf(x) < 0.01:
			want = "< 2"
			ok_angle = ok_angle and a < 2.0
		if absf(x) > 0.05 and signf(m.angle) != -signf(x):
			ok_angle = false
		ok_ratio = ok_ratio and m.ratio >= 0.45 and m.ratio <= 0.65
		var line := "x %+.3f: roll %+.1f deg, handle %+.1f deg from vertical%s, handle/blade %.2f (%.0f / %.0f px)" % [
				x, main.bat.roll_deg, m.angle, (" (target %s)" % want) if want != "" else "", m.ratio, m.handle, m.blade]
		lines.append(line)
		print("  roll strip " + line)
	_save(strip, "roll_strip")
	_gate("roll_angles", ok_angle, "on-screen handle angle: 35-50 deg at the table edges, 60-75 at full reach, upright at the centre, handle toward the centre")
	_gate("handle_ratio", ok_ratio, "handle / blade on screen 0.45-0.65 at all 7 positions")


func _faces(venue: String) -> void:
	var cell := 280
	var out := Image.create(cell * 4, cell, false, Image.FORMAT_RGBA8)
	var lums := []
	var spots := [Vector2(0.27, 0.74), Vector2(0.5, 0.66), Vector2(0.66, 0.53)]
	var worst := 0.0
	for k in spots.size():
		_settle(spots[k])
		_opp_settle()
		var pv: Node3D = main.bat.get_node("Pivot")
		var im: Image = await _grab()
		var f := _face_px(im, pv, -1.0, 0.85)
		lums.append("%.3f (%d px)" % [f.lum, f.n])
		worst = maxf(worst, f.lum)
		out.blit_rect(_fit(_crop(im, cam.unproject_position(pv.global_position), Vector2i(360, 360)), cell, cell), Rect2i(0, 0, cell, cell), Vector2i(k * cell, 0))
		if k == 1:
			var opv: Node3D = main.opp_bat.get_node("Pivot")
			var r := _face_px(im, opv, 1.0, 0.8)
			var c: Color = r.col
			var hue := c.h * 360.0
			var dh := absf(wrapf(hue, -180.0, 180.0))
			var oc := _crop(im, cam.unproject_position(opv.global_position), Vector2i(140, 140))
			out.blit_rect(_fit(oc, cell, cell), Rect2i(0, 0, cell, cell), Vector2i(3 * cell, 0))
			var dot: float = main.opp_bat.red_normal().dot((cam.global_position - opv.global_position).normalized())
			_gate("red_face_%s" % venue, dh <= 15.0 and c.s >= 0.45 and c.v >= RED_MIN_VALUE,
					"opponent red face mean colour %s (sRGB), hue %.1f deg (|d| %.1f, gate <= 15), saturation %.2f (gate >= 0.45), value %.2f (gate >= 0.65), linear luminance %.3f, %d px; face dot to camera %.2f" % [
					c.to_html(false), hue, dh, c.s, c.v, r.lum, r.n, dot])
	_gate("black_face_%s" % venue, worst <= 0.12,
			"player black face mean linear luminance left / centre / right: %s (gate <= 0.12)" % ", ".join(lums))
	_save(out, "faces_%s" % venue)
