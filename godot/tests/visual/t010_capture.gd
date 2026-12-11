extends SceneTree
## T010 windowed, minimized (TestWindow) captures from the play camera, saved to
## docs/inspection/T010/ (suffix from --tag=):
##   --ribbon   ribbon_<venue>.png: a fast cross-court forehand (cursor curving from low right up
##              through the ball to the upper left, wind-up 0.2 s, follow-through 0.12 s) a few
##              frames after contact; ribbon_strip_<venue>.png: 6 frames from the contact,
##              cropped round the bat. Gates: ribbon drawn, ball not covered (the ball's pixel
##              keeps its colour with the ribbon on vs the ribbon hidden in the same frame).
##   --framing  play_<venue>.png for every venue (live rally, HUD on) and the framing numbers:
##              near edge width (T003: 0.50-0.55), table inside the frame, far barrier top
##              (venue above it: 15-20 % of the height), barrier band height on screen and
##              where the venue name sits.
##   Godot --path godot -s res://tests/visual/t010_capture.gd -- --ribbon|--framing
##         [--venue=id[,id]] [--tag=v1] [--show]

const TestWindow := preload("res://tests/test_window.gd")
const TS := preload("res://scripts/sim/table_spec.gd")
const PlayerBot := preload("res://scripts/match/player_bot.gd")
const HitSurface := preload("res://scripts/player/hit_surface.gd")
const VenueBuilder := preload("res://scripts/venue/venue_builder.gd")
const OUT_DIR := "res://../docs/inspection/T010/"
const ALL := ["neon_rooftop", "sunset_boardwalk", "snow_lodge", "grand_dome", "arcade_hall"]
const DT := 1.0 / 60.0

var _fail := 0
var _tag := ""
var main
var cam: Camera3D
var bot: PlayerBot
var cross_court := false


func _initialize() -> void:
	create_timer(500.0, true, false, true).timeout.connect(func() -> void:
		print("T010_CAPTURE FAIL watchdog")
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


func _move_cursor(screen: Vector2) -> void:
	var ev := InputEventMouseMotion.new()
	ev.position = screen
	ev.global_position = screen
	Input.parse_input_event(ev)


## Bat for this frame. Rally strokes are drawn as a human-like swing round the bot's planned
## contact: with cross_court, a curved forehand (low right -> up-left through the ball, the
## curve bending further left in the follow-through), else the bot's straight stroke with a
## fuller wind-up (as T012's capture).
func _frame() -> Array:
	var s = main.match_session
	var p: Vector3 = bot.bat_for(s, DT)
	if not bot.plan.is_empty() and not bot.plan.get("serve", false):
		var tt := clampf(s.clock + DT - float(bot.plan.tc), -0.2, 0.12)
		if cross_court:
			var up := HitSurface.up_dir()
			var a := deg_to_rad(-38.0)
			var dir := up * cos(a) + Vector3.RIGHT * sin(a)
			var bend := Vector3.RIGHT * -1.0
			var sp: float = bot.plan.speed
			p = bot.plan.c + dir * sp * tt + bend * 9.0 * tt * tt * signf(tt)
		else:
			p = bot.plan.c + bot.plan.dir * bot.plan.speed * tt
		p = HitSurface.clamp_point(p, s.surface_shift)
	_move_cursor(cam.unproject_position(p))
	await process_frame
	return main.tick(DT)


func _save(img: Image, name: String) -> String:
	var path := ProjectSettings.globalize_path(OUT_DIR + name + _tag + ".png")
	img.save_png(path)
	print("saved %s" % path)
	return path


func _until(cond: Callable, max_frames: int) -> int:
	for i in max_frames:
		var evs: Array = await _frame()
		if cond.call(evs):
			return i + 1
	return -1


func _player_hit(evs: Array, min_speed: float = 0.0) -> bool:
	for e in evs:
		if e.type == "hit" and e.id == 0 and not e.get("serve", false):
			var v: Vector3 = e.shot.get("vel", Vector3.ZERO)
			if v.length() >= min_speed:
				return true
	return false


func _run() -> void:
	TestWindow.prepare(root)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	_tag = _arg("tag", "")
	if _tag != "":
		_tag = "_" + _tag
	var args := OS.get_cmdline_user_args()
	if "--ribbon" in args:
		for id in Array(_arg("venue", "grand_dome,neon_rooftop").split(",")):
			await _ribbon(id)
	if "--framing" in args:
		for id in Array(_arg("venue", ",".join(ALL)).split(",")):
			await _framing(id)
	print("T010_CAPTURE %s (%d failures)" % ["PASS" if _fail == 0 else "FAIL", _fail])
	quit(0 if _fail == 0 else 1)


func _start(id: String, seed_value: int) -> void:
	main = load("res://scenes/main.tscn").instantiate()
	if not ("match_session" in main):
		_gate("main_scene_loads", false, "main.tscn's script did not load")
		print("T010_CAPTURE FAIL (main.gd did not load)")
		quit(1)
		return
	main.mode = "match"
	main.autoplay = false
	main.capture_mouse = false
	main.venue_id = id
	main.ai_level = 1
	main.ai_style = "allround"
	main.machine_seed = seed_value
	main.intro = false
	main.sound = false
	root.add_child(main)
	cam = main.play_camera
	bot = PlayerBot.new(5)
	bot.speed_range = Vector2(4.2, 5.0)
	bot.angle_deg = 5.0
	for i in 20:
		RenderingServer.force_draw(false, DT)
		await process_frame


func _stop() -> void:
	main.queue_free()
	await process_frame
	await process_frame


func _ribbon(id: String) -> void:
	await _start(id, 21)
	cross_court = true
	var s = main.match_session
	var got := false
	var covered := false
	var detail := ""
	for attempt in 8:
		var n := await _until(func(evs: Array) -> bool: return _player_hit(evs, 7.0), 900)
		if n < 0:
			break
		# Strip: the contact frame and the 5 after, cropped around the bat.
		var strip := Image.create(6 * 480, 420, false, Image.FORMAT_RGBA8)
		var frames: Array = []
		for k in 6:
			var im := TestWindow.capture(root.get_viewport())
			im.convert(Image.FORMAT_RGBA8)
			var bc0 := cam.unproject_position(main.bat.global_position)
			var r := Rect2i(Vector2i(int(bc0.x) - 300, int(bc0.y) - 300), Vector2i(480, 420))
			r.position = r.position.clamp(Vector2i.ZERO, Vector2i(im.get_width() - 480, im.get_height() - 420))
			strip.blit_rect(im, r, Vector2i(k * 480, 0))
			frames.append(main.ribbon_player.vertex_count)
			# Ball not covered: its pixel with the ribbon drawn vs hidden, same frame.
			var bp := cam.unproject_position(main.ball.global_position)
			var bi := Vector2i(clampi(int(bp.x), 0, im.get_width() - 1), clampi(int(bp.y), 0, im.get_height() - 1))
			if main.ribbon_player.visible:
				main.ribbon_player.visible = false
				var im2 := TestWindow.capture(root.get_viewport())
				main.ribbon_player.visible = true
				var c1 := im.get_pixelv(bi)
				var c2 := im2.get_pixelv(bi)
				var dc := Vector3(c1.r - c2.r, c1.g - c2.g, c1.b - c2.b).length()
				if dc > 0.12:
					covered = true
					detail += " frame %d ball pixel changed by %.2f;" % [k, dc]
			if k == 3:
				_save(im, "ribbon_%s" % id)
			await _frame()
		_save(strip, "ribbon_strip_%s" % id)
		got = frames.max() > 0
		print("  ribbon vertex counts over the 6 frames: %s" % [frames])
		if got:
			break
	_gate("%s_ribbon_drawn" % id, got, "player ribbon drawn on a cross-court swing")
	_gate("%s_ribbon_never_covers_ball" % id, not covered, "ball pixel unchanged by the ribbon" + detail)
	await _stop()


func _framing(id: String) -> void:
	await _start(id, 21)
	cross_court = false
	var s = main.match_session
	var vs: Vector2 = root.get_visible_rect().size
	var nl := cam.unproject_position(Vector3(-TS.HALF_W, TS.TOP_Y, TS.HALF_L)) / vs
	var nr := cam.unproject_position(Vector3(TS.HALF_W, TS.TOP_Y, TS.HALF_L)) / vs
	var fl := cam.unproject_position(Vector3(-TS.HALF_W, TS.TOP_Y, -TS.HALF_L)) / vs
	var fr := cam.unproject_position(Vector3(TS.HALF_W, TS.TOP_Y, -TS.HALF_L)) / vs
	var bar_top := cam.unproject_position(Vector3(0, VenueBuilder.BH, -VenueBuilder.BZ)) / vs
	var bar_bot := cam.unproject_position(Vector3(0, 0.0, -VenueBuilder.BZ)) / vs
	var inside := true
	for c in [nl, nr, fl, fr]:
		inside = inside and c.x > 0.0 and c.x < 1.0 and c.y > 0.0 and c.y < 1.0
	_gate("%s_near_edge_width" % id, nr.x - nl.x >= 0.50 and nr.x - nl.x <= 0.55, "%.3f of the width (0.50-0.55), near edge at y %.3f" % [nr.x - nl.x, nl.y])
	_gate("%s_table_fully_visible" % id, inside, "corners near %s %s far %s %s" % [nl, nr, fl, fr])
	_gate("%s_venue_above_far_barrier" % id, bar_top.y >= 0.15 and bar_top.y <= 0.20,
			"far barrier top at y %.3f: the top %.1f %% shows the venue (gate 15-20 %%)" % [bar_top.y, bar_top.y * 100.0])
	var band := bar_bot.y - bar_top.y
	var far_top: float = minf(fl.y, fr.y)
	print("  %s barrier band on screen: y %.3f-%.3f (%.1f %% of the height, BH %.2f m at z -%.2f); far table edge at y %.3f; band bottom to far edge gap %.3f" % [
			id, bar_top.y, bar_bot.y, band * 100.0, VenueBuilder.BH, VenueBuilder.BZ, far_top, far_top - bar_bot.y])
	var got := false
	for attempt in 6:
		var n := await _until(func(evs: Array) -> bool: return _player_hit(evs, 8.0), 900)
		if n < 0:
			break
		for k in 14:
			await _frame()
			var b: Vector3 = main.ball.global_position
			var flying: bool = s.phase == "rally" and b.y > TS.TOP_Y + 0.05 and s.sim.vel.length() > 3.0
			var clear := cam.unproject_position(b).distance_to(cam.unproject_position(main.bat.global_position)) > 150.0
			if flying and clear:
				got = true
				break
		if got:
			break
	_save(TestWindow.capture(root.get_viewport()), "play_%s" % id)
	_gate("%s_live_rally_capture" % id, got, "phase %s, HUD '%s'" % [s.phase, main.match_hud._name_o.text])
	await _stop()
