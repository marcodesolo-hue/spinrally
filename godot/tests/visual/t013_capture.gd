extends SceneTree
## T013 acceptance 3: windowed, minimized (TestWindow) captures from the play camera (match vs
## the AI, neon_rooftop unless --venue=), saved to docs/inspection/T013/ (suffix --tag=):
##   roll_strip.png           the player's bat held at 7 x positions, far left -> far right,
##                            cropped round the bat, side by side (bat settled 0.4 s each)
##   roll_full_left.png / roll_full_right.png   full frames at x = -0.75 / +0.6 (compare
##                            references/fury_ref_2.png / fury_ref_1.png)
##   opponent_roll_strip.png  the opponent's bat at 7 x positions (cropped, upscaled 2x)
##   swing_seq_00..NN.png + swing_seq_strip.png   one fast cross-court stroke (cursor curving
##                            from low right up through the ball to the upper left), every
##                            frame from 0.12 s before contact to 0.2 s after
##   swing_lunge.png          the frame of that stroke with the largest lunge
## Prints per-frame pose numbers (roll, offsets, visible face). Exit 0 when every gate passes.
##   Godot --path godot -s res://tests/visual/t013_capture.gd [-- --tag=v1] [--venue=id] [--show]

const TestWindow := preload("res://tests/test_window.gd")
const TS := preload("res://scripts/sim/table_spec.gd")
const HitSurface := preload("res://scripts/player/hit_surface.gd")
const PlayerBot := preload("res://scripts/match/player_bot.gd")
const OUT_DIR := "res://../docs/inspection/T013/"
const DT := 1.0 / 60.0
const XS := [-1.1, -0.75, -0.4, 0.0, 0.4, 0.75, 1.1]


class StubAi:
	var side := TS.SIDE_OPPONENT
	var fwd := 1.0
	var bat_pos := Vector3.ZERO
	var anchor := Vector3.ZERO
	var anchor_vel := Vector3.ZERO
	var swing_vel := Vector3.ZERO
	var plan := {}

	func swing_phase(_t: float = -1.0) -> Dictionary:
		return {"name": "ready", "u": 0.0, "tau": 0.0}


var _fail := 0
var _tag := ""
var main
var cam: Camera3D
var bot: PlayerBot


func _initialize() -> void:
	create_timer(300.0, true, false, true).timeout.connect(func() -> void:
		print("T013_CAPTURE FAIL watchdog")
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


## Transform changes reach the renderer when the scene tree flushes them at the end of a
## process step, so wait one process frame before forcing the draw (else the capture shows
## the previous pose).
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


## Face the camera sees: "black" or "red" (sign of the red normal toward the eye).
func _face(pivot: Node3D) -> String:
	var n := pivot.global_transform.basis.z.normalized()
	return "red" if n.dot(cam.global_position - pivot.global_position) > 0.0 else "black"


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
	for i in 20:
		RenderingServer.force_draw(false, DT)
		await process_frame
	await _roll_strip()
	await _opponent_strip()
	await _swing()
	print("T013_CAPTURE %s (%d failures)" % ["PASS" if _fail == 0 else "FAIL", _fail])
	quit(0 if _fail == 0 else 1)


func _roll_strip() -> void:
	var bat = main.bat
	main.ball.visible = false
	var w := 300
	var h := 360
	var strip := Image.create(w * XS.size(), h, false, Image.FORMAT_RGBA8)
	var faces := {}
	var rolls := []
	for k in XS.size():
		var x: float = XS[k]
		var p := HitSurface.point_at(x, TS.TOP_Y + 0.2)
		for i in 24:
			bat.update_pose_at(p, {}, DT)
		var pv: Node3D = bat.get_node("Pivot")
		var im: Image = await _grab()
		faces[_face(pv)] = true
		rolls.append(snappedf(bat.roll_deg, 0.1))
		strip.blit_rect(_crop(im, cam.unproject_position(pv.global_position) + Vector2(0, 30), Vector2i(w, h)), Rect2i(0, 0, w, h), Vector2i(k * w, 0))
		print("  player bat x %+.2f: roll %.1f deg, drawn offset %s (arc), face to camera %s" % [x, bat.roll_deg, bat.visual_offset, _face(pv)])
		if is_equal_approx(x, -0.75):
			_save(im, "roll_full_left")
		if is_equal_approx(x, 0.75):
			_save(im, "roll_full_right")
	_save(strip, "roll_strip")
	_gate("player_strip_one_face", faces.size() == 1 and faces.has("black"), "faces seen %s, rolls %s" % [faces.keys(), rolls])


func _opponent_strip() -> void:
	var v = main.opp_bat
	var real_ai = v.ai
	var stub := StubAi.new()
	v.ai = stub
	var w := 170
	var h := 170
	var strip := Image.create(w * 2 * XS.size(), h * 2, false, Image.FORMAT_RGBA8)
	var faces := {}
	var rolls := []
	for k in XS.size():
		var x: float = XS[k] * 0.9
		stub.bat_pos = Vector3(x, TS.TOP_Y + 0.25, -TS.HALF_L - 0.25)
		for i in 24:
			v.update_view(DT)
		var pv: Node3D = v.get_node("Pivot")
		var im: Image = await _grab()
		faces[_face(pv)] = true
		rolls.append(snappedf(v.roll_deg, 0.1))
		var c := _crop(im, cam.unproject_position(pv.global_position), Vector2i(w, h))
		c.resize(w * 2, h * 2, Image.INTERPOLATE_BILINEAR)
		strip.blit_rect(c, Rect2i(0, 0, w * 2, h * 2), Vector2i(k * w * 2, 0))
		print("  opponent bat x %+.2f: own-frame roll %.1f deg, face to camera %s" % [x, v.roll_deg, _face(pv)])
	_save(strip, "opponent_roll_strip")
	_gate("opponent_strip_one_face", faces.size() == 1 and faces.has("red"), "faces seen %s, rolls %s" % [faces.keys(), rolls])
	v.ai = real_ai
	main.ball.visible = true


func _move_cursor(screen: Vector2) -> void:
	var ev := InputEventMouseMotion.new()
	ev.position = screen
	ev.global_position = screen
	Input.parse_input_event(ev)


## The T010 cross-court stroke round the bot's planned contact (low right -> up-left).
func _frame() -> Array:
	var s = main.match_session
	var p: Vector3 = bot.bat_for(s, DT)
	if not bot.plan.is_empty() and not bot.plan.get("serve", false):
		var tt := clampf(s.clock + DT - float(bot.plan.tc), -0.2, 0.14)
		var up := HitSurface.up_dir()
		var a := deg_to_rad(-38.0)
		var dir := up * cos(a) + Vector3.RIGHT * sin(a)
		var sp: float = bot.plan.speed
		p = bot.plan.c + dir * sp * tt + Vector3.LEFT * 9.0 * tt * tt * signf(tt)
		p = HitSurface.clamp_point(p, s.surface_shift)
	_move_cursor(cam.unproject_position(p))
	await process_frame
	return main.tick(DT)


func _swing() -> void:
	bot = PlayerBot.new(5)
	bot.speed_range = Vector2(4.6, 5.4)
	bot.angle_deg = 5.0
	var s = main.match_session
	var bat = main.bat
	var got := false
	for attempt in 6:
		# Wait until a rally stroke is planned and 0.12 s away.
		var guard := 0
		while guard < 900:
			guard += 1
			await _frame()
			if not bot.plan.is_empty() and not bot.plan.get("serve", false) \
					and s.clock + DT >= float(bot.plan.tc) - 0.12:
				break
		if guard >= 900:
			break
		var frames: Array = []
		var lunges: Array = []
		var hit_at := -1
		for k in 20:
			var evs: Array = await _frame()
			for e in evs:
				if e.type == "hit" and e.id == 0:
					hit_at = k
			var pv: Node3D = bat.get_node("Pivot")
			var im: Image = await _grab()
			var lunge: float = (bat.visual_offset - bat.arc_offset(bat.contact_pos)).length()
			frames.append([im, cam.unproject_position(pv.global_position)])
			lunges.append(lunge)
			var sw: Dictionary = s.current_swipe()
			print("  swing frame %02d: swipe %.2f m/s, roll %.1f deg, drawn offset from contact %.3f m (lunge+follow %.3f), face %s%s" % [
					k, float(sw.get("speed", 0.0)), bat.roll_deg, bat.visual_offset.length(), lunge, _face(pv),
					"  <- contact" if hit_at == k else ""])
		if hit_at < 0:
			print("  attempt %d: no player contact in the window, retrying" % attempt)
			continue
		got = true
		var best := 0
		for k in frames.size():
			_save(frames[k][0], "swing_seq_%02d" % k)
			if lunges[k] > lunges[best]:
				best = k
		_save(frames[best][0], "swing_lunge")
		print("  swing_lunge = frame %02d (lunge+follow %.3f m), contact at frame %02d" % [best, lunges[best], hit_at])
		# Full frames, downscaled to a third, so the bat's whole travel shows.
		var picks := [0, 3, 6, 8, 10, 12, 15, 19]
		var w := 480
		var h := 300
		var strip := Image.create(w * 4, h * 2, false, Image.FORMAT_RGBA8)
		for j in picks.size():
			var im2: Image = frames[picks[j]][0].duplicate()
			im2.resize(w, h, Image.INTERPOLATE_BILINEAR)
			strip.blit_rect(im2, Rect2i(0, 0, w, h), Vector2i((j % 4) * w, (j / 4) * h))
		print("  swing_seq_strip: frames %s (row-major), contact = frame %02d" % [picks, hit_at])
		_save(strip, "swing_seq_strip")
		_gate("swing_lunge_seen", lunges.max() > 0.04, "largest lunge+follow offset %.3f m" % lunges.max())
		break
	_gate("swing_contact", got, "a fast cross-court player stroke hit the ball inside the capture window")
