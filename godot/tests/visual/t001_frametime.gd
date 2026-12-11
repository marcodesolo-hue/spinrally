extends SceneTree
## T001 acceptance 3: runs main.tscn (autoplay launcher loop) in a minimized window for 10 s
## of wall time and reports the average wall ms per frame.
##   Godot --path godot -s res://tests/visual/t001_frametime.gd [-- --show] [-- --seconds=10]
## Loop as in the TestWindow notes (SnowGame T070): vsync off, no low-processor sleep, each
## frame RenderingServer.force_draw(false, 1/60) then one process frame. Also counts launcher
## shots and ball events so a stalled scene is caught. Reported, not gated on ms; exit 1 if
## no shots or no table events happened.

const TestWindow := preload("res://tests/test_window.gd")
const DRAW_STEP := 1.0 / 60.0


func _initialize() -> void:
	create_timer(60.0, true, false, true).timeout.connect(func() -> void:
		print("T001_FRAMETIME FAIL watchdog")
		quit(2))
	_run.call_deferred()


func _run() -> void:
	TestWindow.prepare(root)
	var seconds := 10.0
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--seconds="):
			seconds = float(a.trim_prefix("--seconds="))
	var main = load("res://scenes/main.tscn").instantiate()
	main.mode = "launcher" # T004 made "match" the default
	root.add_child(main)
	var counts := {"table": 0, "net": 0, "floor": 0, "paddle": 0}
	main.ball_events.connect(func(evs: Array) -> void:
		for e in evs:
			counts[e.type] = counts.get(e.type, 0) + 1)
	for i in 10:
		await process_frame
	var vp := root.get_viewport_rid()
	var sleep_us := OS.low_processor_usage_mode_sleep_usec
	OS.low_processor_usage_mode_sleep_usec = 0
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	RenderingServer.viewport_set_measure_render_time(vp, true)
	var shots0: int = main.shots_fired
	var frames := 0
	var cpu := 0.0
	var gpu := 0.0
	var worst := 0.0
	var t0 := Time.get_ticks_usec()
	var last := t0
	while Time.get_ticks_usec() - t0 < int(seconds * 1e6):
		RenderingServer.force_draw(false, DRAW_STEP)
		await process_frame
		frames += 1
		cpu += RenderingServer.viewport_get_measured_render_time_cpu(vp) + RenderingServer.get_frame_setup_time_cpu()
		gpu += RenderingServer.viewport_get_measured_render_time_gpu(vp)
		var now := Time.get_ticks_usec()
		worst = maxf(worst, (now - last) / 1000.0)
		last = now
	var wall_ms := (Time.get_ticks_usec() - t0) / 1000.0
	OS.low_processor_usage_mode_sleep_usec = sleep_us
	RenderingServer.viewport_set_measure_render_time(vp, false)
	var shots: int = main.shots_fired - shots0
	print("T001 perf: %.2f s wall, %d frames, avg %.3f ms/frame (%.0f fps), worst %.3f ms, render cpu %.3f ms, gpu %.3f ms, viewport %s" % [
			wall_ms / 1000.0, frames, wall_ms / frames, 1000.0 * frames / wall_ms, worst, cpu / frames, gpu / frames,
			root.get_visible_rect().size])
	print("T001 scene alive: %d launcher shots, ball events %s" % [shots, counts])
	var ok: bool = shots >= int(seconds / main.fire_interval) - 1 and counts.table > 0
	print("T001_FRAMETIME %s" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)
