extends SceneTree
## T004 acceptance 5: windowed, minimized (TestWindow) run of main.tscn in match mode.
##   Godot --path godot -s res://tests/visual/t004_capture.gd [-- --show] [-- --tag=name]
## Frames are stepped by hand at 1/60 s (main.autoplay = false, main.tick()); before each frame
## an InputEventMouseMotion is injected at the screen position the PlayerBot wants the bat at
## (so the real cursor -> bat path runs). Saves to docs/inspection/T004/:
##   serve_ready.png      player to serve, ball resting above the bat, hint pill
##   hud_rally.png        mid-rally, ball in flight, score bar with serve dot and pips
##   callout.png          the centre callout just after a point
##   hud_match_point.png  2nd game of best of 3 at 10-8 with 1-0 in games: MATCH POINT tag
##   practice_hud.png     the restyled practice HUD (same theme), for the side-by-side
##   hud_vs_practice.png  match HUD and practice HUD side by side (ART_BIBLE 6 rule)
## and prints layout numbers (HUD rectangles vs the lower third, the table's far end).
## Exit 0 when every gate passes.

const TestWindow := preload("res://tests/test_window.gd")
const TS := preload("res://scripts/sim/table_spec.gd")
const PlayerBot := preload("res://scripts/match/player_bot.gd")
const OUT_DIR := "res://../docs/inspection/T004/"

var _fail := 0
var main
var cam: Camera3D
var bot: PlayerBot
var _tag := ""


func _initialize() -> void:
	create_timer(150.0, true, false, true).timeout.connect(func() -> void:
		print("T004_CAPTURE FAIL watchdog")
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


## One 1/60 s frame with the bot's bat position fed through the cursor.
func _frame() -> Array:
	var s = main.match_session
	var p: Vector3 = bot.bat_for(s, 1.0 / 60.0)
	_move_cursor(cam.unproject_position(p))
	await process_frame
	return main.tick(1.0 / 60.0)


func _save(img: Image, name: String) -> String:
	var path := ProjectSettings.globalize_path(OUT_DIR + name.trim_suffix(".png") + _tag + ".png")
	img.save_png(path)
	print("saved %s (%dx%d)" % [path, img.get_width(), img.get_height()])
	return path


## Runs frames until cond(events) is true or max_frames pass. Returns the frames run.
func _until(cond: Callable, max_frames: int) -> int:
	for i in max_frames:
		var evs: Array = await _frame()
		if cond.call(evs):
			return i + 1
	return -1


## Screen rectangle of the opponent's bat model (its mesh AABBs projected).
func _opp_rect() -> Rect2:
	var r := Rect2()
	var first := true
	for mi in main.opp_bat.find_children("*", "MeshInstance3D", true, false):
		if mi.name.begins_with("OpponentBatShadow"):
			continue
		var bb: AABB = mi.get_aabb()
		for i in 8:
			var sp := cam.unproject_position(mi.global_transform * bb.get_endpoint(i))
			if first:
				r = Rect2(sp, Vector2.ZERO)
				first = false
			else:
				r = r.expand(sp)
	return r


## The bat's blade (upper 60 % of its screen box) must not be hidden by the HUD for more than
## 15 % of its area.
func _opp_clear(top: Rect2) -> bool:
	var r := _opp_rect()
	var blade := Rect2(r.position, Vector2(r.size.x, r.size.y * 0.6))
	var ov := blade.intersection(top)
	return blade.get_area() > 0.0 and ov.get_area() <= 0.15 * blade.get_area()


func _opp_detail(top: Rect2) -> String:
	var r := _opp_rect()
	var blade := Rect2(r.position, Vector2(r.size.x, r.size.y * 0.6))
	var ov := blade.intersection(top)
	return "opponent bat on screen %s, blade %s, HUD %s, blade area under the HUD %.0f%%" % [
			r, blade, top, 100.0 * ov.get_area() / maxf(1.0, blade.get_area())]


func _run() -> void:
	TestWindow.prepare(root)
	_tag = _arg("tag", "")
	if _tag != "":
		_tag = "_" + _tag
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	main = load("res://scenes/main.tscn").instantiate()
	main.mode = "match"
	main.autoplay = false
	main.capture_mouse = false
	main.machine_seed = 4
	main.best_of = 3
	root.add_child(main)
	cam = main.play_camera
	bot = PlayerBot.new(11)
	for i in 5:
		await process_frame
	var s = main.match_session
	var hud = main.match_hud
	var vs: Vector2 = root.get_visible_rect().size
	print("viewport %s" % vs)

	# --- 1. serve ready (bot holds still before tossing)
	s.score.set_score([3, 2], [0, 0], 0)
	s.referee.start_point(s.score.server)
	hud.show_score(s.score)
	bot.toss_wait = 99.0
	for i in 30:
		await _frame()
	var img := TestWindow.capture(root)
	_save(img, "serve_ready.png")
	var ball_scr := cam.unproject_position(main.ball.position)
	var bat_scr := cam.unproject_position(main.bat.contact_pos)
	_gate("serve_ball_above_bat", s.phase == "serve_ready" and main.ball.visible and ball_scr.y < bat_scr.y - 10.0,
			"phase %s, ball on screen %s, bat centre %s (ball %.0f px above), hint '%s'" % [
			s.phase, ball_scr, bat_scr, bat_scr.y - ball_scr.y, hud.hint_text()])
	var top: Rect2 = hud.top_rect()
	var far_end := cam.unproject_position(Vector3(0, TS.TOP_Y, -TS.HALF_L))
	_gate("hud_clear_of_lower_third", top.end.y < vs.y * 0.5,
			"score bar + tag + hint occupy %s (bottom at %.0f px = %.2f of the height; lower third starts at %.0f); table far end line at y %.0f" % [
			top, top.end.y, top.end.y / vs.y, vs.y * 2.0 / 3.0, far_end.y])

	_gate("opponent_bat_not_under_hud", _opp_clear(top), _opp_detail(top))

	# --- 2. serve, then a rally moment with the ball over the table
	bot.toss_wait = 0.2
	s.score.set_score([6, 4], [0, 0], 0)
	hud.show_score(s.score)
	var rally_frames := await _until(func(_e: Array) -> bool:
		return s.phase == "rally" and s.hits[0] + s.hits[1] >= 3 and absf(s.sim.pos.z) < 0.6 \
				and s.sim.pos.y > TS.TOP_Y + 0.1, 900)
	img = TestWindow.capture(root)
	_save(img, "hud_rally.png")
	_gate("rally_captured", rally_frames > 0, "rally frame reached after %d frames: hits %s, ball %s, score %s" % [
			rally_frames, s.hits, s.sim.pos, s.score.points])

	# --- 3. the next point's callout (a fallible bot, so the point ends soon)
	bot.miss_chance = 0.5
	var got_point := {}
	var pf := await _until(func(evs: Array) -> bool:
		for e in evs:
			if e.type == "point":
				got_point.merge(e) # (a lambda cannot reassign an outer local)
				return true
		return false, 2400)
	for i in 14:
		await _frame()
	img = TestWindow.capture(root)
	_save(img, "callout.png")
	var c: Array = hud.callout_for(got_point) if not got_point.is_empty() else ["?", "?", Color.WHITE]
	_gate("callout_shown", pf > 0 and hud.callout_visible(), "point after %d frames: %s -> callout '%s' / '%s'" % [
			pf, {"winner": got_point.get("winner"), "reason": got_point.get("reason")}, c[0], c[1]])

	bot.miss_chance = 0.0
	# --- 4. match point: 2nd game, 10-8, games 1-0 (after the callout has faded: tweens run on
	# real time, which a stepped test outpaces)
	await _until(func(_e: Array) -> bool: return s.phase in ["serve_ready", "bot_serve"], 400)
	while hud.callout_visible():
		await process_frame
	s.score.set_score([10, 8], [1, 0], 1)
	s.referee.start_point(s.score.server)
	s.phase = "serve_ready" if s.score.server == 0 else s.phase
	hud.show_score(s.score)
	var mp_frames := await _until(func(_e: Array) -> bool:
		return s.phase == "rally" and s.hits[0] + s.hits[1] >= 2 and absf(s.sim.pos.z) < 0.7 \
				and s.sim.pos.y > TS.TOP_Y + 0.08 and s.sim.vel.z > 0.0, 900)
	img = TestWindow.capture(root)
	_save(img, "hud_match_point.png")
	_gate("match_point_tag", s.score.tag() == "MATCH POINT" and hud._tag.visible and hud._tag_label.text == "MATCH POINT",
			"score %s games %s server %d -> tag '%s' (visible %s), frames %d" % [s.score.points, s.score.games,
			s.score.server, hud._tag_label.text, hud._tag.visible, mp_frames])
	var match_img := img
	_gate("opponent_bat_not_under_hud_rally", _opp_clear(hud.top_rect()), _opp_detail(hud.top_rect()))

	# --- 5. practice HUD with the same theme, side by side
	main.queue_free()
	await process_frame
	var pm = load("res://scenes/main.tscn").instantiate()
	pm.mode = "practice"
	pm.autoplay = false
	pm.capture_mouse = false
	pm.machine_seed = 42
	root.add_child(pm)
	for i in 5:
		await process_frame
	for i in 70:
		_move_cursor(Vector2(vs.x * 0.55, vs.y * 0.78))
		await process_frame
		pm.tick(1.0 / 60.0)
	var pimg := TestWindow.capture(root)
	_save(pimg, "practice_hud.png")
	var w := match_img.get_width()
	var h := match_img.get_height()
	var a := match_img.duplicate()
	var b := pimg.duplicate()
	a.resize(w / 2, h / 2, Image.INTERPOLATE_LANCZOS)
	b.resize(w / 2, h / 2, Image.INTERPOLATE_LANCZOS)
	var sbs := Image.create(w, h / 2, false, a.get_format())
	sbs.blit_rect(a, Rect2i(0, 0, w / 2, h / 2), Vector2i(0, 0))
	sbs.blit_rect(b, Rect2i(0, 0, w / 2, h / 2), Vector2i(w / 2, 0))
	_save(sbs, "hud_vs_practice.png")
	var ph = pm.hud
	var hint_r: Rect2 = ph._hint.get_global_rect()
	_gate("practice_hint_top_pill", hint_r.end.y < vs.y * 0.2 and hint_r.size.x < vs.x * 0.8,
			"practice hint pill at %s (was a 1200 px line at the bottom in T003)" % hint_r)

	print("T004_CAPTURE %s (%d failed)" % ["PASS" if _fail == 0 else "FAIL", _fail])
	quit(0 if _fail == 0 else 1)
