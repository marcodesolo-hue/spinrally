extends SceneTree
## T005 acceptance 9: windowed, minimized (TestWindow) screenshots of scenes/ai_demo.tscn from the
## play camera at three moments of one of the far AI's rally strokes:
##   docs/inspection/T005/ai_backswing.png   bat fully back (tau = -half of the swing)
##   docs/inspection/T005/ai_contact.png     the frame the swept contact registers
##   docs/inspection/T005/ai_follow.png      follow-through (well after the contact)
## plus ai_strip.png (the three far-bat crops side by side, enlarged) for review.
##   Godot --path godot -s res://tests/visual/t005_capture.gd [-- --show] [--level=3] [--stroke=2]
## Gates: far bat inside the frame in all three shots; its blade spans >= 14 px; the bat moves
## between the shots (backswing -> follow-through travel >= 20 px on screen); the bat's pose
## changes (face angle differs by >= 30 deg between backswing and follow-through).

const TestWindow := preload("res://tests/test_window.gd")
const TS := preload("res://scripts/sim/table_spec.gd")
const OUT_DIR := "res://../docs/inspection/T005/"
const STEP := 1.0 / 120.0

var _fail := 0
var demo: Node3D


func _initialize() -> void:
	create_timer(90.0, true, false, true).timeout.connect(func() -> void:
		print("T005_CAPTURE FAIL watchdog")
		quit(2))
	_run.call_deferred()


func _gate(name: String, ok: bool, detail: String) -> void:
	if not ok:
		_fail += 1
	print("%s %s: %s" % ["PASS" if ok else "FAIL", name, detail])


## Advances the demo to clock time t in steps of at most STEP.
func _advance_to(t: float) -> void:
	while demo.rally.clock < t - 1e-6:
		demo.advance(minf(STEP, t - demo.rally.clock))


func _shot(name: String) -> Dictionary:
	await process_frame
	var img := TestWindow.capture(root)
	var path := ProjectSettings.globalize_path(OUT_DIR + name + ".png")
	img.save_png(path)
	var cam: Camera3D = demo.camera
	var bv: Node3D = demo.far_view
	var c: Vector3 = demo.far_ai.bat_pos
	var sp := cam.unproject_position(bv.global_position)
	# Blade extent on screen: project points 0.075 m * scale along the blade's local x and y.
	var b: Basis = bv.get_node("Pivot").global_transform.basis
	var r := 0.075
	var ex := (cam.unproject_position(bv.global_position + b.x * r) - cam.unproject_position(bv.global_position - b.x * r)).length()
	var ey := (cam.unproject_position(bv.global_position + b.y * r) - cam.unproject_position(bv.global_position - b.y * r)).length()
	var face: Vector3 = b.z.normalized()
	print("saved %s (%dx%d): far bat %s at screen (%.0f, %.0f) px, blade %.0f x %.0f px, phase %s, face normal %s, ball %s" % [
			path, img.get_width(), img.get_height(), c, sp.x, sp.y, ex, ey, bv.pose.phase, face, demo.rally.sim.pos])
	return {"img": img, "sp": sp, "span": maxf(ex, ey), "face": face, "size": Vector2(img.get_width(), img.get_height())}


func _run() -> void:
	TestWindow.prepare(root)
	var level := 3
	var stroke_n := 2
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--level="):
			level = int(a.trim_prefix("--level="))
		elif a.begins_with("--stroke="):
			stroke_n = int(a.trim_prefix("--stroke="))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	demo = load("res://scenes/ai_demo.tscn").instantiate()
	demo.autoplay = false
	demo.far_level = level
	root.add_child(demo)
	for i in 5:
		await process_frame
	var ai = demo.far_ai
	# Find the stroke_n-th planned, reachable rally stroke (not a serve) of the far AI.
	var seen := 0
	var plan := {}
	var guard := 0
	var last_tc := -1.0
	while guard < 120 * 60:
		guard += 1
		demo.advance(STEP)
		if ai.status == "planned" and not ai.plan.get("serve", false) and float(ai.plan.tc) != last_tc \
				and float(ai.plan.tc) - demo.rally.clock > float(ai.plan.half) + 0.05:
			last_tc = float(ai.plan.tc)
			seen += 1
			if seen >= stroke_n:
				plan = ai.plan
				break
	if plan.is_empty():
		_gate("found_stroke", false, "no planned far-AI rally stroke within 60 s")
		quit(1)
		return
	print("far AI L%d %s stroke: kind %s, contact planned at %s, t %.3f, swing half %.3f s, speed %.2f m/s, top %.0f rad/s" % [
			level, ai.profile.style, plan.kind, plan.p, plan.tc, plan.half, plan.swing_speed, plan.top])
	# Backswing peak: tau = -half (re-read on the bounce may move tc: track the live plan).
	_advance_to(float(ai.plan.tc) - float(ai.plan.half))
	var s_back := await _shot("ai_backswing")
	# Contact: step until the swept contact registers.
	var g2 := 0
	while ai.status != "struck" and g2 < 240:
		g2 += 1
		demo.advance(STEP)
	var struck: bool = ai.status == "struck"
	var s_contact := await _shot("ai_contact")
	print("contact registered: %s, stroke %s, quality %.2f, contact %s, out %.1f m/s" % [
			struck, ai.last_stroke.get("kind", "?"), float(ai.last_stroke.get("quality", 0.0)),
			ai.last_stroke.get("contact", Vector3.ZERO), float(ai.last_stroke.get("speed_h", 0.0))])
	# Follow-through: 0.6 of the way through the follow phase.
	_advance_to(float(ai.plan.tc) + 0.6 * (float(ai.plan.half) + 0.3))
	var s_follow := await _shot("ai_follow")
	# Review strip: crops around the far bat, enlarged 2x, side by side.
	var crops: Array = []
	for s in [s_back, s_contact, s_follow]:
		var img: Image = s.img
		var cw := 300
		var chh := 240
		var x0 := clampi(int(s.sp.x) - cw / 2, 0, img.get_width() - cw)
		var y0 := clampi(int(s.sp.y) - chh / 2, 0, img.get_height() - chh)
		var cr := img.get_region(Rect2i(x0, y0, cw, chh))
		cr.resize(cw * 2, chh * 2, Image.INTERPOLATE_BILINEAR)
		crops.append(cr)
	var strip := Image.create(600 * 3, 480, false, crops[0].get_format())
	for i in 3:
		strip.blit_rect(crops[i], Rect2i(0, 0, 600, 480), Vector2i(i * 600, 0))
	var sp_path := ProjectSettings.globalize_path(OUT_DIR + "ai_strip.png")
	strip.save_png(sp_path)
	print("saved %s (backswing | contact | follow-through, far-bat crops 2x)" % sp_path)

	var inside := true
	for s in [s_back, s_contact, s_follow]:
		inside = inside and s.sp.x > 0.0 and s.sp.x < s.size.x and s.sp.y > 0.0 and s.sp.y < s.size.y
	_gate("far_bat_in_frame", inside, "screen %s / %s / %s" % [s_back.sp, s_contact.sp, s_follow.sp])
	var min_span := minf(s_back.span, minf(s_contact.span, s_follow.span))
	_gate("far_bat_readable_size", min_span >= 14.0, "smallest blade span %.0f px (gate >= 14 px)" % min_span)
	_gate("contact_registered", struck, "far AI status %s" % ai.status)
	var travel: float = (s_follow.sp - s_back.sp).length()
	_gate("swing_travel_on_screen", travel >= 20.0, "backswing -> follow-through %.0f px" % travel)
	var ang := rad_to_deg(s_back.face.angle_to(s_follow.face))
	_gate("swing_pose_changes", ang >= 30.0, "face normal turns %.0f deg backswing -> follow-through" % ang)
	print("== T005 capture: %d gates failed" % _fail)
	quit(0 if _fail == 0 else 1)
