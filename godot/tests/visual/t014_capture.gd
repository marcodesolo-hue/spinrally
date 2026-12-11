extends SceneTree
## T014 acceptance 5: windowed, minimized (TestWindow) captures from the play camera (match vs
## the AI, neon_rooftop unless --venue=), auto bat height mode, saved to docs/inspection/T014/
## (suffix --tag=):
##   compare_refs.png        references/fury_ref_1.png / fury_ref_2.png (left) next to our
##                           frames with the bat in the same places (right), handle tilt
##                           Tuning.bat_handle_tilt_deg (override: --tilt=deg)
##   tilt_strip.png          the player's bat at 5 x positions (cropped) and the opponent's
##   auto_height_seq_high.png / auto_height_seq_low.png   the bat following a high ball and a
##                           low one with the cursor held still: play view (top row) and a side
##                           view (bottom row) every 4th frame up to the ball reaching the bat
##   contact_*.png           player strokes driven by the cursor (PlayerBot, auto mode): the
##                           contact frame, cropped round the bat (ball visible?); and the same
##                           stroke with the T013 lunge (hold off) for comparison
## Gates: the ball is not behind the drawn blade at any contact frame (ray from the camera to the
## ball vs the blade disc); the bat rises for the high ball and drops for the low one.
##   Godot --path godot -s res://tests/visual/t014_capture.gd [-- --tag=v1] [--tilt=34] [--show]

const TestWindow := preload("res://tests/test_window.gd")
const TS := preload("res://scripts/sim/table_spec.gd")
const HitSurface := preload("res://scripts/player/hit_surface.gd")
const AutoHeight := preload("res://scripts/player/auto_height.gd")
const PlayerBot := preload("res://scripts/match/player_bot.gd")
const OUT_DIR := "res://../docs/inspection/T014/"
const REF_DIR := "res://../references/"
const DT := 1.0 / 60.0

var _fail := 0
var _tag := ""
var main
var cam: Camera3D
var side_cam: Camera3D


func _initialize() -> void:
	create_timer(400.0, true, false, true).timeout.connect(func() -> void:
		print("T014_CAPTURE FAIL watchdog")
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


func _crop(im: Image, centre: Vector2, size: Vector2i) -> Image:
	var sc := Vector2(im.get_size()) / root.get_visible_rect().size
	var c := centre * sc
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


func _run() -> void:
	TestWindow.prepare(root)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	_tag = _arg("tag", "")
	if _tag != "":
		_tag = "_" + _tag
	main = load("res://scenes/main.tscn").instantiate()
	main.mode = "match"
	main.autoplay = false
	main.capture_mouse = false
	main.venue_id = _arg("venue", "neon_rooftop")
	main.ai_level = 1
	main.ai_style = "allround"
	main.machine_seed = 21
	main.intro = false
	main.sound = false
	root.add_child(main)
	cam = main.play_camera
	main.sim.tuning.height_mode = "auto"
	var tilt := _arg("tilt", "")
	if tilt != "":
		main.sim.tuning.bat_handle_tilt_deg = float(tilt)
	var opp := _arg("opp-scale", "")
	if opp != "":
		main.opp_bat.handle_tilt_scale = float(opp)
	print("opponent handle tilt scale %.2f" % main.opp_bat.handle_tilt_scale)
	print("handle tilt %.1f deg, height mode %s, viewport %s" % [main.sim.tuning.bat_handle_tilt_deg,
			main.sim.tuning.height_mode, root.get_visible_rect().size])
	side_cam = Camera3D.new()
	side_cam.fov = 34.0
	main.add_child(side_cam)
	side_cam.look_at_from_position(Vector3(3.4, 1.15, 1.55), Vector3(0.0, 0.95, 1.55), Vector3.UP)
	for i in 20:
		RenderingServer.force_draw(false, DT)
		await process_frame
	await _compare()
	await _strip()
	await _seq("high")
	await _seq("low")
	await _contacts()
	print("T014_CAPTURE %s (%d failures)" % ["PASS" if _fail == 0 else "FAIL", _fail])
	quit(0 if _fail == 0 else 1)


## Settles the player's bat under a cursor at screen fraction f with no ball (rest pose).
func _settle(f: Vector2) -> void:
	var bat = main.bat
	var vs := root.get_visible_rect().size
	bat.cursor = vs * f
	bat.set_ball(null, AutoHeight.NONE)
	for i in 24:
		bat.update_pose(0.0, {}, DT)


func _compare() -> void:
	main.ball.visible = false
	var refs := []
	for n in ["fury_ref_1.png", "fury_ref_2.png"]:
		refs.append(Image.load_from_file(ProjectSettings.globalize_path(REF_DIR + n)))
	# Where the bat sits in each reference (screen fractions, measured on the images).
	var spots := [Vector2(0.66, 0.53), Vector2(0.27, 0.74)]
	var w := 720
	var h := 450
	var out := Image.create(w * 2, h * 2, false, Image.FORMAT_RGBA8)
	for k in 2:
		_settle(spots[k])
		var im: Image = await _grab()
		out.blit_rect(_fit(refs[k], w, h), Rect2i(0, 0, w, h), Vector2i(0, k * h))
		out.blit_rect(_fit(im, w, h), Rect2i(0, 0, w, h), Vector2i(w, k * h))
		_save(im, "full_%s" % ("right" if k == 0 else "left"))
		var pv: Node3D = main.bat.get_node("Pivot")
		print("  compare %d: cursor %s, bat %s, roll %.1f deg, handle on screen %.0f px (blade %.0f px)" % [k, main.bat.cursor,
				main.bat.contact_pos, main.bat.roll_deg, _handle_px(pv), _blade_px(pv)])
	_save(out, "compare_refs")
	main.ball.visible = true


## Screen length of the handle (blade centre to handle end, model space y -0.075 .. -0.2).
func _handle_px(pv: Node3D) -> float:
	var t := pv.global_transform
	return cam.unproject_position(t * Vector3(0, -0.075, 0)).distance_to(cam.unproject_position(t * Vector3(0, -0.2, 0)))


func _blade_px(pv: Node3D) -> float:
	var t := pv.global_transform
	return cam.unproject_position(t * Vector3(0, 0.075, 0)).distance_to(cam.unproject_position(t * Vector3(0, -0.075, 0)))


func _strip() -> void:
	main.ball.visible = false
	var w := 300
	var h := 340
	var xs := [0.2, 0.35, 0.5, 0.65, 0.8]
	var strip := Image.create(w * xs.size() + 340, h, false, Image.FORMAT_RGBA8)
	var lines := []
	for k in xs.size():
		_settle(Vector2(xs[k], 0.66))
		var pv: Node3D = main.bat.get_node("Pivot")
		var im: Image = await _grab()
		strip.blit_rect(_crop(im, cam.unproject_position(pv.global_position) + Vector2(0, 40), Vector2i(w, h)), Rect2i(0, 0, w, h), Vector2i(k * w, 0))
		lines.append("x %.2f handle %.0f px / blade %.0f px" % [main.bat.contact_pos.x, _handle_px(pv), _blade_px(pv)])
	# The opponent's bat at the far end (its real AI pose), upscaled.
	var v = main.opp_bat
	for i in 10:
		v.update_view(DT)
	var opv: Node3D = v.get_node("Pivot")
	var im2: Image = await _grab()
	var c := _crop(im2, cam.unproject_position(opv.global_position), Vector2i(170, 170))
	c.resize(340, 340, Image.INTERPOLATE_BILINEAR)
	strip.blit_rect(c, Rect2i(0, 0, 340, 340), Vector2i(w * xs.size(), 0))
	print("  tilt strip: %s; opponent handle %.0f px / blade %.0f px" % [", ".join(lines), _handle_px(opv), _blade_px(opv)])
	_save(strip, "tilt_strip")
	main.ball.visible = true


## A ball from the far end landing on the player's half: "high" (slow, high arc, big bounce)
## or "low" (fast, low, backspin). Searched so it lands about 0.8 m from the net.
func _ball(kind: String) -> Array:
	var p := Vector3(0.25, TS.TOP_Y + (0.55 if kind == "high" else 0.2), -TS.HALF_L - 0.2)
	var vz := 5.0 if kind == "high" else 9.0
	var w := Vector3(60.0, 0, 0) if kind == "high" else Vector3(-90.0, 0, 0)
	var best := []
	var best_d := INF
	for i in 60:
		var vy := -1.0 + i * 0.1
		var s := BallSim.new(main.sim.tuning)
		var v := Vector3(-0.1, vy, vz)
		s.launch(p, v, w)
		var pr := s.predict(2.0, "table")
		if pr.events.is_empty():
			continue
		var e: Dictionary = pr.events[0]
		if e.type != "table" or e.side != TS.SIDE_PLAYER:
			continue
		var d := absf(e.pos.z - 0.8)
		if d < best_d:
			best_d = d
			best = [p, v, w]
	return best


func _seq(kind: String) -> void:
	var bat = main.bat
	var sim: BallSim = main.sim
	var b := _ball(kind)
	sim.launch(b[0], b[1], b[2])
	sim.paddle_armed = false
	# Strike where the ball is highest (high ball) / lowest (low ball) inside the reach after
	# its bounce, so the height change shows.
	var pr := sim.predict(2.0)
	var tb := INF
	for e in pr.events:
		if e.type == "table" and e.side == TS.SIDE_PLAYER:
			tb = e.t
			break
	var zp := TS.HALF_L + 0.35
	var best := -INF
	for i in pr.points.size():
		var q: Vector3 = pr.points[i]
		if pr.times[i] <= tb or q.z < HitSurface.AUTO_Z_NEAR + 0.1 or q.z > HitSurface.AUTO_Z_FAR - 0.1:
			continue
		var score := q.y if kind == "high" else -absf(q.z - (TS.HALF_L + 0.5))
		if score > best:
			best = score
			zp = q.z
	var sp := PlayerBot.strike_point(sim, false, zp)
	bat.cursor = cam.unproject_position(sp.pos)
	bat.set_ball(null, AutoHeight.NONE)
	for i in 30:
		bat.update_pose(0.0, {}, DT)
	var h0: float = bat.contact_pos.y
	var frames := []
	var bounced := false
	var hs := []
	var crossed := false
	for k in 90:
		var ctx := AutoHeight.INCOMING_BOUNCED if bounced else AutoHeight.INCOMING
		bat.set_ball(sim, ctx)
		bat.update_pose(0.0, {}, DT)
		for e in sim.step(DT):
			if e.type == "table" and e.side == TS.SIDE_PLAYER:
				bounced = true
		main.ball.position = sim.get_render_position()
		hs.append(bat.contact_pos.y)
		if k % 4 == 0 or (not crossed and sim.pos.z >= bat.contact_pos.z):
			var pv: Node3D = bat.get_node("Pivot")
			cam.current = true
			var a: Image = await _grab()
			side_cam.current = true
			var s: Image = await _grab()
			cam.current = true
			frames.append([_crop(a, cam.unproject_position(pv.global_position), Vector2i(360, 360)),
					_fit(s, 360, 225), bat.contact_pos.y, sim.pos.y, k])
		if not crossed and sim.pos.z >= bat.contact_pos.z:
			crossed = true
			print("  %s ball reaches the bat's depth at frame %d: ball y %.3f, bat y %.3f (start %.3f)" % [kind, k, sim.pos.y, bat.contact_pos.y, h0])
			break
	var n := mini(frames.size(), 8)
	var pick := []
	for j in n:
		pick.append(frames[int(round(j * (frames.size() - 1) / maxf(1.0, n - 1)))])
	var out := Image.create(360 * n, 360 + 225, false, Image.FORMAT_RGBA8)
	for j in n:
		out.blit_rect(pick[j][0], Rect2i(0, 0, 360, 360), Vector2i(j * 360, 0))
		out.blit_rect(pick[j][1], Rect2i(0, 0, 360, 225), Vector2i(j * 360, 360))
	_save(out, "auto_height_seq_%s" % kind)
	var peak: float = float(hs.max()) if kind == "high" else float(hs.min())
	var lines := []
	for f in pick:
		lines.append("f%d bat %.2f ball %.2f" % [f[4], f[2], f[3]])
	print("  %s seq: %s" % [kind, ", ".join(lines)])
	if kind == "high":
		_gate("seq_high_rises", peak > h0 + 0.1, "bat from %.3f up to %.3f m for the high ball" % [h0, peak])
	else:
		_gate("seq_low_drops", peak < h0 - 0.05, "bat from %.3f down to %.3f m for the low ball" % [h0, peak])
	main.ball.position = sim.get_render_position()


## True if the drawn blade (disc, radius 0.075 m x scale) lies between the camera and the ball.
func _ball_hidden(pv: Node3D, ball_pos: Vector3) -> Dictionary:
	var t := pv.global_transform
	var n := t.basis.z.normalized()
	var r: float = 0.075 * main.sim.tuning.bat_visual_scale
	var o := cam.global_position
	var d := (ball_pos - o)
	var dist := d.length()
	d /= dist
	var den := d.dot(n)
	if absf(den) < 1e-6:
		return {"hidden": false, "edge": INF}
	var s := (t.origin - o).dot(n) / den
	var q := o + d * s
	var off := q.distance_to(t.origin)
	# The ball (radius 0.02) is hidden when the blade plane is in front of it and the sight line
	# passes inside the disc.
	return {"hidden": s < dist - TS.BALL_R and off < r, "off": off, "r": r}


func _move_cursor(screen: Vector2) -> void:
	var ev := InputEventMouseMotion.new()
	ev.position = screen
	ev.global_position = screen
	Input.parse_input_event(ev)


func _contacts() -> void:
	var s = main.match_session
	var bat = main.bat
	var results := []
	for hold in [true, false]:
		bat.hold_lunge_incoming = hold
		var bot := PlayerBot.new(5 if hold else 5)
		bot.height_mode = "auto"
		bot.camera = cam
		bot.speed_range = Vector2(4.6, 5.4)
		bot.angle_deg = 10.0
		var got := 0
		var hidden := 0
		var guard := 0
		while got < 3 and guard < 60 * 60:
			guard += 1
			bot.bat_for(s, DT)
			_move_cursor(bot.cursor)
			await process_frame
			var evs: Array = main.tick(DT)
			var hit := false
			for e in evs:
				if e.type == "hit" and e.id == 0 and not e.get("serve", false):
					hit = true
			if hit:
				got += 1
				var pv: Node3D = bat.get_node("Pivot")
				var bp: Vector3 = main.ball.position
				var hd := _ball_hidden(pv, bp)
				if hd.hidden:
					hidden += 1
				var im: Image = await _grab()
				var c := _crop(im, cam.unproject_position(pv.global_position), Vector2i(420, 420))
				_save(c, "contact_%s_%d" % ["hold" if hold else "t013lunge", got])
				print("  contact (%s) %d: ball %s, drawn bat %s, lunge offset %.3f m, sight line passes %.3f m from the blade centre (radius %.3f) -> ball %s" % [
						"lunge held" if hold else "T013 lunge", got, bp, pv.global_position,
						(bat.visual_offset - bat.arc_offset(bat.contact_pos)).length(), hd.off, hd.r,
						"HIDDEN" if hd.hidden else "visible"])
		results.append([hold, got, hidden])
	bat.hold_lunge_incoming = true
	_gate("contact_ball_visible", results[0][1] >= 3 and results[0][2] == 0,
			"lunge held: %d contacts, ball hidden behind the blade in %d; T013 lunge: %d contacts, hidden in %d" % [
			results[0][1], results[0][2], results[1][1], results[1][2]])
