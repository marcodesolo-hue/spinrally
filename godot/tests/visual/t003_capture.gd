extends SceneTree
## T003 acceptance 2 + 3: windowed, minimized (TestWindow) run of main.tscn in practice mode.
##   Godot --path godot -s res://tests/visual/t003_capture.gd [-- --show] [-- --eye=x,y,z
##       --target=x,y,z --fov=deg] [-- --seed=n] [-- --tag=name]
## Frames are stepped by hand at 1/60 s (main.autoplay = false, main.tick()); before each frame
## an InputEventMouseMotion is injected at the screen position of a scripted swipe that passes
## through the incoming machine ball. Saves
##   docs/inspection/T003/bat_ready.png  (about 50 ms before contact; cursor marked with a ring)
##   docs/inspection/T003/after_hit.png  (ball travelling back)
## and prints framing numbers (near table edge width, bat size and position vs the cursor).
## Then measures input -> bat latency with main.autoplay = true (the real per-frame path):
## frames between injecting a motion event and the bat's moved/rendered pose.
## Exit 0 when every gate passes.

const TestWindow := preload("res://tests/test_window.gd")
const TS := preload("res://scripts/sim/table_spec.gd")
const HitSurface := preload("res://scripts/player/hit_surface.gd")
const OUT_DIR := "res://../docs/inspection/T003/"

var _fail := 0
var main
var cam: Camera3D


func _initialize() -> void:
	create_timer(90.0, true, false, true).timeout.connect(func() -> void:
		print("T003_CAPTURE FAIL watchdog")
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


static func _v3(s: String) -> Vector3:
	var p := s.split(",")
	return Vector3(float(p[0]), float(p[1]), float(p[2]))


func _move_cursor(screen: Vector2) -> void:
	var ev := InputEventMouseMotion.new()
	ev.position = screen
	ev.global_position = screen
	Input.parse_input_event(ev)


## Injects the cursor for the bat position at the end of the coming frame, lets the event be
## delivered, then runs one 1/60 s practice frame.
func _frame(bat_world: Vector3) -> Array:
	_move_cursor(cam.unproject_position(bat_world))
	await process_frame
	return main.tick(1.0 / 60.0)


func _run() -> void:
	TestWindow.prepare(root)
	var tag := _arg("tag", "")
	main = load("res://scenes/main.tscn").instantiate()
	main.mode = "practice" # T004 made "match" the default
	main.autoplay = false
	main.capture_mouse = false
	main.machine_seed = int(_arg("seed", "42"))
	root.add_child(main)
	cam = main.play_camera
	var eye := _arg("eye", "")
	if eye != "":
		cam.eye = _v3(eye)
		cam.target = _v3(_arg("target", "0,0.3,-0.7"))
		cam.fov_deg = float(_arg("fov", str(cam.fov_deg)))
		cam.apply()
	for i in 5:
		await process_frame
	await TestWindow.settle(root)
	var vs := root.get_visible_rect().size
	var s = main.session
	print("viewport %dx%d, camera eye %s target %s fov %.1f, bat model: %s" % [vs.x, vs.y, cam.eye, cam.target, cam.fov, main.bat.model_source])

	# Wait for the first feed with the bat resting at a ready position.
	var rest := HitSurface.point_at(0.2, TS.TOP_Y + 0.22)
	var guard := 0
	while s.feeds == 0 and guard < 200:
		guard += 1
		await _frame(HitSurface.clamp_point(rest, s.surface_shift))
	var c: Dictionary = s.predict_crossing()
	print("feed %s: %s, crossing %s at t %.3f (now %.3f), step-in %.2f m" % [s.feed_info.kind, s.feed_info.vel, c.get("pos"), c.get("t", -1.0), s.clock, s.shift_goal])
	_gate("crossing_found", c.get("ok", false), "predicted crossing of the hitting surface")
	if not c.get("ok", false):
		quit(1)
		return
	# Swipe up-right through the crossing at 3.2 m/s.
	var dir := (HitSurface.up_dir() * cos(0.25) + Vector3.RIGHT * sin(0.25)).normalized()
	var speed := 3.2
	var bat_at := func(t: float) -> Vector3:
		var tt := clampf(t - float(c.t), -0.08, 0.08)
		return HitSurface.clamp_point(c.pos + dir * speed * tt, s.surface_shift)
	var ready_saved := false
	var hit_frame := -1
	var after_saved := false
	var hit_shot := {}
	for f in 120:
		var t_end: float = s.clock + 1.0 / 60.0
		# bat_ready: the frame about 50 ms before contact.
		if not ready_saved and t_end >= float(c.t) - 0.05:
			var evs0: Array = await _frame(bat_at.call(t_end))
			_scan(evs0)
			await _save_ready(vs)
			ready_saved = true
			continue
		var evs: Array = await _frame(bat_at.call(t_end))
		for e in evs:
			if e.type == "hit":
				hit_frame = f
				hit_shot = e.shot
				print("hit: swipe %.2f m/s turn %.2f, offset %.3f m, %s %s %.0f km/h, intended (%.2f, %.2f) landing (%.2f, %.2f) assisted %s" % [
						e.shot.swipe.speed, e.shot.swipe.turn, e.shot.contact.offset, e.shot.kind,
						e.shot.spin_label, e.shot.speed_kmh, e.shot.intended.x, e.shot.intended.y,
						e.shot.landing.x, e.shot.landing.y, e.shot.assisted])
			if e.type == "result":
				print("result: %s (streak %d)" % [e.result, e.streak])
		if hit_frame >= 0 and not after_saved and f >= hit_frame + 7:
			var img := TestWindow.capture(root)
			_save(img, "after_hit%s.png" % tag)
			var bp: Vector3 = main.ball.global_position
			print("after_hit: ball at %s, velocity %s (travelling %s)" % [bp, s.sim.vel, "back toward the far end" if s.sim.vel.z < 0 else "toward the player"])
			_gate("ball_travelling_back", s.sim.vel.z < -2.0, "ball vz %.2f m/s, %d frames after contact" % [s.sim.vel.z, f - hit_frame])
			after_saved = true
		if after_saved and s.state == "dead":
			break
	_gate("swipe_hit_the_ball", hit_frame >= 0, "contact registered from injected mouse motion")
	_gate("return_landed_in", s.results.get("in", 0) == 1, "results %s" % s.results)

	await _forehand_pose()
	await _latency(vs)
	print("T003_CAPTURE %s (%d gate failures)" % ["PASS" if _fail == 0 else "FAIL", _fail])
	quit(0 if _fail == 0 else 1)


func _scan(evs: Array) -> void:
	for e in evs:
		if e.type == "hit":
			print("note: hit already in the ready frame")


func _save(img: Image, file: String) -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	var path := ProjectSettings.globalize_path(OUT_DIR + file)
	img.save_png(path)
	print("saved %s (%dx%d)" % [path, img.get_width(), img.get_height()])


func _save_ready(vs: Vector2) -> void:
	var img := TestWindow.capture(root)
	var sc := Vector2(img.get_size()) / vs
	var bat = main.bat
	var cur: Vector2 = bat.effective_cursor()
	var bc := cam.unproject_position(bat.contact_pos)
	# Blade size on screen: project the blade's rim points (radius 0.075 m * visual scale).
	var r: float = 0.075 * main.sim.tuning.bat_visual_scale
	var right := cam.global_transform.basis.x
	var up := cam.global_transform.basis.y
	var w_px := cam.unproject_position(bat.contact_pos + right * r).distance_to(cam.unproject_position(bat.contact_pos - right * r))
	var h_px := cam.unproject_position(bat.contact_pos + up * r).distance_to(cam.unproject_position(bat.contact_pos - up * r))
	var y := TS.TOP_Y
	var nl: Vector2 = cam.normalized_screen(Vector3(-TS.HALF_W, y, TS.HALF_L))
	var nr: Vector2 = cam.normalized_screen(Vector3(TS.HALF_W, y, TS.HALF_L))
	var fl: Vector2 = cam.normalized_screen(Vector3(-TS.HALF_W, y, -TS.HALF_L))
	var fr: Vector2 = cam.normalized_screen(Vector3(TS.HALF_W, y, -TS.HALF_L))
	print("framing: near edge width %.3f of screen (y %.3f), far edge width %.3f (y %.3f)" % [nr.x - nl.x, nl.y, fr.x - fl.x, fl.y])
	print("bat: centre on screen (%.3f, %.3f), cursor (%.3f, %.3f), distance %.2f px; blade face-on extent %.3f of width (%.0f px), %.3f of height" % [
			bc.x / vs.x, bc.y / vs.y, cur.x / vs.x, cur.y / vs.y, bc.distance_to(cur), w_px / vs.x, w_px, h_px / vs.y])
	# Reach corners of the surface on screen.
	var lo_l: Vector2 = cam.normalized_screen(HitSurface.point_at(HitSurface.X_MIN, HitSurface.y_min()))
	var hi_r: Vector2 = cam.normalized_screen(HitSurface.point_at(HitSurface.X_MAX, HitSurface.Y_MAX))
	print("reach on screen: low-left %s, high-right %s" % [lo_l, hi_r])
	var inside := true
	for p in [nl, nr, fl, fr]:
		inside = inside and p.x > 0.02 and p.x < 0.98 and p.y > 0.02 and p.y < 0.98
	_gate("table_fully_visible", inside, "all four table corners inside the frame")
	_gate("near_edge_width", nr.x - nl.x >= 0.50 and nr.x - nl.x <= 0.55, "%.3f of screen width (want 0.50-0.55)" % (nr.x - nl.x))
	_gate("bat_under_cursor", bc.distance_to(cur) < 2.0, "%.2f px" % bc.distance_to(cur))
	_gate("bat_in_lower_foreground", bc.y / vs.y > nl.y - 0.05 and w_px / vs.x >= 0.09, "bat centre y %.3f vs near edge y %.3f, blade %.3f of width (gate >= 0.09)" % [bc.y / vs.y, nl.y, w_px / vs.x])
	# Mark the cursor (hidden in play) with a thin ring so the image shows where it is.
	var cp := cur * sc
	for k in 96:
		var a := TAU * k / 96.0
		for rr in [13.0, 14.0]:
			var q := Vector2i(cp + Vector2(cos(a), sin(a)) * rr * sc.x)
			if q.x >= 0 and q.y >= 0 and q.x < img.get_width() and q.y < img.get_height():
				img.set_pixelv(q, Color(0.18, 0.9, 1.0))
	_save(img, "bat_ready%s.png" % _arg("tag", ""))


## Forehand pose for review: bat held still on the right, no ball.
func _forehand_pose() -> void:
	var p := HitSurface.point_at(0.55, TS.TOP_Y + 0.18)
	for i in 40:
		await _frame(p)
	var bat = main.bat
	# T013: no forehand/backhand flip any more; on the right the blade leans right (roll > 0).
	print("right-side pose: roll %.1f deg, bat x %.2f" % [bat.roll_deg, bat.contact_pos.x])
	_gate("leans_right_on_right", bat.roll_deg > 20.0, "bat at x 0.55 held 0.67 s leans outward (roll %.1f deg)" % bat.roll_deg)
	_save(TestWindow.capture(root), "bat_forehand%s.png" % _arg("tag", ""))


## Input -> bat latency on the real per-frame path (main._process with autoplay).
func _latency(vs: Vector2) -> void:
	main.autoplay = true
	await process_frame
	var bat = main.bat
	var results := []
	var rendered := 0
	var pts := [Vector2(0.3, 0.8), Vector2(0.7, 0.75), Vector2(0.45, 0.62), Vector2(0.62, 0.85), Vector2(0.35, 0.7)]
	for i in pts.size():
		var before := TestWindow.capture(root)
		var sp: Vector2 = pts[i] * vs
		var f0 := Engine.get_process_frames()
		var old_pos: Vector3 = bat.contact_pos
		_move_cursor(sp)
		# process_frame is emitted before the nodes' _process, so wait until a frame has fully
		# run (the signal of the following frame) before reading the bat.
		var frames := 0
		while frames < 10:
			await process_frame
			frames += 1
			if frames >= 2 and not bat.contact_pos.is_equal_approx(old_pos):
				break
		var moved_after: int = bat.moved_frame - f0
		var after := TestWindow.capture(root)
		# Rendered: the pixels around the new bat position changed in the very next draw.
		var sc := Vector2(after.get_size()) / vs
		var bc := cam.unproject_position(bat.contact_pos) * sc
		var diff := 0.0
		var n := 0
		for dy in range(-20, 21, 4):
			for dx in range(-20, 21, 4):
				var q := Vector2i(bc) + Vector2i(dx, dy)
				if q.x >= 0 and q.y >= 0 and q.x < after.get_width() and q.y < after.get_height():
					var a := after.get_pixelv(q)
					var b := before.get_pixelv(q)
					diff += absf(a.r - b.r) + absf(a.g - b.g) + absf(a.b - b.b)
					n += 1
		diff /= maxf(1, n)
		if diff > 0.05:
			rendered += 1
		var on_cursor := cam.unproject_position(bat.contact_pos).distance_to(bat.effective_cursor())
		results.append(moved_after)
		print("latency trial %d: event injected after frame %d; bat moved in frame +%d (frames observed: %d); next draw changed the pixels at the new bat position (mean diff %.3f); bat centre %.2f px from the cursor" % [
				i, f0, moved_after, frames, diff, on_cursor])
	var worst: int = results.max()
	_gate("input_to_bat_latency", worst <= 1 and rendered == pts.size(),
			"bat moved in the first frame that processed each injected event (worst +%d frame from injection; parse_input_event delivers on the next frame), %d/%d draws of that frame showed it" % [worst, rendered, pts.size()])
