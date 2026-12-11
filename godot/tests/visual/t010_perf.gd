extends SceneTree
## T010 perf table: every venue x quality tier, a 20 s live-rally soak of the integrated match
## (T012 soak loop: PlayerBot cursor, AI level 1 all-round with worker-thread reads, FX and sound
## on) in a minimized window (TestWindow). AGENTS frame-time rule: vsync off, no low-processor
## sleep, Engine.max_fps 0; per frame: inject cursor, one process frame, main.tick(1/60),
## RenderingServer.force_draw(false, 1/60); wall ms of tick + draw, first second excluded.
##   Godot --path godot -s res://tests/visual/t010_perf.gd [-- --tiers=low,medium,high]
##         [--venue=id[,id]] [--seconds=20] [--scale=1.5] [--out=perf.md]
## --scale sets the root viewport's scaling_3d_scale (1.5 = 3D rendered at 1.5x the window's
## resolution per axis: 2160x1350 for the 1440x900 window, a Retina-class load).
## Targets (brief): average per frame High <= 12 ms, Medium <= 10 ms, Low <= 8 ms. Exit 0 when
## every row's average meets its tier's target (worst frames are reported, not gated: a
## minimized test window runs at background QoS on macOS, see the T010 report).

const TestWindow := preload("res://tests/test_window.gd")
const PlayerBot := preload("res://scripts/match/player_bot.gd")
const ALL := ["neon_rooftop", "sunset_boardwalk", "snow_lodge", "grand_dome", "arcade_hall"]
const TARGET := {"high": 12.0, "medium": 10.0, "low": 8.0}
const DT := 1.0 / 60.0

var _fail := 0
var _rows: Array = []


func _initialize() -> void:
	create_timer(1500.0, true, false, true).timeout.connect(func() -> void:
		print("T010_PERF FAIL watchdog")
		quit(2))
	_run.call_deferred()


func _arg(name: String, def: String) -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--%s=" % name):
			return a.trim_prefix("--%s=" % name)
	return def


func _run() -> void:
	TestWindow.prepare(root)
	var ids: Array = Array(_arg("venue", ",".join(ALL)).split(","))
	var tiers: Array = Array(_arg("tiers", "low,medium,high").split(","))
	var seconds := float(_arg("seconds", "20"))
	var scale := float(_arg("scale", "1.0"))
	OS.low_processor_usage_mode_sleep_usec = 0
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	root.scaling_3d_scale = scale
	var vs: Vector2 = root.get_visible_rect().size
	print("viewport %s, 3D scale %.2f (3D buffer %dx%d), %.0f s per run, vsync %d" % [vs, scale, int(vs.x * scale),
			int(vs.y * scale), seconds, DisplayServer.window_get_vsync_mode()])
	for tier in tiers:
		for id in ids:
			await _venue(id, tier, seconds, scale)
	var md := PackedStringArray()
	md.append("| Venue | Tier | 3D scale | avg ms | p99 ms | worst ms | target (avg) | result |")
	md.append("|---|---|---|---|---|---|---|---|")
	for r in _rows:
		md.append("| %s | %s | %.1f | %.2f | %.2f | %.2f | <= %.0f | %s |" % [r.venue, r.tier, r.scale, r.avg, r.p99, r.worst,
				r.target, "PASS" if r.ok else "FAIL"])
	print("\n".join(md))
	var out := _arg("out", "")
	if out != "":
		var f := FileAccess.open(ProjectSettings.globalize_path("res://../docs/inspection/T010/" + out), FileAccess.WRITE)
		f.store_string("\n".join(md) + "\n")
		f.close()
	print("T010_PERF %s (%d of %d rows over target)" % ["PASS" if _fail == 0 else "FAIL", _fail, _rows.size()])
	quit(0 if _fail == 0 else 1)


func _venue(id: String, tier: String, seconds: float, scale: float) -> void:
	var main = load("res://scenes/main.tscn").instantiate()
	main.mode = "match"
	main.autoplay = false
	main.capture_mouse = false
	main.venue_id = id
	main.ai_level = 1
	main.ai_style = "allround"
	main.quality = tier
	main.machine_seed = 77
	main.intro = false
	main.async_solves = true
	root.add_child(main)
	var cam: Camera3D = main.play_camera
	var bot := PlayerBot.new(31)
	bot.time_sigma = 0.012
	bot.speed_range = Vector2(2.8, 5.0)
	bot.miss_chance = 0.04
	var n := int(seconds / DT)
	var times := PackedFloat64Array()
	var s = main.match_session
	for f in n:
		var p: Vector3 = bot.bat_for(s, DT)
		var ev := InputEventMouseMotion.new()
		ev.position = cam.unproject_position(p)
		ev.global_position = ev.position
		Input.parse_input_event(ev)
		await process_frame
		var t0 := Time.get_ticks_usec()
		main.tick(DT)
		RenderingServer.force_draw(false, DT)
		var ms := (Time.get_ticks_usec() - t0) / 1000.0
		if f >= 60:
			times.push_back(ms)
	var sorted := times.duplicate()
	sorted.sort()
	var total := 0.0
	for t in times:
		total += t
	var avg := total / maxf(1.0, times.size())
	var row := {"venue": id, "tier": tier, "scale": scale, "avg": avg, "p99": sorted[int(sorted.size() * 0.99)],
			"worst": sorted[-1], "target": TARGET.get(tier, 12.0)}
	row.ok = avg <= row.target
	if not row.ok:
		_fail += 1
	_rows.append(row)
	print("%s %s %s x%.1f: %d frames, avg %.2f ms, p99 %.2f, worst %.2f (target avg <= %.0f); points %d, hits %s, solves %s" % [
			"PASS" if row.ok else "FAIL", id, tier, scale, times.size(), avg, row.p99, row.worst, row.target,
			s.point_log.size(), s.hits, s.solve_stats])
	main.queue_free()
	await process_frame
	await process_frame
