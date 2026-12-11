extends SceneTree
## T010 auto quality, windowed (TestWindow, minimized; frames forced with force_draw so the
## GPU timer has real frames to measure). Clean profile user://t010_autoq/.
##   Godot --path godot -s res://tests/visual/t010_autoquality.gd [-- --show]
## 1. First launch: the app benchmarks 3 s on the first menu screen and picks a tier; the pick
##    is saved (quality_auto false in settings.cfg).
## 2. Restart on the same profile: no second benchmark, the saved tier is used.
## 3. Settings override: pressing LOW in Settings sets quality low, keeps quality_auto false,
##    survives a restart.
## 4. Negative: an explicit --quality on the command line (config.explicit) skips the benchmark.

const TestWindow := preload("res://tests/test_window.gd")
const GameConfigScript := preload("res://scripts/game_config.gd")
const APP := preload("res://scenes/ui/app.tscn")
const PROFILE := "t010_autoq"

var app
var cfg
var _fail := 0


func _initialize() -> void:
	create_timer(120.0, true, false, true).timeout.connect(func() -> void:
		print("T010_AUTOQ FAIL watchdog")
		quit(2))
	_run.call_deferred()


func _gate(name: String, ok: bool, detail: String) -> void:
	if not ok:
		_fail += 1
	print("%s %s: %s" % ["PASS" if ok else "FAIL", name, detail])


func _wipe() -> void:
	var d := ProjectSettings.globalize_path("user://%s/" % PROFILE)
	if DirAccess.dir_exists_absolute(d):
		for f in DirAccess.get_files_at(d):
			DirAccess.remove_absolute(d.path_join(f))


func _reset_config() -> void:
	var fresh = GameConfigScript.new()
	for k in GameConfigScript.SAVED:
		cfg.set(k, fresh.get(k))
	fresh.free()
	cfg.explicit.erase("quality")


func _new_app() -> void:
	app = APP.instantiate()
	app.intro = false
	app.bench_minimized = true
	root.add_child(app)


func _drive(seconds: float) -> void:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < seconds * 1000.0:
		RenderingServer.force_draw(false, 1.0 / 60.0)
		await process_frame


func _drop_app() -> void:
	app.queue_free()
	await process_frame
	await process_frame


func _run() -> void:
	TestWindow.prepare(root)
	await TestWindow.settle(root)
	cfg = root.get_node("GameConfig")
	cfg.profile = PROFILE
	_wipe()
	_reset_config()
	# 1. First launch.
	_new_app()
	await _drive(5.0)
	var r: Dictionary = app.auto_quality_result
	var saved := ConfigFile.new()
	var load_ok := saved.load(cfg.settings_path()) == OK
	_gate("first_launch_benchmark_picks_tier", not r.is_empty() and r.quality in ["low", "medium", "high"] and r.frames >= 20
			and not cfg.quality_auto and load_ok and saved.get_value("settings", "quality", "") == r.quality
			and saved.get_value("settings", "quality_auto", true) == false,
			"result %s; screen '%s'; settings.cfg quality %s quality_auto %s" % [r, app.screen_name,
			saved.get_value("settings", "quality", "-"), saved.get_value("settings", "quality_auto", "-")])
	var picked: String = r.get("quality", "")
	# 2. Restart: no new benchmark.
	await _drop_app()
	_reset_config()
	_new_app()
	await _drive(4.5)
	_gate("restart_keeps_saved_tier", app.auto_quality_result.is_empty() and cfg.quality == picked and not cfg.quality_auto,
			"quality %s (picked %s), benchmark rerun %s" % [cfg.quality, picked, not app.auto_quality_result.is_empty()])
	# 3. Settings override.
	app.goto("settings", {}, false)
	await _drive(0.4)
	var row: HBoxContainer = app.screen.controls.quality
	var want := "low" if picked != "low" else "high"
	for b in row.get_children():
		if b.get_meta("id") == want:
			b.button_pressed = true
	await _drive(0.3)
	await _drop_app()
	_reset_config()
	_new_app()
	await _drive(1.0)
	_gate("settings_override_persists", cfg.quality == want and not cfg.quality_auto and app.auto_quality_result.is_empty(),
			"pressed %s in Settings; after restart quality %s quality_auto %s" % [want, cfg.quality, cfg.quality_auto])
	# 4. Negative: explicit --quality skips the benchmark on a clean profile.
	await _drop_app()
	_wipe()
	_reset_config()
	cfg.explicit["quality"] = true
	cfg.quality = "medium"
	_new_app()
	await _drive(4.5)
	_gate("explicit_quality_skips_benchmark", app.auto_quality_result.is_empty() and cfg.quality == "medium" and cfg.quality_auto,
			"--quality given: benchmark ran %s, quality %s, quality_auto %s" % [not app.auto_quality_result.is_empty(), cfg.quality,
			cfg.quality_auto])
	cfg.explicit.erase("quality")
	await _drop_app()
	_wipe()
	print("T010_AUTOQ %s (%d failures)" % ["PASS" if _fail == 0 else "FAIL", _fail])
	quit(0 if _fail == 0 else 1)
