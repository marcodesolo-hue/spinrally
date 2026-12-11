extends SceneTree
## T012 acceptance 4 + 5: per venue, a 20 s live-rally soak of the integrated match at Medium
## quality in a minimized window: the T004 PlayerBot drives the cursor (injected mouse
## motion), the AI (level 1 all-round) plays with its reads / serve plans on worker threads and
## the player's solves deferred (async, as in the game), FX and sound on.
## Frame loop (AGENTS frame-time rule): vsync off, no low-processor sleep; each frame
## inject the cursor, one process frame, main.tick(1/60), RenderingServer.force_draw(false,
## 1/60). Reported: wall ms of tick + draw per frame (avg, p99, worst) excluding the first
## second, every frame over 12 ms with its session events (cause), and sound requests by type.
##   Godot --path godot -s res://tests/visual/t012_soak.gd [-- --venue=id[,id]] [--seconds=20]
## Exit 0 when every venue's worst frame (after the first second) is <= 12 ms and no script
## error was raised.

const TestWindow := preload("res://tests/test_window.gd")
const PlayerBot := preload("res://scripts/match/player_bot.gd")
const ALL := ["neon_rooftop", "sunset_boardwalk", "snow_lodge", "grand_dome", "arcade_hall"]
const DT := 1.0 / 60.0
const GATE_MS := 12.0

var _fail := 0


func _initialize() -> void:
	create_timer(600.0, true, false, true).timeout.connect(func() -> void:
		print("T012_SOAK FAIL watchdog")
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
	var seconds := float(_arg("seconds", "20"))
	OS.low_processor_usage_mode_sleep_usec = 0
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	print("viewport %s, quality medium, %.0f s per venue" % [root.get_visible_rect().size, seconds])
	for id in ids:
		await _venue(id, seconds)
	print("T012_SOAK %s (%d failures)" % ["PASS" if _fail == 0 else "FAIL", _fail])
	quit(0 if _fail == 0 else 1)


func _venue(id: String, seconds: float) -> void:
	var main = load("res://scenes/main.tscn").instantiate()
	main.mode = "match"
	main.autoplay = false
	main.capture_mouse = false
	main.venue_id = id
	main.ai_level = 1
	main.ai_style = "allround"
	main.quality = "medium"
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
	var spikes: Array = []
	var s = main.match_session
	for f in n:
		var p: Vector3 = bot.bat_for(s, DT)
		var ev := InputEventMouseMotion.new()
		ev.position = cam.unproject_position(p)
		ev.global_position = ev.position
		Input.parse_input_event(ev)
		await process_frame
		var t0 := Time.get_ticks_usec()
		var evs: Array = main.tick(DT)
		var t1 := Time.get_ticks_usec()
		RenderingServer.force_draw(false, DT)
		var t2 := Time.get_ticks_usec()
		var ms := (t2 - t0) / 1000.0
		if f >= 60:
			times.push_back(ms)
			if ms > GATE_MS:
				var kinds: Array = []
				for e in evs:
					kinds.append(e.type + ("(%d)" % e.id if e.has("id") else ""))
				for e in s.frame_sim_events:
					kinds.append("sim:" + e.type)
				spikes.append("frame %d: %.2f ms (tick %.2f, draw %.2f) phase %s events %s" % [
						f, ms, (t1 - t0) / 1000.0, (t2 - t1) / 1000.0, s.phase, kinds])
	var sorted := times.duplicate()
	sorted.sort()
	var total := 0.0
	for t in times:
		total += t
	var avg := total / maxf(1.0, times.size())
	var p99: float = sorted[int(sorted.size() * 0.99)]
	var worst: float = sorted[-1]
	var ok := worst <= GATE_MS
	if not ok:
		_fail += 1
	var ai = main.ai_opp
	print("== %s: %d frames (first 60 excluded): avg %.2f ms, p99 %.2f ms, worst %.2f ms (gate %.0f ms)" % [
			id, times.size(), avg, p99, worst, GATE_MS])
	for sp in spikes:
		print("   spike " + sp)
	print("   rally: score %s, points %d, hits %s, phase %s; AI %s; adapter %s; player solves %s" % [
			s.score.points, s.point_log.size(), s.hits, s.phase, ai.ai.decision_stats, ai.stats, s.solve_stats])
	print("   sounds requested/played by type %s; slow-mo %s; hit FX %d (big %d)" % [main.sound_counts,
			main.slowmo_counts, main.hit_fx.hits_total, main.hit_fx.big_total])
	print("%s %s frame_time_soak: worst %.2f ms" % ["PASS" if ok else "FAIL", id, worst])
	main.queue_free()
	await process_frame
	await process_frame
