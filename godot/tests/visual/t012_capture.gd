extends SceneTree
## T012 acceptance 3: windowed, minimized (TestWindow) captures of the integrated match from
## the play camera, per venue, during a live rally (ball mid-flight, the player's ribbon on a
## fast swing, HUD on). The player is the T004 PlayerBot fed through injected mouse motion (the
## real cursor -> bat path); the opponent is the AI (level 1 all-round); solves run async as in
## the game. Saves to docs/inspection/T012/:
##   <venue>_play.png      a few frames after a fast player stroke
##   match_intro.png       the match-start fly-in, 30 % in (grand_dome)
##   smash_fx.png          a player smash >= 16 m/s: big-shot FX, shake, slow-mo (grand_dome)
##   point_callout.png     the centre callout after a point (grand_dome)
## and prints framing numbers (T003 gates: near edge 0.50-0.55 of the width, whole table in
## frame, bat under the cursor and in the lower foreground) plus where the far barrier's top
## sits (the venue shows above it).
##   Godot --path godot -s res://tests/visual/t012_capture.gd [-- --venue=id[,id]] [--tag=v2] [--show]

const TestWindow := preload("res://tests/test_window.gd")
const TS := preload("res://scripts/sim/table_spec.gd")
const PlayerBot := preload("res://scripts/match/player_bot.gd")
const HitSurface := preload("res://scripts/player/hit_surface.gd")
const VenueBuilder := preload("res://scripts/venue/venue_builder.gd")
const OUT_DIR := "res://../docs/inspection/T012/"
const ALL := ["neon_rooftop", "sunset_boardwalk", "snow_lodge", "grand_dome", "arcade_hall"]
const DT := 1.0 / 60.0

var _fail := 0
var _tag := ""
var main
var cam: Camera3D
var bot: PlayerBot


func _initialize() -> void:
	create_timer(400.0, true, false, true).timeout.connect(func() -> void:
		print("T012_CAPTURE FAIL watchdog")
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


func _frame() -> Array:
	var s = main.match_session
	var p: Vector3 = bot.bat_for(s, DT)
	if not bot.plan.is_empty() and not bot.plan.get("serve", false):
		# A fuller, human-like stroke than the bot's minimal 0.1 s swipe: wind up 0.22 s
		# before the contact and follow through 0.1 s (same plane, speed and contact).
		var tt := clampf(s.clock + DT - float(bot.plan.tc), -0.22, 0.1)
		p = HitSurface.clamp_point(bot.plan.c + bot.plan.dir * bot.plan.speed * tt, s.surface_shift)
	_move_cursor(cam.unproject_position(p))
	await process_frame
	return main.tick(DT)


func _save(img: Image, name: String) -> void:
	var path := ProjectSettings.globalize_path(OUT_DIR + name + _tag + ".png")
	img.save_png(path)
	print("saved %s" % path)


## Frames until cond(events) or max_frames; returns the frames run (-1 = never).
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
	var ids: Array = Array(_arg("venue", ",".join(ALL)).split(","))
	for id in ids:
		await _venue(id)
	print("T012_CAPTURE %s (%d failures)" % ["PASS" if _fail == 0 else "FAIL", _fail])
	quit(0 if _fail == 0 else 1)


func _venue(id: String) -> void:
	main = load("res://scenes/main.tscn").instantiate()
	main.mode = "match"
	main.autoplay = false
	main.capture_mouse = false
	main.venue_id = id
	main.ai_level = 1
	main.ai_style = "allround"
	main.machine_seed = 21
	main.intro = false
	main.sound = false
	root.add_child(main)
	cam = main.play_camera
	bot = PlayerBot.new(5)
	bot.speed_range = Vector2(3.6, 4.6) # brisk strokes: the ribbon shows
	for i in 20: # probe + radiance settle
		RenderingServer.force_draw(false, DT)
		await process_frame
	var vs: Vector2 = root.get_visible_rect().size
	var s = main.match_session

	# Framing (T003 contract) and where the venue shows.
	var nl := cam.unproject_position(Vector3(-TS.HALF_W, TS.TOP_Y, TS.HALF_L)) / vs
	var nr := cam.unproject_position(Vector3(TS.HALF_W, TS.TOP_Y, TS.HALF_L)) / vs
	var fl := cam.unproject_position(Vector3(-TS.HALF_W, TS.TOP_Y, -TS.HALF_L)) / vs
	var fr := cam.unproject_position(Vector3(TS.HALF_W, TS.TOP_Y, -TS.HALF_L)) / vs
	var bar := cam.unproject_position(Vector3(0, VenueBuilder.BH, -VenueBuilder.BZ)) / vs
	var inside := true
	for c in [nl, nr, fl, fr]:
		inside = inside and c.x > 0.0 and c.x < 1.0 and c.y > 0.0 and c.y < 1.0
	if id == ids_first():
		_gate("near_edge_width", nr.x - nl.x >= 0.50 and nr.x - nl.x <= 0.55, "%.3f of the width (0.50-0.55), near edge at y %.3f" % [nr.x - nl.x, nl.y])
		_gate("table_fully_visible", inside, "corners near %s %s far %s %s" % [nl, nr, fl, fr])
		_gate("venue_above_far_barrier", bar.y >= 0.14 and bar.y <= 0.24, "far barrier top at y %.3f of the height: the top %.0f %% of the screen shows the venue behind it (T006: 0.03)" % [bar.y, bar.y * 100.0])

	# Live rally: a player stroke with the ribbon on, ball in flight.
	var got := false
	for attempt in 6:
		var n := await _until(func(evs: Array) -> bool: return _player_hit(evs, 9.0), 900)
		if n < 0:
			break
		if "--strip" in OS.get_cmdline_user_args() and attempt == 0:
			# Debug strip: the frames right after the stroke, cropped around the bat.
			var strip := Image.create(6 * 480, 420, false, Image.FORMAT_RGBA8)
			for k in 6:
				var im := TestWindow.capture(root.get_viewport())
				im.convert(Image.FORMAT_RGBA8)
				var bc0 := cam.unproject_position(main.bat.global_position)
				var r := Rect2i(Vector2i(int(bc0.x) - 240, int(bc0.y) - 260), Vector2i(480, 420))
				r.position = r.position.clamp(Vector2i.ZERO, Vector2i(im.get_width() - 480, im.get_height() - 420))
				strip.blit_rect(im, r, Vector2i(k * 480, 0))
				await _frame()
			_save(strip, "%s_ribbon_strip" % id)
		# First frame where the ball is in flight, clear of the player's bat on screen, with the
		# ribbon still drawn.
		for k in 14:
			await _frame()
			var b: Vector3 = main.ball.global_position
			var flying: bool = s.phase == "rally" and b.y > TS.TOP_Y + 0.05 and s.sim.vel.length() > 3.0
			var clear := cam.unproject_position(b).distance_to(cam.unproject_position(main.bat.global_position)) > 150.0
			if flying and clear and main.ribbon_player.vertex_count > 0:
				got = true
				break
		if got:
			break
	var img := TestWindow.capture(root.get_viewport())
	_save(img, "%s_play" % id)
	var bc := cam.unproject_position(main.bat.contact_pos)
	_gate("%s_live_rally_capture" % id, got, "phase %s, ball %s at %.1f m/s, player ribbon %d verts, opponent ribbon %d verts, trail %d verts; HUD '%s'" % [
			s.phase, main.ball.global_position, s.sim.vel.length(), main.ribbon_player.vertex_count,
			main.ribbon_opp.vertex_count, main.trail.vertex_count, main.match_hud.opponent_name])
	var shown: String = main.match_hud._name_o.text
	_gate("%s_hud_label_names_ai" % id, shown == "CLUB · ALL-ROUND", "drawn opponent label '%s' (the label itself, not hud.opponent_name)" % shown)
	_gate("%s_bat_under_cursor" % id, bc.distance_to(main.bat.cursor) < 2.0,
			"bat %.1f px from the cursor (bat centre at y %.3f, near edge %.3f)" % [bc.distance_to(main.bat.cursor), bc.y / vs.y, nl.y])

	if id == "grand_dome":
		await _extras()
	main.queue_free()
	await process_frame
	await process_frame


func ids_first() -> String:
	return Array(_arg("venue", ",".join(ALL)).split(","))[0]


func _extras() -> void:
	var s = main.match_session
	# Point callout: the next decided point, ~0.3 s later.
	var n := await _until(func(evs: Array) -> bool:
		for e in evs:
			if e.type == "point":
				return true
		return false, 2400)
	for k in 18:
		await _frame()
	_save(TestWindow.capture(root.get_viewport()), "point_callout")
	_gate("point_callout", n > 0 and main.match_hud.callout_visible(), "callout visible %s after %d frames" % [main.match_hud.callout_visible(), n])

	# Smash: a very fast player stroke (>= 16 m/s: big-shot FX; >= 18: slow-mo).
	bot.speed_range = Vector2(7.5, 8.5)
	bot.angle_deg = 8.0
	var shakes := [0]
	main.hit_fx.shake_requested.connect(func(_a: float, _b: float) -> void: shakes[0] += 1)
	var big0: int = main.hit_fx.big_total
	var m := await _until(func(evs: Array) -> bool: return _player_hit(evs, 16.0), 2400)
	await _frame()
	_save(TestWindow.capture(root.get_viewport()), "smash_fx")
	_gate("smash_fx", m > 0 and main.hit_fx.big_total > big0, "big shots %d -> %d, shake requests %d, slow-mo active %s (factor %.2f), smash slow-mos %d, ball %.1f m/s" % [
			big0, main.hit_fx.big_total, shakes[0], main.slowmo.active, main.slowmo.current_factor(),
			main.slowmo_counts.smash, s.sim.vel.length()])
	for k in 60:
		await _frame()

	# Match intro: the fly-in from the wide shot, 30 % in.
	main.play_camera.start_intro(2.4)
	main.play_camera.update_view(0.72)
	_save(TestWindow.capture(root.get_viewport()), "match_intro")
	var at: Vector3 = main.play_camera.global_position
	var fv: float = main.play_camera.fov
	main.play_camera.end_intro()
	_gate("match_intro", at.distance_to(main.play_camera.eye) > 1.0, "camera at %s fov %.1f 30 %% into the fly-in (play pose %s fov %.1f)" % [
			at, fv, main.play_camera.eye, main.play_camera.fov_deg])
