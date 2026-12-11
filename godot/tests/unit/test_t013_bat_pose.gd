extends RefCounted
## T013 acceptance 2: continuous bat roll, no forehand/backhand flip.
##  a. player bat: cursor swept across the screen in 200 steps -> roll per step (printed):
##     monotonic, max step change <= 2 deg, 0 +- 1 deg at the centre, sign follows the side,
##     |roll| >= 35 deg at the table's side edges; the camera-facing face never changes.
##  b. spring: a step in x reaches 90 % of the target roll within 80 ms, overshoot <= 5 %.
##  c. opponent bat (OpponentBatView): the same sweep, mirrored; red face toward the player.
##  d. opponent in a real AI rally (8 s): the face toward the player never changes.
##  e. visuals only: the contact point is exactly the cursor-mapped point, the drawn bat stays
##     on the cursor ray at rest (arc), lunge and follow-through move only the drawn bat.

const TS := preload("res://scripts/sim/table_spec.gd")
const Tuning := preload("res://scripts/sim/tuning.gd")
const HitSurface := preload("res://scripts/player/hit_surface.gd")
const BatController := preload("res://scripts/player/bat_controller.gd")
const PlayCamera := preload("res://scripts/view/play_camera.gd")
const OpponentBatView := preload("res://scripts/ai/opponent_bat_view.gd")
const AiPlayer := preload("res://scripts/ai/ai_player.gd")
const AiRally := preload("res://scripts/ai/ai_rally.gd")
const AiBench := preload("res://tests/visual/t005_bench_lib.gd")

const STEPS := 200


## Minimal stand-in for AiPlayer (what OpponentBatView reads), for the static sweep.
class StubAi:
	var side := TS.SIDE_OPPONENT
	var fwd := 1.0
	var bat_pos := Vector3.ZERO
	var anchor := Vector3.ZERO
	var anchor_vel := Vector3.ZERO
	var swing_vel := Vector3.ZERO
	var plan := {}

	func swing_phase(_t: float = -1.0) -> Dictionary:
		return {"name": "ready", "u": 0.0, "tau": 0.0}


var _cam: Camera3D


func _camera(r) -> Camera3D:
	if _cam == null or not is_instance_valid(_cam):
		_cam = PlayCamera.new()
		r.root.add_child(_cam)
		_cam.apply()
		_cam.current = true
	return _cam


func _bat(r) -> BatController:
	var bat := BatController.new()
	r.root.add_child(bat)
	bat.setup(_camera(r), Tuning.new())
	return bat


## Lean of the drawn blade on screen (deg, + = tip to the right of the screen).
static func _screen_lean(cam: Camera3D, pivot: Node3D) -> float:
	var o := pivot.global_position
	var y := pivot.global_transform.basis.y.normalized()
	var d := cam.unproject_position(o + y * 0.1) - cam.unproject_position(o)
	return rad_to_deg(atan2(d.x, -d.y))


func test_a_player_sweep(r) -> void:
	var bat := _bat(r)
	var cam := _camera(r)
	var vs := bat.get_viewport().get_visible_rect().size
	var sy := vs.y * 0.72
	var rolls := PackedFloat64Array()
	var xs := PackedFloat64Array()
	var leans := PackedFloat64Array()
	var face_sign := {}
	var max_step := 0.0
	var monotonic := true
	var line := ""
	for i in STEPS:
		bat.cursor = Vector2(vs.x * float(i) / float(STEPS - 1), sy)
		bat.update_pose(0.0, {}, 0.0) # dt 0: settled pose (the spring is tested in b)
		var pv: Node3D = bat.get_node("Pivot")
		var to_cam := cam.global_position - pv.global_position
		face_sign[signf(bat.red_normal().dot(to_cam))] = true
		rolls.append(bat.roll_deg)
		xs.append(bat.contact_pos.x)
		leans.append(_screen_lean(cam, pv))
		if i > 0:
			var d := rolls[i] - rolls[i - 1]
			max_step = maxf(max_step, absf(d))
			if d < -1e-6:
				monotonic = false
		line += "%.1f " % bat.roll_deg
		if i % 25 == 24:
			print("  t013 player roll steps %3d-%3d: %s" % [i - 24, i, line])
			line = ""
	# Centre: the cursor at the screen centre column (x = 0 by symmetry of the camera).
	bat.cursor = Vector2(vs.x * 0.5, sy)
	bat.update_pose(0.0, {}, 0.0)
	var centre_roll := bat.roll_deg
	var side_ok := true
	for i in STEPS:
		if absf(xs[i]) > 0.05 and signf(rolls[i]) != signf(xs[i]):
			side_ok = false
		if absf(xs[i]) > 0.15 and signf(leans[i]) != signf(xs[i]):
			side_ok = false
	bat.update_pose_at(HitSurface.point_at(TS.HALF_W, TS.TOP_Y + 0.2), {}, 0.0)
	var edge_r := bat.roll_deg
	var lean_r := _screen_lean(cam, bat.get_node("Pivot"))
	bat.update_pose_at(HitSurface.point_at(-TS.HALF_W, TS.TOP_Y + 0.2), {}, 0.0)
	var edge_l := bat.roll_deg
	var lean_l := _screen_lean(cam, bat.get_node("Pivot"))
	print("  t013 viewport %s, sweep row y %.0f px: bat x %.2f..%.2f m, roll %.1f..%.1f deg, screen lean %.1f..%.1f deg" % [
			vs, sy, xs[0], xs[STEPS - 1], rolls[0], rolls[STEPS - 1], leans[0], leans[STEPS - 1]])
	r.check("t013_player_roll_monotonic_continuous", monotonic and max_step <= 2.0,
			"200 steps: monotonic %s, max step change %.3f deg (gate <= 2)" % [monotonic, max_step])
	r.check("t013_player_roll_centre", absf(centre_roll) <= 1.0, "roll at the screen centre %.3f deg (gate 0 +- 1)" % centre_roll)
	r.check("t013_player_roll_side_sign", side_ok, "roll and on-screen lean follow the side of x for every step")
	r.check("t013_player_roll_table_edges", edge_r >= 35.0 and edge_l <= -35.0,
			"roll at x = +%.4f: %.1f deg (screen lean %.1f), at x = -%.4f: %.1f deg (screen lean %.1f), gate |roll| >= 35" % [
			TS.HALF_W, edge_r, lean_r, TS.HALF_W, edge_l, lean_l])
	r.check("t013_player_face_never_changes", face_sign.size() == 1 and face_sign.has(-1.0),
			"sign of dot(red normal, to camera) over 200 steps: %s (-1 = camera sees black)" % [face_sign.keys()])
	bat.queue_free()


func test_b_spring(r) -> void:
	var bat := _bat(r)
	var dt := 1.0 / 240.0
	var y := TS.TOP_Y + 0.2
	bat.update_pose_at(HitSurface.point_at(0.0, y), {}, 0.0)
	var start := bat.roll_deg
	var goal := BatController.roll_for_x(TS.HALF_W, bat.tuning)
	var t90 := -1.0
	var peak := start
	for i in 240:
		bat.update_pose_at(HitSurface.point_at(TS.HALF_W, y), {}, dt)
		peak = maxf(peak, bat.roll_deg)
		if t90 < 0.0 and (bat.roll_deg - start) >= 0.9 * (goal - start):
			t90 = (i + 1) * dt
	var over := (peak - goal) / (goal - start) * 100.0
	r.check("t013_roll_spring_step", t90 > 0.0 and t90 <= 0.08 and over <= 5.0,
			"step x 0 -> %.4f: roll %.2f -> %.2f deg, 90 %% at %.1f ms (gate <= 80), overshoot %.2f %% (gate <= 5)" % [
			TS.HALF_W, start, goal, t90 * 1000.0, over])
	# Also at 60 Hz frames (the spring is an exact solution, so the step size does not matter).
	bat.update_pose_at(HitSurface.point_at(0.0, y), {}, 0.0)
	var t90b := -1.0
	var peak_b := 0.0
	for i in 30:
		bat.update_pose_at(HitSurface.point_at(TS.HALF_W, y), {}, 1.0 / 60.0)
		peak_b = maxf(peak_b, bat.roll_deg)
		if t90b < 0.0 and bat.roll_deg >= 0.9 * goal:
			t90b = (i + 1) / 60.0
	r.check("t013_roll_spring_60hz", t90b > 0.0 and t90b <= 0.0834 and peak_b <= goal * 1.05,
			"60 Hz frames: 90 %% after %.1f ms (5 frames = 83 ms), peak %.2f vs goal %.2f deg" % [t90b * 1000.0, peak_b, goal])
	bat.queue_free()


func test_c_opponent_sweep(r) -> void:
	var cam := _camera(r)
	var tuning := Tuning.new()
	var ai := StubAi.new()
	var v := OpponentBatView.new()
	r.root.add_child(v)
	v.setup(ai, tuning)
	var max_step := 0.0
	var monotonic := true
	var face := {}
	var side_ok := true
	var prev := 0.0
	var line := ""
	var y := TS.TOP_Y + 0.25
	var z := -TS.HALF_L - 0.25
	for i in STEPS:
		var x := lerpf(-1.2, 1.2, float(i) / float(STEPS - 1))
		ai.bat_pos = Vector3(x, y, z)
		v.update_view(0.0)
		var pv: Node3D = v.get_node("Pivot")
		face[signf(v.red_normal().dot(cam.global_position - pv.global_position))] = true
		var lean := _screen_lean(cam, pv)
		# Own frame: its right is world -x, so its roll falls as world x grows.
		if i > 0:
			max_step = maxf(max_step, absf(v.roll_deg - prev))
			if v.roll_deg - prev > 1e-6:
				monotonic = false
		prev = v.roll_deg
		if absf(x) > 0.05 and signf(v.roll_deg) != -signf(x):
			side_ok = false
		if absf(x) > 0.15 and signf(lean) != signf(x):
			side_ok = false
		line += "%.1f " % v.roll_deg
		if i % 25 == 24:
			print("  t013 opponent roll steps %3d-%3d: %s" % [i - 24, i, line])
			line = ""
	ai.bat_pos = Vector3(0.0, y, z)
	v.update_view(0.0)
	var c := v.roll_deg
	ai.bat_pos = Vector3(TS.HALF_W, y, z)
	v.update_view(0.0)
	var er := v.roll_deg
	var lr := _screen_lean(cam, v.get_node("Pivot"))
	ai.bat_pos = Vector3(-TS.HALF_W, y, z)
	v.update_view(0.0)
	var el := v.roll_deg
	var ll := _screen_lean(cam, v.get_node("Pivot"))
	r.check("t013_opponent_roll_mirrored", monotonic and max_step <= 2.0 and absf(c) <= 1.0 and side_ok \
			and er <= -35.0 and el >= 35.0,
			"own-frame roll monotonic (falls with world x) %s, max step %.3f deg, centre %.2f, at world x +%.3f: %.1f deg (screen lean %.1f), at -%.3f: %.1f deg (screen lean %.1f); on screen both lean outward" % [
			monotonic, max_step, c, TS.HALF_W, er, lr, TS.HALF_W, el, ll])
	r.check("t013_opponent_face_red_to_player", face.size() == 1 and face.has(1.0),
			"sign of dot(red normal, to camera) over 200 steps: %s (+1 = player sees red)" % [face.keys()])
	v.queue_free()


func test_d_opponent_rally_face(r) -> void:
	var cam := _camera(r)
	var tuning := Tuning.new()
	var ai := AiPlayer.new(AiBench.profile(3), tuning, TS.SIDE_OPPONENT, 9)
	var v := OpponentBatView.new()
	r.root.add_child(v)
	v.setup(ai, tuning)
	var rally := AiRally.new(tuning, AiPlayer.new(AiBench.profile(3), tuning, TS.SIDE_PLAYER, 10), ai)
	var dt := 1.0 / 120.0
	var frames := 0
	var switches := 0
	var last := 0.0
	var phases := {}
	var min_dot := INF
	var roll_range := Vector2(INF, -INF)
	for point in 3:
		rally.begin_point(point % 2)
		for i in 120 * 8:
			var res := rally.tick(dt)
			v.update_view(dt)
			frames += 1
			var pv: Node3D = v.get_node("Pivot")
			var to_cam := (cam.global_position - pv.global_position).normalized()
			var d := v.red_normal().dot(to_cam)
			min_dot = minf(min_dot, d)
			var sgn := signf(d)
			if last != 0.0 and sgn != last:
				switches += 1
			last = sgn
			phases[v.pose.phase] = true
			roll_range = Vector2(minf(roll_range.x, v.roll_deg), maxf(roll_range.y, v.roll_deg))
			if not res.is_empty():
				break
	r.check("t013_opponent_rally_no_face_switch", switches == 0 and last > 0.0,
			"%d frames over 3 AI points, phases %s: red/black switches %d, min dot(red normal, to camera) %.3f, roll %.1f..%.1f deg" % [
			frames, phases.keys(), switches, min_dot, roll_range.x, roll_range.y])
	v.queue_free()


func test_e_visual_only(r) -> void:
	var bat := _bat(r)
	var cam := _camera(r)
	var vs := bat.get_viewport().get_visible_rect().size
	var worst_px := 0.0
	var worst_contact := 0.0
	for i in 9:
		bat.cursor = Vector2(vs.x * (0.1 + 0.1 * i), vs.y * 0.7)
		var want := bat.cursor_to_surface(0.0)
		bat.update_pose(0.0, {}, 0.0)
		worst_contact = maxf(worst_contact, bat.contact_pos.distance_to(want))
		var drawn: Vector3 = bat.get_node("Pivot").global_position
		worst_px = maxf(worst_px, cam.unproject_position(drawn).distance_to(bat.effective_cursor()))
	r.check("t013_contact_point_unchanged", worst_contact < 1e-6 and worst_px < 0.5,
			"contact point vs cursor-mapped point: %.7f m; drawn bat centre vs cursor at rest (arc on the cursor ray): %.3f px" % [
			worst_contact, worst_px])
	# Lunge on a fast swipe, then back within ~0.2 s; the contact point never moves with it.
	var p := HitSurface.point_at(0.2, TS.TOP_Y + 0.2)
	bat.update_pose_at(p, {}, 0.0)
	var rest := bat.visual_offset
	var fast := {"vel": HitSurface.up_dir() * 6.0}
	var peak := 0.0
	for i in 12:
		bat.update_pose_at(p, fast, 1.0 / 120.0)
		peak = maxf(peak, (bat.visual_offset - rest).length())
	var toward_net := (bat.visual_offset - rest).z < 0.0
	var back_t := -1.0
	for i in 60:
		bat.update_pose_at(p, {}, 1.0 / 120.0)
		if back_t < 0.0 and (bat.visual_offset - rest).length() < 0.1 * peak:
			back_t = (i + 1) / 120.0
	r.check("t013_lunge", peak > 0.5 * bat.tuning.bat_lunge and toward_net and back_t > 0.0 and back_t <= 0.25 \
			and bat.contact_pos == p,
			"6 m/s swipe: drawn bat leads by %.3f m (dial %.2f), toward the net %s; back to < 10 %% after %.0f ms; contact point fixed %s" % [
			peak, bat.tuning.bat_lunge, toward_net, back_t * 1000.0, bat.contact_pos == p])
	# Follow-through after contact: travels along the swipe, rolls further its way, eases back.
	var sw := {"vel": (HitSurface.up_dir() + Vector3.LEFT).normalized() * 4.0}
	bat.update_pose_at(p, sw, 1.0 / 120.0)
	bat.on_events([{"type": "hit", "id": 0}])
	var roll0 := BatController.roll_for_x(p.x, bat.tuning)
	var max_roll_shift := 0.0
	var max_off := 0.0
	for i in 60:
		bat.update_pose_at(p, {}, 1.0 / 120.0)
		max_roll_shift = minf(max_roll_shift, bat.roll_deg - roll0)
		max_off = maxf(max_off, (bat.visual_offset - rest).length())
	var settled := absf(bat.roll_deg - roll0) < 0.5 and (bat.visual_offset - rest).length() < 0.005
	r.check("t013_follow_through", max_off > 0.05 and max_roll_shift < -3.0 and settled,
			"up-left swipe 4 m/s, contact: drawn bat travels %.3f m, extra roll %.1f deg toward the swing (left = -), back to rest after 0.5 s %s" % [
			max_off, max_roll_shift, settled])
	# The opponent's hit (id 1) does not trigger the player's follow-through.
	bat.on_events([{"type": "hit", "id": 1}])
	bat.update_pose_at(p, {}, 1.0 / 120.0)
	bat.update_pose_at(p, {}, 0.05)
	r.check("t013_follow_only_own_hit", (bat.visual_offset - rest).length() < 0.005,
			"after an opponent hit event the drawn offset stays at rest (%.4f m)" % (bat.visual_offset - rest).length())
	bat.queue_free()
	_cam.queue_free()
