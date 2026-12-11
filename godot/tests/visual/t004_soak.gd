extends SceneTree
## T004 soak: main.tscn in match mode with autoplay (the real _process / _unhandled_input
## path), minimized. Injects a left click at 1.0 s (toss) and an upward cursor swipe as the
## ball falls; runs for --seconds (default 10) and reports frames, fps, phase changes and the
## session counters. Exit 0 if it ran to the end with frames > 0.
##   Godot --path godot -s res://tests/visual/t004_soak.gd [-- --seconds=10]

const TestWindow := preload("res://tests/test_window.gd")
const HitSurface := preload("res://scripts/player/hit_surface.gd")
const TS := preload("res://scripts/sim/table_spec.gd")


func _initialize() -> void:
	create_timer(60.0, true, false, true).timeout.connect(func() -> void:
		print("T004_SOAK FAIL watchdog")
		quit(2))
	_run.call_deferred()


func _move(p: Vector2) -> void:
	var ev := InputEventMouseMotion.new()
	ev.position = p
	ev.global_position = p
	Input.parse_input_event(ev)


func _click(p: Vector2) -> void:
	for pressed in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.pressed = pressed
		ev.position = p
		ev.global_position = p
		Input.parse_input_event(ev)


func _run() -> void:
	TestWindow.prepare(root)
	var seconds := 10.0
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--seconds="):
			seconds = float(a.trim_prefix("--seconds="))
	var main = load("res://scenes/main.tscn").instantiate()
	main.capture_mouse = false # never grab the user's cursor in a test
	main.machine_seed = 3
	root.add_child(main)
	await TestWindow.settle(root)
	var cam: Camera3D = main.play_camera
	var s = main.match_session
	var rest := HitSurface.point_at(0.15, TS.TOP_Y + 0.15)
	var t0 := Time.get_ticks_msec()
	var frames := 0
	var phases := [s.phase]
	var clicked := false
	var swiping := false
	var swipe_t := 0.0
	while (Time.get_ticks_msec() - t0) / 1000.0 < seconds:
		var el := (Time.get_ticks_msec() - t0) / 1000.0
		var target := rest
		if s.phase == "serve_ready" and el > 1.0 and not clicked:
			_click(cam.unproject_position(rest))
			clicked = true
		if s.phase == "toss" and s.sim.vel.y < 0.0 and s.sim.pos.y < s.hold_position(rest).y + 0.12:
			swiping = true
		if swiping:
			swipe_t += 1.0 / 60.0
			target = rest + HitSurface.up_dir() * minf(0.5, swipe_t * 3.0)
			if swipe_t > 0.3:
				swiping = false
				swipe_t = 0.0
		if s.phase == "serve_ready" and clicked and not swiping:
			clicked = el < 3.0 # one more try later if the first serve was caught
		_move(cam.unproject_position(target))
		await process_frame
		frames += 1
		if s.phase != phases[-1]:
			phases.append(s.phase)
	var el_s := (Time.get_ticks_msec() - t0) / 1000.0
	print("T004_SOAK frames %d in %.1f s (%.0f fps); phases %s; hits %s, points %d, whiffs %d, retosses %d, score %s" % [
			frames, el_s, frames / el_s, " > ".join(phases), s.hits, s.point_log.size(), s.whiffs, s.retosses, s.score.points])
	print("T004_SOAK %s" % ("PASS" if frames > 0 else "FAIL"))
	quit(0 if frames > 0 else 1)
