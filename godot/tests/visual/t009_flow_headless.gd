extends SceneTree
## T009 flow checks that need no screenshots (run headless; also works windowed):
##   a. first launch, tutorial declined: Tutorial offer -> Calibration (Skip) -> Title, and the
##      settings file now exists (the next launch opens the Title)
##   b. Practice menu -> target-ring practice: three rings, ring scoring, Esc pause, quit
##   c. Quick match with the landing marker on and the orange ball: the marker appears on the
##      player's half while the ball comes in; the ball material is orange
##   d. direct launch with match flags (tools/play.sh path): the app starts the match at once
## Profile user://test_t009_flow/ (wiped first).
##   Godot --headless --path godot -s res://tests/visual/t009_flow_headless.gd

const PlayerBot := preload("res://scripts/match/player_bot.gd")
const GameConfigScript := preload("res://scripts/game_config.gd")
const TS := preload("res://scripts/sim/table_spec.gd")
const APP := preload("res://scenes/ui/app.tscn")
const PROFILE := "test_t009_flow"

var app
var cfg
var _fail := 0


func _initialize() -> void:
	create_timer(300.0, true, false, true).timeout.connect(func() -> void:
		print("T009_FLOW FAIL watchdog")
		quit(2))
	_run.call_deferred()


func _gate(name: String, ok: bool, detail: String = "") -> void:
	if not ok:
		_fail += 1
	print("%s %s%s" % ["PASS" if ok else "FAIL", name, (": " + detail) if detail != "" else ""])


func _wait(sec: float) -> void:
	await create_timer(sec, true, false, true).timeout


func _until(cond: Callable, timeout: float) -> float:
	var t0 := Time.get_ticks_msec()
	while not cond.call():
		if Time.get_ticks_msec() - t0 > timeout * 1000.0:
			return -1.0
		await process_frame
	return (Time.get_ticks_msec() - t0) / 1000.0


func _factory(m) -> Callable:
	if m.mode != "match":
		return Callable()
	var bot := PlayerBot.new(77)
	return func(s, dt: float) -> Vector3: return bot.bat_for(s, dt)


func _new_app() -> void:
	app = APP.instantiate()
	app.capture_mouse = false
	app.intro = false
	app.bat_driver_factory = _factory
	root.add_child(app)


func _drop_app() -> void:
	app.queue_free()
	await process_frame
	await process_frame


func _reset_config() -> void:
	var fresh = GameConfigScript.new()
	for k in GameConfigScript.SAVED:
		cfg.set(k, fresh.get(k))
	cfg.venue = fresh.venue
	cfg.explicit = {}
	fresh.free()


func _run() -> void:
	cfg = root.get_node("GameConfig")
	cfg.profile = PROFILE
	var d := ProjectSettings.globalize_path("user://%s/" % PROFILE)
	if DirAccess.dir_exists_absolute(d):
		for f in DirAccess.get_files_at(d):
			DirAccess.remove_absolute(d.path_join(f))
	_reset_config()
	await _first_launch_declined()
	await _practice_targets()
	await _marker_and_ball()
	await _direct_launch()
	print("T009_FLOW %s (%d failures)" % ["PASS" if _fail == 0 else "FAIL", _fail])
	quit(0 if _fail == 0 else 1)


func _first_launch_declined() -> void:
	print("== a. first launch, tutorial declined")
	_new_app()
	await _wait(0.4)
	var s0: String = app.screen_name
	app.screen.no_button.pressed.emit()
	await _wait(0.3)
	var s1: String = app.screen_name
	app.screen.skip()
	await _wait(0.3)
	var s2: String = app.screen_name
	_gate("first_launch_declined_order", s0 == "tutorial_offer" and s1 == "calibration" and s2 == "title" and app.state == "menu",
			"%s -> %s -> %s; steps %s" % [s0, s1, s2, app.steps])
	_gate("first_launch_saves_settings", FileAccess.file_exists(cfg.settings_path()) and cfg.first_launch_done and not cfg.tutorial_done,
			"file %s first_launch_done %s tutorial_done %s" % [FileAccess.file_exists(cfg.settings_path()), cfg.first_launch_done, cfg.tutorial_done])
	await _drop_app()
	_new_app()
	await _wait(0.3)
	_gate("second_launch_opens_title", app.screen_name == "title", app.screen_name)


func _practice_targets() -> void:
	print("== b. practice, target rings")
	app.screen.buttons.practice.pressed.emit()
	await _wait(0.3)
	var pm = app.screen
	for b in pm.mode_row.get_children():
		if b.get_meta("id") == true:
			b.button_pressed = true
	for b in pm.drill_row.get_children():
		if b.get_meta("id") == "topspin":
			b.button_pressed = true
	pm.start_button.pressed.emit()
	await _until(func() -> bool: return app.state == "game" and not app._busy, 5.0)
	var g = app.game
	var t = g.targets
	var pts := [t.points_for(Vector2(-0.42, -0.95)), t.points_for(Vector2(0.5, -0.9)), t.points_for(Vector2(0.0, 0.5)), t.points_for(Vector2(0.0, -0.4))]
	_gate("practice_target_rings", g.mode == "practice" and g.drill == "topspin" and t != null and t.rings.size() == 3 \
			and pts == [150, 100, 0, 100], "mode %s drill %s rings %d; points for bull / ring / near half / ring 3: %s" % [
			g.mode, g.drill, t.rings.size(), pts])
	# A scored return through the event path.
	g.session.last_shot = {"landing": Vector2(0.42, -0.95)}
	t.on_events([{"type": "hit"}, {"type": "result", "result": "in"}], g.session)
	_gate("practice_target_scores", t.score == 150 and t.hits == 1 and t.shots == 1, "score %d hits %d shots %d" % [t.score, t.hits, t.shots])
	var ev := InputEventKey.new()
	ev.keycode = KEY_ESCAPE
	ev.pressed = true
	Input.parse_input_event(ev)
	await process_frame
	ev = ev.duplicate()
	ev.pressed = false
	Input.parse_input_event(ev)
	await _wait(0.2)
	_gate("practice_esc_pause", app.screen_name == "pause" and app.paused, app.screen_name)
	app.screen.buttons.quit.pressed.emit()
	await _until(func() -> bool: return app.state == "menu" and app.screen_name == "title", 5.0)
	_gate("practice_quit_to_menu", app.screen_name == "title" and app.game == null, app.screen_name)


func _marker_and_ball() -> void:
	print("== c. landing marker and ball colour")
	cfg.landing_marker = true
	cfg.ball_colour = "orange"
	app.settings_changed()
	app.start_quick({"mode": "match", "venue": "grand_dome", "level": 0, "style": "defender", "best_of": 1})
	await _until(func() -> bool: return app.state == "game" and not app._busy, 5.0)
	var g = app.game
	var mat := g.ball.get_surface_override_material(0) as StandardMaterial3D
	var seen := [false, Vector3.ZERO, 0]
	var w := await _until(func() -> bool:
		if g.landing_marker.visible:
			seen[0] = true
			seen[1] = g.landing_marker.position
		seen[2] += 1
		return seen[0], 30.0)
	var p: Vector3 = seen[1]
	_gate("landing_marker_shows_on_player_half", w >= 0.0 and p.z > 0.0 and p.z < TS.HALF_L and absf(p.x) <= TS.HALF_W + 0.01,
			"visible after %.1f s at %s" % [w, p])
	_gate("ball_colour_orange", mat != null and mat.albedo_color.r > 0.9 and mat.albedo_color.b < 0.3, "albedo %s" % [mat.albedo_color if mat else null])
	_gate("hud_level_name", g.match_hud._name_o.text == "ROOKIE · DEFENDER", g.match_hud._name_o.text)
	cfg.landing_marker = false
	app.settings_changed()
	await _wait(0.3)
	_gate("landing_marker_off_live", not g.landing_marker.visible and not g.show_landing_marker, "visible %s" % g.landing_marker.visible)
	app.quit_to_menu()
	await _until(func() -> bool: return app.state == "menu", 5.0)
	await _drop_app()


func _direct_launch() -> void:
	print("== d. direct launch with flags")
	_reset_config()
	cfg.apply_cmdline(PackedStringArray(["--venue=snow_lodge", "--level=2", "--best-of=1"]))
	_new_app()
	await _wait(0.5)
	_gate("direct_launch_starts_match", app.state == "game" and app.game != null and app.game.venue_id == "snow_lodge" \
			and app.game.ai_level == 2 and app.game.best_of == 1 and app.screen == null, "state %s venue %s level %s best_of %s steps %s" % [
			app.state, app.game.venue_id if app.game else "-", app.game.ai_level if app.game else "-", app.game.best_of if app.game else "-", app.steps])
	cfg.explicit = {}
	await _drop_app()
