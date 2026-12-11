extends SceneTree
## T003 acceptance 4: 20 s windowed, minimized (TestWindow) run of main.tscn in practice mode on
## the real frame loop (autoplay, real frame times). A bot moves the cursor with injected
## mouse motion events: it swipes through each machine ball (predicted crossing), and between
## balls wanders. Prints frame stats and practice results. Script errors show in the log;
## the caller greps it. Exit 0 if the run completed and at least one ball was returned.
##   Godot --path godot -s res://tests/visual/t003_soak.gd [-- --seconds=20]

const TestWindow := preload("res://tests/test_window.gd")
const TS := preload("res://scripts/sim/table_spec.gd")
const HitSurface := preload("res://scripts/player/hit_surface.gd")


func _initialize() -> void:
	create_timer(90.0, true, false, true).timeout.connect(func() -> void:
		print("T003_SOAK FAIL watchdog")
		quit(2))
	_run.call_deferred()


func _run() -> void:
	TestWindow.prepare(root)
	var seconds := 20.0
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--seconds="):
			seconds = float(a.trim_prefix("--seconds="))
	var main = load("res://scenes/main.tscn").instantiate()
	main.mode = "practice" # T004 made "match" the default
	main.capture_mouse = false # never grab the user's cursor in a test
	main.machine_seed = 7
	root.add_child(main)
	await TestWindow.settle(root)
	var cam: Camera3D = main.play_camera
	var s = main.session
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var plan := {}
	var seen_feeds := 0
	var t0 := Time.get_ticks_msec()
	var frames := 0
	var worst_ms := 0.0
	var last := Time.get_ticks_usec()
	var dt_est := 1.0 / 60.0
	var spikes: Array = []
	while Time.get_ticks_msec() - t0 < seconds * 1000.0:
		await process_frame
		frames += 1
		var now := Time.get_ticks_usec()
		var ms := (now - last) / 1000.0
		last = now
		if frames > 3:
			worst_ms = maxf(worst_ms, ms)
			if ms > 25.0:
				spikes.append("%.0f ms at %.2f s (session state %s, feeds %d, hits %d)" % [
						ms, (Time.get_ticks_msec() - t0) / 1000.0, s.state, s.feeds, _hits(s)])
			dt_est = lerpf(dt_est, ms / 1000.0, 0.2)
		if s.feeds != seen_feeds:
			seen_feeds = s.feeds
			var c: Dictionary = s.predict_crossing()
			plan = {}
			if c.get("ok", false):
				var phi := deg_to_rad(rng.randf_range(-20.0, 20.0))
				plan = {"c": c.pos, "tc": c.t, "speed": rng.randf_range(2.5, 3.5),
						"dir": HitSurface.up_dir() * cos(phi) + Vector3.RIGHT * sin(phi)}
		# The event is delivered next frame; aim for where the bat should be then.
		var t_next: float = s.clock + 2.0 * dt_est
		var p: Vector3
		if plan.is_empty():
			p = HitSurface.point_at(0.4 * sin(t_next * 1.3), TS.TOP_Y + 0.2 + 0.1 * sin(t_next * 2.1), s.surface_shift)
		else:
			var tt := clampf(t_next - float(plan.tc), -0.08, 0.08)
			p = HitSurface.clamp_point(plan.c + plan.dir * plan.speed * tt, s.surface_shift)
		var ev := InputEventMouseMotion.new()
		ev.position = cam.unproject_position(p)
		ev.global_position = ev.position
		Input.parse_input_event(ev)
	var el := (Time.get_ticks_msec() - t0) / 1000.0
	print("soak: %.1f s, %d frames (%.1f fps avg, worst frame %.1f ms), feeds %d, results %s, best streak %d" % [
			el, frames, frames / el, worst_ms, s.feeds, s.results, s.best])
	print("frames over 25 ms: %d %s" % [spikes.size(), spikes])
	var ok: bool = s.feeds >= 8 and int(s.results.get("in", 0)) >= 1
	print("T003_SOAK %s" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)


static func _hits(s) -> int:
	var n := 0
	for k in s.results:
		if k != "no_contact":
			n += int(s.results[k])
	return n
