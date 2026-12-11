extends SceneTree
## T009 acceptance 2, 3, 4 (cursor) and 5: a scripted walkthrough of the real app
## (res://scenes/ui/app.tscn) in a minimized window (TestWindow), with a clean profile
## (user://test_t009_walk/, never the player's own files) and the debug short game (to 3).
##   1. first launch: Tutorial offer -> Calibration (3 scripted swings) -> Tutorial (step 1 by
##      cursor motion, steps 2-3 skipped from the pause menu path, step 5 = a real serve by the
##      scripted bot in match mode) -> Title
##   2. Title -> Quick Match -> setup (Snow Lodge, Rookie, best of 1) -> Play -> Esc pause
##      (sim frozen, cursor free) -> Esc resume -> scripted bot plays to 3 -> Results -> Menu
##   3. World Tour -> ladder -> VS card -> match -> Results -> Ladder shows the progress
##   4. Settings: change values -> "restart" (a new app instance, config reset to defaults)
##      -> the values come back from user://test_t009_walk/settings.cfg
##   5. Esc in menus never leaves the cursor captured (checked after every Esc)
## Screenshots: docs/inspection/T009/<name><tag>.png and style_check<tag>.png (4 screens).
##   Godot --path godot -s res://tests/visual/t009_walkthrough.gd [-- --tag=v2] [--show]

const TestWindow := preload("res://tests/test_window.gd")
const PlayerBot := preload("res://scripts/match/player_bot.gd")
const GameConfigScript := preload("res://scripts/game_config.gd")
const APP := preload("res://scenes/ui/app.tscn")
const OUT_DIR := "res://../docs/inspection/T009/"
const PROFILE := "test_t009_walk"

var app
var cfg
var _fail := 0
var _tag := ""
var _bot_seed := 30
var _shots := {}


func _initialize() -> void:
	create_timer(900.0, true, false, true).timeout.connect(func() -> void:
		print("T009_WALK FAIL watchdog")
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		quit(2))
	_run.call_deferred()


func _gate(name: String, ok: bool, detail: String = "") -> void:
	if not ok:
		_fail += 1
	print("%s %s%s" % ["PASS" if ok else "FAIL", name, (": " + detail) if detail != "" else ""])


func _arg(name: String, def: String) -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--%s=" % name):
			return a.trim_prefix("--%s=" % name)
	return def


func _wait(sec: float) -> void:
	await create_timer(sec, true, false, true).timeout


## Waits until cond() or timeout (s). Returns the seconds waited (-1 = timeout).
func _until(cond: Callable, timeout: float) -> float:
	var t0 := Time.get_ticks_msec()
	while not cond.call():
		if Time.get_ticks_msec() - t0 > timeout * 1000.0:
			return -1.0
		await process_frame
	return (Time.get_ticks_msec() - t0) / 1000.0


func _shot(name: String) -> void:
	var img := TestWindow.capture(root.get_viewport())
	var path := ProjectSettings.globalize_path(OUT_DIR + name + _tag + ".png")
	img.save_png(path)
	_shots[name] = img
	print("saved %s" % path)


func _key(code: Key) -> void:
	for pressed in [true, false]:
		var ev := InputEventKey.new()
		ev.keycode = code
		ev.physical_keycode = code
		ev.pressed = pressed
		Input.parse_input_event(ev)
		await process_frame


func _move_cursor(p: Vector2) -> void:
	var ev := InputEventMouseMotion.new()
	ev.position = p
	ev.global_position = p
	Input.parse_input_event(ev)


func _mouse_free() -> bool:
	return Input.mouse_mode == Input.MOUSE_MODE_VISIBLE


func _esc_in_menu(label: String) -> void:
	var before: String = app.screen_name
	await _key(KEY_ESCAPE)
	await _wait(0.3)
	_gate("esc_menu_cursor_free_%s" % label, _mouse_free(), "Esc on '%s' -> '%s', mouse_mode %d (0 = visible)" % [before, app.screen_name, Input.mouse_mode])


func _factory(m) -> Callable:
	if m.mode != "match":
		return Callable()
	_bot_seed += 1
	var bot := PlayerBot.new(_bot_seed)
	return func(s, dt: float) -> Vector3: return bot.bat_for(s, dt)


func _new_app() -> void:
	app = APP.instantiate()
	app.capture_mouse = true
	app.intro = false
	app.bat_driver_factory = _factory
	root.add_child(app)


func _wipe_profile() -> void:
	var d := ProjectSettings.globalize_path("user://%s/" % PROFILE)
	if DirAccess.dir_exists_absolute(d):
		for f in DirAccess.get_files_at(d):
			DirAccess.remove_absolute(d.path_join(f))


## Resets the GameConfig autoload's saved settings to the defaults (a fresh process).
func _reset_config() -> void:
	var fresh = GameConfigScript.new()
	for k in GameConfigScript.SAVED:
		cfg.set(k, fresh.get(k))
	cfg.venue = fresh.venue
	fresh.free()


func _run() -> void:
	TestWindow.prepare(root)
	await TestWindow.settle(root)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	_tag = _arg("tag", "")
	if _tag != "":
		_tag = "_" + _tag
	cfg = root.get_node("GameConfig")
	cfg.profile = PROFILE
	cfg.short_game = 3
	_wipe_profile()
	_reset_config()
	await _first_launch()
	await _quick_match()
	await _tour()
	await _settings_persist()
	_style_sheet()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	print("steps: %s" % [app.steps])
	print("T009_WALK %s (%d failures)" % ["PASS" if _fail == 0 else "FAIL", _fail])
	quit(0 if _fail == 0 else 1)


# ---------------------------------------------------------------- 1. first launch + tutorial

func _first_launch() -> void:
	print("== first launch (no files in user://%s/)" % PROFILE)
	var had_file := FileAccess.file_exists(cfg.settings_path())
	_new_app()
	await _wait(0.6)
	_gate("first_launch_opens_tutorial_offer", not had_file and app.screen_name == "tutorial_offer",
			"settings file before: %s, first screen '%s'" % [had_file, app.screen_name])
	_shot("tutorial_offer")
	app.screen.yes_button.pressed.emit()
	await _wait(0.5)
	_gate("first_launch_then_calibration", app.screen_name == "calibration", "screen '%s'" % app.screen_name)
	var cal = app.screen
	cal.manual_clock = true
	# Three swings at ~1800, 2300 and 2700 px/s (240 Hz samples, 0.15 s each), 0.4 s apart.
	var t := 10.0
	for sp in [1800.0, 2300.0, 2700.0]:
		var x := 300.0
		cal.add_sample(t, Vector2(x, 520))
		for i in 36:
			t += 1.0 / 240.0
			x += sp / 240.0
			cal.add_sample(t, Vector2(x, 520 - (x - 300.0) * 0.2))
		for i in 48:
			t += 1.0 / 240.0
			cal.add_sample(t, Vector2(x, 520 - (x - 300.0) * 0.2))
		cal.tick(t + 0.2)
	await _wait(0.4)
	_shot("calibration")
	var speeds: Array = cal.speeds.duplicate()
	var peaks: Array = cal.peaks_px.duplicate()
	var full_before: float = cfg.swipe_full_speed
	cal.apply_button.pressed.emit()
	_gate("calibration_measures_three_swings", speeds.size() == 3 and cfg.calibrated and cfg.swipe_full_speed != full_before,
			"peaks %s px/s -> speeds %s m/s -> swipe_full_speed %.2f (was %.2f)" % [_fmt(peaks, 0), _fmt(speeds, 2), cfg.swipe_full_speed, full_before])
	await _until(func() -> bool: return app.state == "game" and app.screen_name == "tutorial", 5.0)
	await _wait(0.5)
	_gate("first_launch_then_tutorial", app.game_kind == "tutorial" and app.screen_name == "tutorial" and app.game.mode == "practice",
			"state %s kind %s screen %s mode %s" % [app.state, app.game_kind, app.screen_name, app.game.mode])
	_shot("tutorial_step")
	# Step 1: move the bat (cursor motion -> bat), as a player would.
	var vs: Vector2 = root.get_visible_rect().size
	for i in 90:
		_move_cursor(vs * Vector2(0.3 + 0.4 * (0.5 + 0.5 * sin(i * 0.15)), 0.75))
		await process_frame
	await _wait(1.2)
	_gate("tutorial_step1_by_moving_bat", int(app.tutorial.step) >= 1, "step %d, bat travel %.2f m" % [app.tutorial.step, app.tutorial.travel])
	# Steps 2 and 3 skipped (pause menu "Skip step" path), step 3 too, then the serve in match mode.
	await _key(KEY_ESCAPE)
	await _wait(0.3)
	var paused_ok: bool = app.screen_name == "pause" and _mouse_free() and app.paused
	_gate("tutorial_esc_pause", paused_ok, "screen %s paused %s mouse_mode %d" % [app.screen_name, app.paused, Input.mouse_mode])
	app.screen.buttons.skip.pressed.emit()
	await _wait(0.4)
	app.tutorial_skip_step()
	await _wait(0.2)
	app.tutorial_skip_step()
	var w := await _until(func() -> bool: return app.state == "game" and app.game.mode == "match" and app.screen_name == "tutorial", 6.0)
	_gate("tutorial_serve_step_in_match_mode", w >= 0.0 and int(app.tutorial.step) == 4, "step %d mode %s" % [app.tutorial.step, app.game.mode if app.game else "-"])
	var w2 := await _until(func() -> bool: return app.state == "menu" and app.screen_name == "title", 40.0)
	_gate("tutorial_serve_completes_then_title", w2 >= 0.0 and "tutorial_done" in app.steps and cfg.tutorial_done,
			"%.1f s; steps %s" % [w2, app.steps])
	_gate("first_launch_order", _order(app.steps, ["screen:tutorial_offer", "screen:calibration", "game:tutorial", "screen:title"]), "%s" % [app.steps])
	_gate("settings_file_written", FileAccess.file_exists(cfg.settings_path()), cfg.settings_path())


func _order(steps: Array, want: Array) -> bool:
	var i := 0
	for s in steps:
		if i < want.size() and s == want[i]:
			i += 1
	return i == want.size()


func _fmt(a: Array, d: int) -> String:
	var out: Array = []
	for v in a:
		out.append(("%." + str(d) + "f") % v)
	return "[" + ", ".join(out) + "]"


# ---------------------------------------------------------------- 2. quick match

func _quick_match() -> void:
	print("== quick match")
	await _wait(0.5)
	_shot("title")
	_gate("title_cursor_free", _mouse_free(), "mouse_mode %d" % Input.mouse_mode)
	await _esc_in_menu("title")
	_gate("title_esc_stays", app.screen_name == "title", app.screen_name)
	app.screen.buttons.quick.pressed.emit()
	await _wait(0.4)
	await _esc_in_menu("quick_match")
	_gate("quick_match_esc_back_to_title", app.screen_name == "title", app.screen_name)
	app.screen.buttons.quick.pressed.emit()
	await _wait(0.3)
	var qm = app.screen
	qm.cards["snow_lodge"].button_pressed = true
	for b in qm.level_row.get_children():
		if b.get_meta("id") == 0:
			b.button_pressed = true
	for b in qm.best_row.get_children():
		if b.get_meta("id") == 1:
			b.button_pressed = true
	await _wait(0.6)
	_shot("quick_match")
	_gate("quick_match_setup", qm.venue == "snow_lodge" and qm.level == 0 and qm.best_of == 1 and app.backdrop.venue_id == "snow_lodge",
			"venue %s level %d style %s best_of %d backdrop %s" % [qm.venue, qm.level, qm.style, qm.best_of, app.backdrop.venue_id])
	qm.play_button.pressed.emit()
	await _until(func() -> bool: return app.state == "game" and not app._busy, 5.0)
	print("[walk] playing: %s, short game to %d" % [app.setup, cfg.short_game])
	_gate("quick_match_cursor_captured_in_play", Input.mouse_mode == Input.MOUSE_MODE_CONFINED_HIDDEN, "mouse_mode %d" % Input.mouse_mode)
	await _until(func() -> bool: return app.game.match_session.phase == "rally", 20.0)
	await _wait(0.2)
	# Pause: Esc -> menu, sim frozen, cursor free.
	await _key(KEY_ESCAPE)
	await _wait(0.1)
	var c0: float = app.game.match_session.clock
	var p0: Vector3 = app.game.ball.position
	await _wait(0.6)
	var c1: float = app.game.match_session.clock
	_shot("pause")
	_gate("pause_freezes_sim_and_frees_cursor", app.screen_name == "pause" and c0 == c1 and p0 == app.game.ball.position and _mouse_free(),
			"screen %s, session clock %.3f -> %.3f over 0.6 s, mouse_mode %d" % [app.screen_name, c0, c1, Input.mouse_mode])
	await _key(KEY_ESCAPE)
	await _wait(0.3)
	_gate("pause_esc_resumes", app.screen == null and not app.paused and app.game.match_session.clock > c1 \
			and Input.mouse_mode == Input.MOUSE_MODE_CONFINED_HIDDEN, "screen %s clock %.3f mouse_mode %d" % [app.screen_name, app.game.match_session.clock, Input.mouse_mode])
	var t := await _until(func() -> bool: return app.screen_name == "results", 240.0)
	await _wait(0.6)
	_shot("results")
	var st: Dictionary = app.stats.summary() if app.stats else {}
	_gate("quick_match_results", t > 0.0 and _mouse_free(), "%.1f s to results; result %s; stats %s" % [t, app._match_result, st])
	app.screen.buttons.menu.pressed.emit()
	await _until(func() -> bool: return app.state == "menu" and app.screen_name == "title", 5.0)
	_gate("results_menu_to_title", app.screen_name == "title" and _mouse_free(), app.screen_name)


# ---------------------------------------------------------------- 3. world tour

func _tour() -> void:
	print("== world tour")
	app.screen.buttons.tour.pressed.emit()
	await _wait(0.7)
	print("[walk] ladder before: %s" % app.screen.describe())
	_shot("tour_ladder")
	app.screen.play_button.pressed.emit()
	await _wait(0.6)
	_gate("tour_vs_card", app.screen_name == "vs", app.screen_name)
	_shot("vs_card")
	app.screen.start_button.pressed.emit()
	await _until(func() -> bool: return app.state == "game" and not app._busy, 5.0)
	print("[walk] tour match: %s" % [app.setup])
	var t := await _until(func() -> bool: return app.screen_name == "results", 240.0)
	await _wait(0.6)
	_shot("tour_results")
	var res: Dictionary = app._match_result
	print("[walk] tour result %s; stats %s" % [res, app.stats.summary()])
	app.screen.buttons.ladder.pressed.emit()
	await _until(func() -> bool: return app.state == "menu" and app.screen_name == "tour", 5.0)
	await _wait(0.6)
	var desc: String = app.screen.describe()
	print("[walk] ladder after: %s" % desc)
	_shot("tour_ladder_progress")
	var saved := TourProgressCheck.read(cfg.tour_path())
	var progressed: bool = app.tour.played == 1 and ((res.get("won", false) and app.tour.round_no == 1 and "BEATEN" in desc) \
			or (not res.get("won", false) and app.tour.round_no == 0 and app.tour.lost == 1))
	_gate("tour_progress_on_ladder_and_saved", t > 0.0 and progressed and saved == "cup=%d round=%d played=%d" % [app.tour.cup, app.tour.round_no, app.tour.played],
			"result won=%s; ladder: %s; save: %s" % [res.get("won", false), desc, saved])
	# Negative: one press of Reset does not wipe the tour (it asks to confirm).
	app.screen.reset_button.pressed.emit()
	await _wait(0.2)
	_gate("tour_reset_needs_confirm", app.tour.played == 1 and app.screen.reset_button.text == "CONFIRM RESET",
			"after one press: played %d, button '%s'" % [app.tour.played, app.screen.reset_button.text])
	await _esc_in_menu("tour")
	_gate("tour_esc_to_title", app.screen_name == "title", app.screen_name)
	# Trophy: the results screen for a won cup (data as the app passes it after a Final win).
	app.goto("results", {"stats": {"serve_points": [4, 2], "fastest_kmh": [61.0, 48.0], "winners": [5, 2], "errors": [2, 6],
			"longest_rally": 12, "games": [[11, 8], [9, 11], [11, 6]]}, "result": {"won": true, "cup": 0, "round_no": 2,
			"cup_won": true, "tour_complete": false}, "kind": "tour", "setup": {"venue": "neon_rooftop", "cup": 0, "round": 2,
			"opponent": "Dex Navarro", "level": 1, "style": "attacker"}})
	await _wait(0.1)
	var tr: Control = app.screen.trophy
	var mid := [tr.scale.x, tr.modulate.a]
	await _wait(0.5)
	_shot("results_trophy")
	_gate("trophy_animates_in", tr != null and mid[0] < 1.0 and mid[1] < 1.0 and is_equal_approx(tr.scale.x, 1.0) and tr.modulate.a == 1.0,
			"0.1 s in: scale %.2f alpha %.2f; 0.6 s: scale %.2f alpha %.2f" % [mid[0], mid[1], tr.scale.x, tr.modulate.a])
	app.goto("title", {}, false)
	await _wait(0.3)


class TourProgressCheck:
	static func read(path: String) -> String:
		var cf := ConfigFile.new()
		if cf.load(path) != OK:
			return "missing"
		return "cup=%d round=%d played=%d" % [cf.get_value("tour", "cup", -1), cf.get_value("tour", "round_no", -1), cf.get_value("tour", "played", -1)]


# ---------------------------------------------------------------- 4. settings persist

func _settings_persist() -> void:
	print("== settings")
	app.screen.buttons.settings.pressed.emit()
	await _wait(0.5)
	var s = app.screen
	s.controls.sensitivity.value = 1.4
	UiKitCheck.press(s.controls.ball, "orange")
	UiKitCheck.press(s.controls.quality, "low")
	UiKitCheck.press(s.controls.assist, "high")
	UiKitCheck.press(s.controls.marker, true)
	s.controls.vol_music.value = 0.3
	await _wait(0.4)
	_shot("settings")
	var music_db := AudioServer.get_bus_volume_db(AudioServer.get_bus_index("Music"))
	_gate("settings_applied_live", is_equal_approx(cfg.sensitivity, 1.4) and cfg.ball_colour == "orange" and cfg.assist == 0.9 \
			and music_db < -10.0, "sensitivity %.2f ball %s quality %s assist %.2f marker %s music bus %.1f dB" % [cfg.sensitivity,
			cfg.ball_colour, cfg.quality, cfg.assist, cfg.landing_marker, music_db])
	await _esc_in_menu("settings")
	# "Restart": drop the app, reset the config to defaults, start a new app on the same profile.
	app.queue_free()
	await process_frame
	await process_frame
	_reset_config()
	var reset_ok: bool = cfg.sensitivity == 1.0 and cfg.ball_colour == "white"
	_new_app()
	await _wait(0.6)
	_gate("settings_persist_after_restart", reset_ok and app.screen_name == "title" and is_equal_approx(cfg.sensitivity, 1.4) \
			and cfg.ball_colour == "orange" and cfg.quality == "low" and cfg.assist_name == "high" and cfg.landing_marker \
			and is_equal_approx(cfg.vol_music, 0.3) and cfg.calibrated,
			"after restart: screen %s sensitivity %.2f ball %s quality %s assist %s marker %s music %.2f calibrated %s full %.2f" % [
			app.screen_name, cfg.sensitivity, cfg.ball_colour, cfg.quality, cfg.assist_name, cfg.landing_marker,
			cfg.vol_music, cfg.calibrated, cfg.swipe_full_speed])
	# The tour progress survives too.
	_gate("tour_persists_after_restart", app.tour.played == 1, "played %d cup %d round %d" % [app.tour.played, app.tour.cup, app.tour.round_no])


class UiKitCheck:
	static func press(row: HBoxContainer, id) -> void:
		for b in row.get_children():
			if b.get_meta("id") == id:
				b.button_pressed = true


# ---------------------------------------------------------------- 3b. style sheet

## style_check.png: title, quick match, results and pause (over the T004 HUD) side by side
## at half size, to compare palette, fonts and shapes across screens.
func _style_sheet() -> void:
	var names := ["title", "quick_match", "results", "pause"]
	var w := 720
	var h := 450
	var sheet := Image.create(w * 2 + 24, h * 2 + 24, false, Image.FORMAT_RGBA8)
	sheet.fill(Color(0, 0, 0, 1))
	for i in names.size():
		var img: Image = _shots.get(names[i])
		if img == null:
			continue
		var im := img.duplicate() as Image
		im.convert(Image.FORMAT_RGBA8)
		im.resize(w, h, Image.INTERPOLATE_LANCZOS)
		sheet.blit_rect(im, Rect2i(0, 0, w, h), Vector2i(8 + (i % 2) * (w + 8), 8 + (i / 2) * (h + 8)))
	var path := ProjectSettings.globalize_path(OUT_DIR + "style_check" + _tag + ".png")
	sheet.save_png(path)
	print("saved %s" % path)
