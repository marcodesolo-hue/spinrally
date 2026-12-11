extends SceneTree
## T008 acceptance 2: windowed, minimized (TestWindow) run of scenes/fx_demo.tscn, stepped by
## hand at 1/60 s from the start of the demo loop. Saves to docs/inspection/T008/:
##   bounce_puff.png   ~70 ms after the opponent's drive bounces on the player's half
##   ribbon_swing.png  ~70 ms after the player's drive (coral ribbon fading behind the bat; the ball
##                     has just cleared the 2x blade on screen)
##   smash_fx.png      ~2 real frames after the player's smash (flash, shockwave, sparks)
##   slowmo.png        during the slow-mo hold after the smash (hot trail, SLOW-MO label)
## plus *_crop.png (2x crop around the action) for each. Prints readability numbers: distance
## from the ball to the nearest ribbon / trail geometry (must exceed the ball radius).
##   Godot --path godot -s res://tests/visual/t008_capture.gd [-- --show] [-- --tag=name]

const TestWindow := preload("res://tests/test_window.gd")
const TS := preload("res://scripts/sim/table_spec.gd")
const OUT_DIR := "res://../docs/inspection/T008/"

var _fail := 0
var demo
var cam: Camera3D


func _initialize() -> void:
	create_timer(90.0, true, false, true).timeout.connect(func() -> void:
		print("T008_CAPTURE FAIL watchdog")
		quit(2))
	_run.call_deferred()


func _gate(name: String, ok: bool, detail: String) -> void:
	if not ok:
		_fail += 1
	print("%s %s: %s" % ["PASS" if ok else "FAIL", name, detail])


func _arg(name: String, def: String) -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--%s=" % name):
			return a.trim_prefix("--%s=" % name)
	return def


func _run() -> void:
	TestWindow.prepare(root)
	var tag := _arg("tag", "")
	demo = load("res://scenes/fx_demo.tscn").instantiate()
	demo.autoplay = false
	demo.sound = false
	root.add_child(demo)
	cam = demo.camera
	for i in 4:
		await process_frame
	var vs := root.get_visible_rect().size
	print("viewport %dx%d, loop %.2f s, legs %d" % [vs.x, vs.y, demo.loop_len, demo.legs.size()])
	var t_bounce: float = demo.legs[0].t1 + 0.07
	var t_ribbon: float = demo.legs[1].t1 + 0.07
	var t_smash: float = demo.legs[5].t1
	var shots := {"bounce_puff": false, "ribbon_swing": false, "smash_fx": false, "slowmo": false}
	var smash_frames := -1
	var slow_frames := 0
	for f in 400:
		demo.tick(1.0 / 60.0)
		# Let the main loop run once so node transform changes reach the RenderingServer before
		# a capture forces a draw (the ImmediateMesh / MultiMesh updates go there directly).
		await process_frame
		var t: float = demo.demo_t
		if not shots.bounce_puff and t >= t_bounce:
			shots.bounce_puff = true
			_save("bounce_puff", tag, demo.legs[0].p1)
			print("  bounce: alive fx %d (rings %d, puffs %d)" % [demo.hit_fx.alive_total(), demo.hit_fx.rings.alive_count(), demo.hit_fx.puffs.alive_count()])
			_gate("bounce_puff_spawned", demo.hit_fx.puffs.alive_count() > 0 and demo.hit_fx.rings.alive_count() > 0, "puff discs + flat ring alive at capture")
		elif not shots.ribbon_swing and t >= t_ribbon:
			shots.ribbon_swing = true
			_save("ribbon_swing", tag, demo.player_bat.global_position)
			var r = demo.ribbon_player
			var d := _ribbon_ball_distance(r)
			print("  ribbon: level %.2f, speed %.2f m/s, %d verts, samples %d; trail verts %d" % [r.level, r.speed, r.vertex_count, r.strip().count, demo.trail.vertex_count])
			_gate("ribbon_visible", r.visible and r.vertex_count > 8 and r.level > 0.5, "ribbon drawn after the drive")
			_gate("ribbon_clear_of_ball", d > TS.BALL_R, "nearest ribbon spine point %.3f m from the ball centre (> ball r %.3f + half width)" % [d, TS.BALL_R])
			var td: float = demo.trail.min_distance_to(demo.ball.global_position) if demo.trail.vertex_count > 0 else INF
			_gate("trail_clear_of_ball", td > TS.BALL_R, "nearest trail edge %.3f m from the ball centre" % td)
		elif not shots.smash_fx and t >= t_smash:
			if smash_frames < 0:
				smash_frames = 0
			smash_frames += 1
			if smash_frames >= 2:
				shots.smash_fx = true
				_save("smash_fx", tag, demo.legs[5].p1)
				print("  smash: alive fx %d (sparks %d, rings %d), big shots %d, slowmo factor %.2f" % [demo.hit_fx.alive_total(), demo.hit_fx.sparks.alive_count(), demo.hit_fx.rings.alive_count(), demo.hit_fx.big_total, demo.slowmo.current_factor()])
				_gate("smash_big_fx", demo.hit_fx.big_total >= 1 and demo.hit_fx.sparks.alive_count() >= 15, "big-shot variant fired")
		elif shots.smash_fx and not shots.slowmo:
			if demo.slowmo.active and demo.slowmo.current_factor() <= 0.32:
				slow_frames += 1
				if slow_frames >= 6:
					shots.slowmo = true
					_save("slowmo", tag, demo.ball.global_position)
					print("  slowmo: factor %.2f, demo t %.3f, trail heat %.2f, trail verts %d, ball speed %.1f m/s (sim)" % [demo.slowmo.current_factor(), t, demo.trail.heat, demo.trail.vertex_count, demo.trail.speed])
					_gate("slowmo_active", demo.slowmo.current_factor() < 0.5, "slow motion in effect at capture")
					var td2: float = demo.trail.min_distance_to(demo.ball.global_position)
					_gate("smash_trail_clear_of_ball", td2 > TS.BALL_R, "nearest trail edge %.3f m from the ball centre" % td2)
		if shots.values().all(func(v): return v):
			break
	for k in shots:
		_gate("shot_%s" % k, shots[k], "captured")
	print("T008_CAPTURE %s (%d failed)" % ["PASS" if _fail == 0 else "FAIL", _fail])
	demo.queue_free()
	await process_frame
	quit(0 if _fail == 0 else 1)


func _ribbon_ball_distance(r) -> float:
	var s = r.strip()
	var n: int = s.build_spine(r.subdiv)
	var best := INF
	var bp: Vector3 = demo.ball.global_position
	for i in n:
		best = minf(best, s.spine_point(i).distance_to(bp) - r.width * 0.5)
	return best


func _save(name: String, tag: String, focus: Vector3) -> void:
	var img := TestWindow.capture(root)
	var base := ProjectSettings.globalize_path(OUT_DIR) + name + (("_" + tag) if tag != "" else "")
	img.save_png(base + ".png")
	# 2x crop around the action (720x450 -> 1440x900).
	var sp := cam.unproject_position(focus)
	var w := img.get_width() / 2
	var h := img.get_height() / 2
	var x := clampi(int(sp.x) - w / 2, 0, img.get_width() - w)
	var y := clampi(int(sp.y) - h / 2, 0, img.get_height() - h)
	var crop := img.get_region(Rect2i(x, y, w, h))
	crop.resize(w * 2, h * 2, Image.INTERPOLATE_BILINEAR)
	crop.save_png(base + "_crop.png")
	print("saved %s.png (+ _crop at %d,%d)" % [base, x, y])
