extends Node
## SpinRally app flow (T009): the main scene (project.godot run/main_scene =
## res://scenes/ui/app.tscn). It owns the menus, the settings, the World Tour progress and the
## game scene (res://scenes/main.tscn, run with managed = true), so the game plays start to
## finish without command-line flags:
##
##   first launch (no settings file):  Tutorial offer -> Calibration -> [Tutorial] -> Title
##   Title -> Quick Match setup -> VS -> match -> Results -> Rematch / Menu
##   Title -> World Tour ladder -> VS card -> match -> Results -> Next / Ladder / Menu
##   Title -> Practice (drills, target rings, tutorial) -> practice
##   Title -> Settings (-> Calibration)
##   in play: Esc -> Pause (Resume, Restart, Settings, Quit to menu); the game is frozen
##   (World process disabled) and the cursor is free.
##
## Scene tree: App (this) / World (backdrop or game) / UI (CanvasLayer, always processing) /
## Root (theme res://ui/theme.tres) / Screens + Fade. Screens are scenes/ui/<name>.tscn whose
## root script extends scripts/ui/menu_screen.gd; goto(name, data) shows one, back() returns
## to the previous one. Fades between menu and game are 200 ms (UiPalette MOTION_*).
## Menus always leave the cursor visible and free; only play captures it.
##
## Command line (GameConfig): with match flags (--mode, --venue, --level, --style, --best-of)
## the app starts that match directly (tools/play.sh keeps working); --menu forces the menus;
## --profile=<name> keeps the save files in user://<name>/; --short-game=N (debug) plays
## games to N points.
## Tests drive it through: goto(), start_game(), steps (a log of what was shown), game,
## screen, bat_driver_factory (a Callable(main) -> Callable used as main.bat_driver).

const MAIN_SCENE := preload("res://scenes/main.tscn")
const MenuBackdrop := preload("res://scripts/ui/menu_backdrop.gd")
const TourData := preload("res://scripts/tour/tour_data.gd")
const TourProgress := preload("res://scripts/tour/tour_progress.gd")
const MatchStats := preload("res://scripts/tour/match_stats.gd")
const UiPalette := preload("res://scripts/ui/ui_palette.gd")
const GameConfigScript := preload("res://scripts/game_config.gd")
const PlayerBot := preload("res://scripts/match/player_bot.gd")

const SCREENS := {
	"title": "res://scenes/ui/title.tscn",
	"quick_match": "res://scenes/ui/quick_match.tscn",
	"tour": "res://scenes/ui/tour_ladder.tscn",
	"vs": "res://scenes/ui/vs_card.tscn",
	"practice": "res://scenes/ui/practice_menu.tscn",
	"settings": "res://scenes/ui/settings.tscn",
	"calibration": "res://scenes/ui/calibration.tscn",
	"tutorial_offer": "res://scenes/ui/tutorial_offer.tscn",
	"tutorial": "res://scenes/ui/tutorial.tscn",
	"pause": "res://scenes/ui/pause.tscn",
	"results": "res://scenes/ui/results.tscn",
}
## Real seconds between the match-winning point and the results screen (slow-mo + callout).
const RESULTS_DELAY := 2.2
const FADE_T := 0.2

@onready var world: Node3D = $World
@onready var ui_root: Control = $UI/Root
@onready var screen_host: Control = $UI/Root/Screens
@onready var fade_rect: ColorRect = $UI/Root/Fade

var config: Node
var tour := TourProgress.new()
## "menu" (backdrop + screens) or "game" (main.tscn running).
var state := "menu"
var backdrop: Node3D
var game: Node
## "quick" | "tour" | "practice" | "tutorial".
var game_kind := ""
var setup := {}
var stats: MatchStats
var screen: Control
var screen_name := ""
var stack: Array = []
var paused := false
## Capture the cursor while playing (tests turn it off).
var capture_mouse := true
## Play the camera fly-in at match start.
var intro := true
## Tests: Callable(main) -> Callable(session, dt) -> Vector3; set as main.bat_driver.
var bat_driver_factory: Callable
## Everything shown, in order (tests print it): "screen:title", "game:quick", "results" ...
var steps: Array = []
## First-launch flow: the player accepted the tutorial offer.
var wants_tutorial := false
var first_launch := false
var _results_at := -1.0
var _match_result := {}
var _busy := false
## Tutorial progress: {step 0..5, got {TOPSPIN, BACKSPIN}, travel (m), return_to}.
var tutorial := {"step": 0, "got": {}, "travel": 0.0, "return_to": "title"}

signal screen_shown(name: String)
signal game_started(kind: String)


func _ready() -> void:
	config = get_node_or_null("/root/GameConfig")
	if config == null:
		config = GameConfigScript.new()
		config.name = "GameConfig"
		add_child(config)
	fade_rect.color = UiPalette.BG
	fade_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fade_rect.modulate.a = 1.0
	first_launch = config.is_first_launch()
	config.load_settings()
	# Command-line values win over the saved settings.
	config.apply_cmdline()
	config.apply_derived()
	config.apply_audio()
	tour.load_from(config.tour_path())
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if config.selftest > 0.0:
		_start_selftest()
		return
	var direct := false
	for k in ["mode", "venue", "level", "style", "best-of"]:
		direct = direct or config.explicit.has(k)
	if direct and not config.force_menu:
		start_game("practice" if config.mode == "practice" else "quick", {
				"mode": config.mode, "venue": config.venue, "level": config.ai_level,
				"style": config.ai_style, "best_of": config.best_of, "drill": config.drill}, false)
		return
	_make_backdrop(config.venue)
	_menu_music(true)
	if first_launch:
		goto("tutorial_offer", {}, false)
	else:
		goto("title", {}, false)
	_fade_to(0.0)


## T010: the menu loop (Sfx autoload, Music bus) plays in the menus only, never in a rally.
func _menu_music(on: bool) -> void:
	var sfx := get_node_or_null("/root/Sfx")
	if sfx and sfx.has_method("set_menu_music"):
		sfx.set_menu_music(on and config.sound)


## T010 --selftest=N: a quick match (command-line venue / level / style, default Grand Dome,
## Club all-round) with the scripted player bot on the bat, for N seconds after a 1 s warm-up;
## then prints one summary line and quits. Exit 0 when both sides hit the ball and no frame
## after the warm-up stalled for a second, else 1 (watchdog: 2). Used to check an exported
## build without a human at the controls.
func _start_selftest() -> void:
	# Off the user's screen (AGENTS rule 4) unless --show; a watchdog ends a hung run.
	if not "--show" in GameConfigScript.game_args() and DisplayServer.get_name() != "headless":
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_MINIMIZED)
	get_tree().create_timer(config.selftest + 60.0, true, false, true).timeout.connect(func() -> void:
		print("SELFTEST FAIL watchdog")
		get_tree().quit(2))
	capture_mouse = false
	intro = false
	bat_driver_factory = func(_g) -> Callable:
		var bot := PlayerBot.new(int(config.seed_value) if config.seed_value != 0 else 7)
		bot.time_sigma = 0.02
		bot.angle_deg = 30.0
		bot.speed_range = Vector2(2.2, 4.5)
		bot.miss_chance = 0.08
		return func(s, dt: float) -> Vector3: return bot.bat_for(s, dt)
	print("SELFTEST start: %.0f s, venue %s, AI level %d %s, quality %s, renderer %s, %s" % [
			config.selftest, config.venue, config.ai_level, config.ai_style, config.quality,
			RenderingServer.get_current_rendering_method(), OS.get_name()])
	start_game("quick", {"mode": "match", "venue": config.venue, "level": config.ai_level,
			"style": config.ai_style, "best_of": 1}, false)
	# Warm-up: frames that start within the first second of the match are timed separately. On
	# a machine's very first launch Metal compiles the render pipelines there (3.4 s measured
	# with every cache cleared, see docs/reports/T010); the gate covers the N seconds after it.
	var t0 := Time.get_ticks_msec()
	var frames := 0
	var worst := 0.0
	var warm_worst := 0.0
	var warm_end := -1
	var last := Time.get_ticks_usec()
	while warm_end < 0 or (Time.get_ticks_msec() - warm_end) / 1000.0 < config.selftest:
		var started := Time.get_ticks_msec()
		await get_tree().process_frame
		var now := Time.get_ticks_usec()
		var dt := (now - last) / 1000.0
		last = now
		if warm_end < 0:
			warm_worst = maxf(warm_worst, dt)
			if started - t0 >= 1000:
				warm_end = Time.get_ticks_msec()
			continue
		worst = maxf(worst, dt)
		frames += 1
	var ms = game.match_session if game and is_instance_valid(game) else null
	var points: int = ms.point_log.size() if ms else 0
	var hits: Array = ms.hits if ms else [0, 0]
	var score: Array = ms.score.points if ms else [0, 0]
	var ok: bool = hits[0] > 0 and hits[1] > 0 and worst < 1000.0
	var secs := (Time.get_ticks_msec() - warm_end) / 1000.0
	print("SELFTEST %s: %d frames in %.1f s after a %.1f s warm-up (avg %.2f ms, worst %.1f ms; warm-up worst %.1f ms), points %d, score %s, hits %s, solves %s" % [
			"PASS" if ok else "FAIL", frames, secs, (warm_end - t0) / 1000.0, secs * 1000.0 / maxf(1.0, frames), worst,
			warm_worst, points, score, hits, ms.solve_stats if ms else {}])
	_free_game()
	for i in 3: # let the freed game's render resources go before the engine tears down
		await get_tree().process_frame
	get_tree().quit(0 if ok else 1)


# ---------------------------------------------------------------- screens

## Shows a screen (replacing the current one). push = remember the current one for back().
func goto(name: String, data: Dictionary = {}, push: bool = true) -> Control:
	if push and screen_name != "":
		stack.append([screen_name, screen.data if screen else {}])
	_clear_screen()
	var ps: PackedScene = load(SCREENS[name])
	var s: Control = ps.instantiate()
	s.setup(self, data)
	screen = s
	screen_name = name
	screen_host.add_child(s)
	if state == "menu" or name != "tutorial":
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	steps.append("screen:" + name)
	print("[app] screen %s" % name)
	screen_shown.emit(name)
	return s


## Back to the previous screen (Esc). In play with no screen: nothing.
func back() -> void:
	if stack.is_empty():
		if state == "game" and screen_name == "pause":
			resume()
		elif screen_name != "title" and state == "menu":
			goto("title", {}, false)
		return
	var prev: Array = stack.pop_back()
	goto(prev[0], prev[1], false)


func home() -> void:
	stack.clear()
	if state == "game":
		end_game("title")
	else:
		goto("title", {}, false)


func _clear_screen() -> void:
	if screen and is_instance_valid(screen):
		screen_host.remove_child(screen)
		screen.queue_free()
	screen = null
	screen_name = ""


func _make_backdrop(venue_id: String) -> void:
	if backdrop == null:
		backdrop = MenuBackdrop.new()
		world.add_child(backdrop)
	backdrop.set_venue(venue_id if venue_id != "" else "grand_dome")


## Shows another venue behind the menus.
func show_venue(venue_id: String) -> void:
	if state == "menu" and backdrop:
		backdrop.set_venue(venue_id)


func _fade_to(a: float, t: float = FADE_T) -> void:
	var tw := create_tween()
	tw.tween_property(fade_rect, "modulate:a", a, t).set_ease(Tween.EASE_OUT)
	await tw.finished


# ---------------------------------------------------------------- settings

## Settings changed (Settings / Calibration screens): apply live and save.
func settings_changed() -> void:
	config.apply_derived()
	config.apply_audio()
	config.save_settings()
	if game and is_instance_valid(game):
		game.apply_settings()


# ---------------------------------------------------------------- first launch

func tutorial_offer_chosen(take: bool) -> void:
	wants_tutorial = take
	goto("calibration", {"first_launch": true}, false)


## Calibration closed (applied or skipped).
func calibration_done() -> void:
	if first_launch:
		first_launch = false
		config.first_launch_done = true
		config.save_settings()
		if wants_tutorial:
			start_tutorial()
			return
		goto("title", {}, false)
		return
	back()


# ---------------------------------------------------------------- game

func start_quick(s: Dictionary) -> void:
	start_game("quick", s)


## Tour: the VS card for the current round.
func tour_next() -> void:
	if tour.is_complete():
		goto("tour", {}, false)
		return
	var s := TourData.match_setup(tour.cup, tour.round_no)
	if state == "game":
		await end_game("")
	show_venue(s.venue)
	goto("vs", {"setup": s, "kind": "tour"}, true)


func start_tutorial() -> void:
	tutorial = {"step": 0, "got": {}, "travel": 0.0,
			"return_to": "practice" if screen_name == "practice" else "title"}
	start_game("tutorial", {"mode": "practice", "venue": config.venue if config.venue != "" else "grand_dome",
			"drill": "mixed"})


## The tutorial's current step is done: next step (step 5, the serve, runs in match mode).
func tutorial_advance() -> void:
	tutorial.step = int(tutorial.step) + 1
	steps.append("tutorial_step:%d" % tutorial.step)
	if tutorial.step == 4:
		start_game("tutorial", {"mode": "match", "venue": setup.get("venue", "grand_dome"), "level": 0,
				"style": "allround", "best_of": 1})
	elif tutorial.step >= 5:
		if screen and screen.has_method("_show"):
			screen._show()
		await get_tree().create_timer(1.5).timeout
		tutorial_finished()
	elif screen and screen.has_method("_show"):
		screen._show()


func tutorial_skip_step() -> void:
	tutorial_advance()


func tutorial_finished() -> void:
	if game_kind != "tutorial" or state != "game":
		return
	config.tutorial_done = true
	config.save_settings()
	steps.append("tutorial_done")
	stack.clear()
	end_game(tutorial.get("return_to", "title"))


func quit_to_menu() -> void:
	stack.clear()
	end_game("title")


## Starts play. s = {mode, venue, level, style, best_of, opponent?, drill?, targets?}.
func start_game(kind: String, s: Dictionary, fade: bool = true) -> void:
	if _busy:
		return
	_busy = true
	if fade:
		await _fade_to(1.0)
	_clear_screen()
	stack.clear()
	_free_game()
	if backdrop:
		world.remove_child(backdrop)
		backdrop.queue_free()
		backdrop = null
	game_kind = kind
	setup = s.duplicate()
	config.mode = s.get("mode", "match")
	config.venue = s.get("venue", "grand_dome")
	config.ai_level = int(s.get("level", 1))
	config.ai_style = s.get("style", "allround")
	config.best_of = int(s.get("best_of", 3))
	config.opponent_display = s.get("opponent", "")
	config.practice_targets = s.get("targets", false)
	config.drill = s.get("drill", "mixed")
	game = MAIN_SCENE.instantiate()
	game.managed = true
	game.mode = config.mode
	game.venue_id = config.venue
	game.best_of = config.best_of
	game.ai_level = config.ai_level
	game.ai_style = config.ai_style
	game.drill = config.drill
	game.capture_mouse = capture_mouse
	game.intro = intro and kind != "tutorial"
	game.quality = config.quality
	if bat_driver_factory.is_valid():
		game.bat_driver = bat_driver_factory.call(game)
	world.add_child(game)
	game.session_events.connect(_on_session_events)
	world.process_mode = Node.PROCESS_MODE_INHERIT
	stats = MatchStats.new()
	_results_at = -1.0
	_match_result = {}
	paused = false
	state = "game"
	_menu_music(false)
	steps.append("game:" + kind)
	print("[app] game %s %s" % [kind, setup])
	if kind == "tutorial":
		goto("tutorial", {}, false)
	game_started.emit(kind)
	if fade:
		await _fade_to(0.0)
	else:
		fade_rect.modulate.a = 0.0
	_busy = false


## Ends play and returns to the menus at `target` ("" = no screen yet).
func end_game(target: String = "title", data: Dictionary = {}) -> void:
	if state != "game":
		if target != "":
			goto(target, data, false)
		return
	await _fade_to(1.0)
	_clear_screen()
	_free_game()
	state = "menu"
	_menu_music(true)
	paused = false
	world.process_mode = Node.PROCESS_MODE_INHERIT
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_make_backdrop(setup.get("venue", config.venue))
	if target != "":
		goto(target, data, false)
	await _fade_to(0.0)


func _free_game() -> void:
	if game and is_instance_valid(game):
		world.remove_child(game)
		game.free()
	game = null


func pause() -> void:
	if state != "game" or paused or screen_name == "results":
		return
	paused = true
	world.process_mode = Node.PROCESS_MODE_DISABLED
	game.pause_play()
	steps.append("pause")
	goto("pause", {}, false)


func resume() -> void:
	if not paused:
		return
	paused = false
	stack.clear()
	if game_kind == "tutorial":
		goto("tutorial", {"resume": true}, false)
	else:
		_clear_screen()
	world.process_mode = Node.PROCESS_MODE_INHERIT
	game.resume_play()
	steps.append("resume")


func restart() -> void:
	start_game(game_kind, setup)


## Rematch from the results screen (tour: the same round again, or the next one).
func rematch() -> void:
	if game_kind == "tour":
		tour_next()
	else:
		start_game(game_kind, setup)


func _unhandled_input(event: InputEvent) -> void:
	if state != "game" or screen != null and screen_name != "tutorial":
		return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		pause()


func _on_session_events(events: Array) -> void:
	if game == null or game.mode != "match":
		return
	stats.on_events(events, game.match_session)
	for e in events:
		if e.type == "point" and e.award.get("match_over", false):
			_results_at = Time.get_ticks_msec() / 1000.0 + RESULTS_DELAY
			_on_match_over(int(e.award.match_winner) == 0)


func _on_match_over(won: bool) -> void:
	_match_result = {"won": won}
	if game_kind == "tour":
		var r := tour.record_result(won)
		tour.save(config.tour_path())
		_match_result.merge(r, true)
	print("[app] match over: %s" % ("won" if won else "lost"))


func _process(delta: float) -> void:
	if _results_at > 0.0 and Time.get_ticks_msec() / 1000.0 >= _results_at:
		_results_at = -1.0
		show_results()
	_measure_quality(delta)


func show_results() -> void:
	if state != "game":
		return
	world.process_mode = Node.PROCESS_MODE_DISABLED
	if game:
		game.pause_play()
		# The match-over callout would show through the results panel.
		var co: Control = game.match_hud.get_node_or_null("Root/Callout")
		if co:
			co.visible = false
	paused = false
	steps.append("results")
	goto("results", {"stats": stats.summary(), "result": _match_result, "kind": game_kind,
			"setup": setup}, false)


## First run (T010): a 3 s benchmark on the first menu screen picks the graphics quality.
## It measures the uncapped frame cost, not the presented frame rate: for the benchmark vsync
## is switched off (and restored after), so the mean wall time per frame over 3 s (after a
## 0.5 s warm-up) is the CPU + GPU cost of the menu backdrop at the current quality (medium
## on a first launch). The earlier version read fps under vsync, so a 60 Hz screen always read
## "medium"; the viewport GPU timer reads 0 under Metal, so it is not used.
## <= AUTO_HIGH_MS -> high, <= AUTO_MEDIUM_MS -> medium, else low. The Settings quality
## buttons clear quality_auto, so the player's own pick always wins and the benchmark never
## runs again; an explicit --quality skips it. Skipped headless and while minimized (nothing
## is drawn), unless a test sets bench_minimized and forces the draws itself.
const AUTO_BENCH_S := 3.0
const AUTO_WARMUP_S := 0.5
const AUTO_HIGH_MS := 6.0
const AUTO_MEDIUM_MS := 12.0
var bench_minimized := false
var auto_quality_result := {}
var _bench_t0 := -1.0
var _bench_last := 0.0
var _bench_sum := 0.0
var _bench_n := 0
var _bench_vsync := DisplayServer.VSYNC_ENABLED


func _measure_quality(_delta: float) -> void:
	if not config.quality_auto or state != "menu" or config.explicit.has("quality"):
		return
	if DisplayServer.get_name() == "headless":
		return
	if DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_MINIMIZED and not bench_minimized:
		return
	var now := Time.get_ticks_usec() / 1e6
	if _bench_t0 < 0.0:
		_bench_vsync = DisplayServer.window_get_vsync_mode()
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		_bench_t0 = now
		_bench_last = now
		return
	var dt := now - _bench_last
	_bench_last = now
	if now - _bench_t0 < AUTO_WARMUP_S:
		return
	_bench_sum += dt
	_bench_n += 1
	if now - _bench_t0 >= AUTO_WARMUP_S + AUTO_BENCH_S and _bench_n >= 20:
		DisplayServer.window_set_vsync_mode(_bench_vsync)
		var ms := _bench_sum / _bench_n * 1000.0
		config.quality = "high" if ms <= AUTO_HIGH_MS else ("medium" if ms <= AUTO_MEDIUM_MS else "low")
		config.quality_auto = false
		config.save_settings()
		auto_quality_result = {"ms": ms, "frames": _bench_n, "quality": config.quality}
		print("[app] auto quality: %.2f ms per frame (vsync off) over %d frames -> %s" % [ms, _bench_n, config.quality])


func quit_game() -> void:
	get_tree().quit()
