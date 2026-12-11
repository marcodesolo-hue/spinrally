extends SceneTree
## T001 acceptance 2: windowed, minimized (TestWindow) screenshots of main.tscn.
##   Godot --path godot -s res://tests/visual/t001_capture.gd [-- --show] [-- --shot=topspin]
## Fires a launcher preset, steps the sim to mid-flight, saves
##   docs/inspection/T001/play_camera.png  (play camera)
##   docs/inspection/T001/side.png         (side camera, same instant)
## and prints the normalized screen positions of the table corners, net and ball, the ball's
## size in pixels and the ball/table luminance contrast. Exit 0 if every gate passes, 1 if not.
## Gates: whole table inside the frame, near end wider and lower than the far end, ball inside
## the frame and >= 6 px across, ball/table contrast >= 3:1 (ART_BIBLE section 7.1).

const TestWindow := preload("res://tests/test_window.gd")
const TS := preload("res://scripts/sim/table_spec.gd")
const OUT_DIR := "res://../docs/inspection/T001/"

var _fail := 0


func _initialize() -> void:
	create_timer(60.0, true, false, true).timeout.connect(func() -> void:
		print("T001_CAPTURE FAIL watchdog")
		quit(2))
	_run.call_deferred()


func _gate(name: String, ok: bool, detail: String) -> void:
	if not ok:
		_fail += 1
	print("%s %s: %s" % ["PASS" if ok else "FAIL", name, detail])


func _run() -> void:
	TestWindow.prepare(root)
	var shot := "topspin"
	var fly_t := 0.13
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot="):
			shot = a.trim_prefix("--shot=")
		if a.begins_with("--t="):
			fly_t = float(a.trim_prefix("--t="))
	var main = load("res://scenes/main.tscn").instantiate()
	main.mode = "launcher" # T004 made "match" the default
	main.autoplay = false
	root.add_child(main)
	for i in 5:
		await process_frame
	main.fire(shot)
	var n := int(round(fly_t * 60.0))
	for i in n:
		main.advance(1.0 / 60.0)
	await process_frame # let the ball's new transform reach the renderer before capturing
	var cam: Camera3D = main.play_camera
	var vp := root
	var size := vp.get_visible_rect().size
	print("viewport %dx%d, camera eye %s target %s fov %.1f" % [size.x, size.y, cam.eye, cam.target, cam.fov])
	var img := TestWindow.capture(vp)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	var path := ProjectSettings.globalize_path(OUT_DIR + "play_camera.png")
	img.save_png(path)
	print("saved %s (%dx%d)" % [path, img.get_width(), img.get_height()])

	# Framing numbers (0..1, origin top-left).
	var y := TS.TOP_Y
	var nl: Vector2 = cam.normalized_screen(Vector3(-TS.HALF_W, y, TS.HALF_L))
	var nr: Vector2 = cam.normalized_screen(Vector3(TS.HALF_W, y, TS.HALF_L))
	var fl: Vector2 = cam.normalized_screen(Vector3(-TS.HALF_W, y, -TS.HALF_L))
	var fr: Vector2 = cam.normalized_screen(Vector3(TS.HALF_W, y, -TS.HALF_L))
	var net_c: Vector2 = cam.normalized_screen(Vector3(0, TS.NET_TOP_Y, 0))
	var foot: Vector2 = cam.normalized_screen(Vector3(0, 0, TS.HALF_L))
	print("table near L %s near R %s | far L %s far R %s | net top centre %s | floor under near edge %s" % [nl, nr, fl, fr, net_c, foot])
	var near_w: float = nr.x - nl.x
	var far_w: float = fr.x - fl.x
	print("near edge width %.3f of screen, far edge width %.3f, ratio %.2f; near edge at %.3f height, far edge at %.3f" % [
			near_w, far_w, near_w / far_w, nl.y, fl.y])
	var inside := true
	for p in [nl, nr, fl, fr]:
		inside = inside and p.x > 0.02 and p.x < 0.98 and p.y > 0.02 and p.y < 0.98
	_gate("table_fully_visible", inside, "all four corners inside the frame with 2% margin")
	_gate("near_end_wide_and_low", near_w > far_w * 1.2 and nl.y > fl.y + 0.2,
			"near width %.3f vs far %.3f, near y %.3f vs far y %.3f" % [near_w, far_w, nl.y, fl.y])
	_gate("foreground_room_for_bat", nl.y < 0.8, "near edge at %.3f of height leaves %.0f%% below for the bat" % [nl.y, (1.0 - nl.y) * 100.0])

	# Ball readability.
	var bp: Vector3 = main.ball.global_position
	var bs := cam.unproject_position(bp)
	var bs2 := cam.unproject_position(bp + cam.global_transform.basis.x * TS.BALL_R)
	var ball_px := 2.0 * bs.distance_to(bs2)
	var in_frame := bs.x > 0 and bs.y > 0 and bs.x < size.x and bs.y < size.y
	print("ball world %s screen (%.0f, %.0f) diameter %.1f px, sim t %.3f s" % [bp, bs.x, bs.y, ball_px, main.sim.get_time()])
	var ball_l := 0.0
	if in_frame:
		ball_l = _lum(img.get_pixelv(Vector2i(bs * Vector2(img.get_size()) / size)))
	var tbl := cam.unproject_position(Vector3(0.35, y, 0.6)) * Vector2(img.get_size()) / size
	var table_l := _lum(img.get_pixelv(Vector2i(tbl)))
	var contrast := (ball_l + 0.05) / (table_l + 0.05)
	_gate("ball_in_frame_and_readable", in_frame and ball_px >= 6.0,
			"diameter %.1f px (gate >= 6)" % ball_px)
	_gate("ball_table_contrast", contrast >= 3.0,
			"ball centre luminance %.3f, table luminance %.3f, contrast %.1f:1 (gate >= 3)" % [ball_l, table_l, contrast])

	# Side camera at the same instant.
	var side := Camera3D.new()
	side.fov = 45.0
	main.add_child(side)
	side.look_at_from_position(Vector3(3.7, 1.35, 0.0), Vector3(0, 0.8, 0.0), Vector3.UP)
	side.current = true
	await process_frame # transforms reach the renderer on the next frame
	var img2 := TestWindow.capture(vp)
	var path2 := ProjectSettings.globalize_path(OUT_DIR + "side.png")
	img2.save_png(path2)
	print("saved %s (%dx%d)" % [path2, img2.get_width(), img2.get_height()])
	print("T001_CAPTURE %s (%d gate failures)" % ["PASS" if _fail == 0 else "FAIL", _fail])
	quit(0 if _fail == 0 else 1)


## Relative luminance (sRGB -> linear), as in WCAG contrast.
static func _lum(c: Color) -> float:
	var l := c.srgb_to_linear()
	return 0.2126 * l.r + 0.7152 * l.g + 0.0722 * l.b
