extends Node3D
## The AI's floating bat (T005; AGENTS.md rule 11: a bat only, no body, arm or hand). Drives
## the T002 bat model (res://assets/models/bat.glb, loaded by path like the player's bat) from
## an AiPlayer's state every frame, so the player can read what the computer is doing:
##   - position: the AI's real bat centre (travel + swing, the same point the swept contact uses)
##   - idle bob while waiting; anticipation lean into the bat's travel while tracking the ball
##   - backswing: the face lays back and the tip drops behind; swing: the face squares up
##     (closed for topspin, open for a chop/push); follow-through: the tip rolls over and up
##   - T013: no forehand/backhand flip. The red face always faces the player; the blade rolls
##     continuously with x (the player's bat rule, mirrored: upright at the table centre,
##     leaning outward toward its sides, handle back toward its own end), via the same
##     critically damped spring; out at the sides it is drawn further back along the player's
##     view ray (an arc round its "body", on screen exactly over the real bat centre). The
##     AI's forehand/backhand choice (ai.plan.forehand) still shapes its swing path (AiPlayer)
##     and is kept in `forehand` / pose for information only.
##   - T014: the blade is pitched like the player's (Tuning.bat_handle_tilt_deg), mirrored:
##     handle back toward its own end, so it reads short (foreshortened) from the play camera.
##   - celebrate(): a quick hop-and-wiggle; sulk(): a slow droop, tip down.
## Drawn at tuning.bat_visual_scale (2x) like the player's bat so it reads from the play camera.
## Preload it: const OpponentBatView := preload("res://scripts/ai/opponent_bat_view.gd")

const TS := preload("res://scripts/sim/table_spec.gd")
const Tuning := preload("res://scripts/sim/tuning.gd")
const BatController := preload("res://scripts/player/bat_controller.gd")
const BlobShadow := preload("res://scripts/player/blob_shadow.gd")

const BAT_GLB := "res://assets/models/bat.glb"
## Base face closing (deg) and cross-court turn (deg). Kept near vertical (smaller than the
## player's bat): a closed face points down, goes unlit and reads as the black rubber from the
## far end (T005 screenshot iteration 2).
const BASE_CLOSE_DEG := 3.0
const CROSS_YAW_DEG := 22.0
## Backswing lay-back (deg, face opens) and tip drop behind (fraction), follow-through roll.
const LAYBACK_DEG := 38.0
const FOLLOW_CLOSE_DEG := 6.0
const FOLLOW_TIP := 0.7
## Idle bob: amplitude (m) and frequency (Hz).
const BOB_AMP := 0.014
const BOB_HZ := 1.3
## Play camera eye when no camera is current (play_camera.gd default), and the mirrored
## virtual eye behind the far end that this bat's roll axis is measured from.
const DEFAULT_EYE := Vector3(0.0, 1.8, 4.0)
## Follow-through extra roll (deg) toward the swing's sideways direction.
const FOLLOW_ROLL_DEG := 12.0
const CELEBRATE_T := 1.0
const SULK_T := 1.4

var ai ## AiPlayer
var tuning: Tuning
var model_source := ""
## The AI's stroke side (gameplay: AiPlayer's swing path); not used for the pose.
var forehand := true
## Body centre the roll is measured from (fixed: the table centre line).
var body_x := 0.0
## Roll (deg) in this bat's own frame (+ = leaning to its right), goal, spring velocity.
var roll_deg := 0.0
var roll_goal_deg := 0.0
var roll_vel := 0.0
var visual_offset := Vector3.ZERO
## Last pose numbers (tests / debugging).
var pose := {}
## T014: share of Tuning.bat_handle_tilt_deg used for this bat's handle tilt. + = mirrored from
## the player's bat (handle back toward its own end, away from the play camera); - = handle
## toward the play camera (tip leaning back toward its own end). -1 was tried (T014 v2/v3: the
## red face reads brighter) but pitches the red face up, past edge-on during the AI swing
## (t013_opponent_rally_no_face_switch: min dot -0.006), so the mirror (+1) was the T014
## default. T014a: +1 pitched the red face 31 deg down from the player's camera (dot 0.78 at
## rest: unlit, a dark maroon disc); 0.25 turns it toward the camera (dot ~0.95 at rest) and
## keeps the swing's lay-back clear of edge-on (rally min dot ~0.45, gate >= 0.2). The handle
## then reads short by the shortened mesh (Tuning.bat_handle_length) instead of by the tilt.
var handle_tilt_scale := 0.25

var _pivot: Node3D
var _shadow: MeshInstance3D
var _t := 0.0
var _lean := Vector3.ZERO
var _celebrate := -1.0
var _sulk := -1.0
var _close := 0.0


func setup(p_ai, p_tuning: Tuning) -> void:
	ai = p_ai
	tuning = p_tuning
	name = "OpponentBat" if ai.side == TS.SIDE_OPPONENT else "MirrorBat"
	_pivot = Node3D.new()
	_pivot.name = "Pivot"
	add_child(_pivot)
	var model := _load_model()
	BatController.prepare_model(model, tuning, true)
	_pivot.add_child(model)
	_shadow = BlobShadow.make("BatShadow")
	_shadow.top_level = true
	add_child(_shadow)
	update_view(0.0)


## Starts the celebration wiggle (point won).
func celebrate() -> void:
	_celebrate = 0.0
	_sulk = -1.0


## Starts the disappointed droop (point lost).
func sulk() -> void:
	_sulk = 0.0
	_celebrate = -1.0


func update_view(dt: float) -> void:
	_t += dt
	var p: Vector3 = ai.bat_pos
	var ph: Dictionary = ai.swing_phase()
	var fw: float = ai.fwd
	# Player-frame helpers: the model pose is built as if this bat were at the near end facing
	# -Z (the player's bat), then turned 180 deg about +Y for the far end. px(v) maps a world x
	# into that frame.
	var flip := fw > 0.0
	var vx: float = -ai.anchor_vel.x if flip else ai.anchor_vel.x

	# The AI's stroke side (information only; the pose has one face toward the player).
	if ai.plan.has("forehand"):
		forehand = ai.plan.forehand
	# Lateral position in this bat's own frame (+ = its right; mirrored at the far end).
	var own_x: float = (p.x - body_x) * (-1.0 if flip else 1.0)

	# Swing pose: close angle (+ = face closed), tip offset (player frame), roll.
	var top: float = float(ai.plan.get("top", 60.0)) if not ai.plan.is_empty() else 0.0
	var contact_close := clampf(top / 20.0, -25.0, 5.0)
	var close_deg := BASE_CLOSE_DEG
	var tip_back := 0.0 # + = tip leans toward this player's own end
	var tip_up := 0.0
	var roll := 0.0
	match ph.name:
		"track":
			close_deg = BASE_CLOSE_DEG
		"backswing":
			var u: float = ph.u
			close_deg = BASE_CLOSE_DEG - LAYBACK_DEG * u
			tip_back = 0.6 * u
		"swing":
			var u: float = ph.u
			var e := u * u * (3.0 - 2.0 * u)
			close_deg = lerpf(BASE_CLOSE_DEG - LAYBACK_DEG, BASE_CLOSE_DEG + contact_close, e)
			tip_back = 0.6 * (1.0 - e)
		"follow":
			var u: float = ph.u
			var e := sin(minf(u * 1.6, 1.0) * PI * 0.5)
			var back := clampf((u - 0.7) / 0.3, 0.0, 1.0)
			close_deg = BASE_CLOSE_DEG + contact_close + FOLLOW_CLOSE_DEG * e * (1.0 - back)
			tip_back = -FOLLOW_TIP * e * (1.0 - back)
			tip_up = 0.3 * e * (1.0 - back)
			roll = 0.25 * e * (1.0 - back)
	# Anticipation lean into the travel, smoothed.
	var lean_goal := Vector3(clampf(vx * 0.12, -0.45, 0.45), 0.0, 0.0)
	_lean = _lean.lerp(lean_goal, 1.0 - exp(-dt / 0.08)) if dt > 0.0 else lean_goal
	# Idle bob while nothing is planned or the ball is still far.
	var bob := 0.0
	if ph.name == "ready" or ph.name == "track":
		bob = BOB_AMP * sin(TAU * BOB_HZ * _t)
	# Celebrate / sulk overlays.
	var lift := 0.0
	var wiggle := 0.0
	var droop := 0.0
	if _celebrate >= 0.0:
		_celebrate += dt
		var c := _celebrate / CELEBRATE_T
		if c >= 1.0:
			_celebrate = -1.0
		else:
			lift = 0.09 * absf(sin(TAU * 2.0 * _celebrate)) * (1.0 - c)
			wiggle = 0.55 * sin(TAU * 4.0 * _celebrate) * (1.0 - c)
	if _sulk >= 0.0:
		_sulk += dt
		var s := _sulk / SULK_T
		if s >= 1.0:
			_sulk = -1.0
		else:
			var e := sin(minf(s * 2.0, 1.0) * PI * 0.5) * (1.0 - clampf((s - 0.75) / 0.25, 0.0, 1.0))
			droop = e
	_close = deg_to_rad(close_deg - 40.0 * droop)
	global_position = p + Vector3(0.0, bob + lift - 0.12 * droop, 0.0)

	# Roll: continuous with x, plus a little extra toward the sideways swing in the follow.
	var follow_roll := 0.0
	if ph.name == "follow":
		var sw: Vector3 = ai.swing_vel
		var sx := (-sw.x if flip else sw.x)
		follow_roll = FOLLOW_ROLL_DEG * clampf(sx / 2.0, -1.0, 1.0) * (roll / 0.25)
	roll_goal_deg = BatController.roll_for_x(own_x, tuning) + follow_roll
	if dt > 0.0:
		var st := BatController.spring_step(roll_deg, roll_vel, roll_goal_deg, tuning.bat_roll_tau, dt)
		roll_deg = st.x
		roll_vel = st.y
	else:
		roll_deg = roll_goal_deg
		roll_vel = 0.0
	# Arc: out at the sides, drawn further back along the player's view ray (same screen spot).
	var cam_eye := _camera_eye()
	var r := maxf(0.2, tuning.bat_arc_radius)
	var a := clampf(own_x / r, -PI * 0.5, PI * 0.5)
	var depth := tuning.bat_arc_depth * r * (1.0 - cos(a))
	visual_offset = (global_position - cam_eye).normalized() * depth
	var drawn := global_position + visual_offset

	# Basis in the player frame (see bat_controller.gd _apply_basis: upright, red face toward
	# the far end, handle down and back), then turned for the far end, then rolled about this
	# bat's own view axis (from its mirrored virtual eye), which keeps the face angle.
	var lean := roll_deg / maxf(1.0, tuning.bat_max_roll_deg)
	var yaw := deg_to_rad(CROSS_YAW_DEG) * lean + wiggle * 0.4
	var nf := Vector3(0.0, -sin(_close), -cos(_close)).rotated(Vector3.UP, yaw)
	var tip := Vector3(0.0, 1.0 - 0.9 * droop + tip_up, tip_back) + _lean
	tip = tip.normalized()
	var z := nf
	z = z.rotated(tip, roll * 0.5 + wiggle)
	var y := (tip - z * tip.dot(z)).normalized()
	# T014 handle tilt, mirrored from the player's bat: in the player frame the tip leans toward
	# the net and the handle back toward this bat's own end (away from the play camera), so the
	# handle reads short from the player's view too. Scaled by handle_tilt_scale.
	var ht := deg_to_rad(tuning.bat_handle_tilt_deg * handle_tilt_scale)
	var y2 := y * cos(ht) + z * sin(ht)
	z = z * cos(ht) - y * sin(ht)
	y = y2
	var x := y.cross(z).normalized()
	var b := Basis(x, y, z)
	var own_eye := DEFAULT_EYE
	if flip:
		b = Basis(Vector3.UP, PI) * b
		own_eye = Vector3(DEFAULT_EYE.x, DEFAULT_EYE.y, -DEFAULT_EYE.z)
	var view := (drawn - own_eye).normalized()
	b = Basis(view, deg_to_rad(roll_deg)) * b
	_pivot.position = visual_offset
	_pivot.basis = b.scaled(Vector3.ONE * tuning.bat_visual_scale)
	pose = {"phase": ph.name, "u": ph.get("u", 0.0), "close_deg": close_deg, "forehand": forehand,
			"tip_back": tip_back, "pos": global_position, "roll_deg": roll_deg}
	BlobShadow.place(_shadow, p, 0.2 * tuning.bat_visual_scale, 0.45)


## Eye of the camera the player watches through (the current 3D camera), else the default.
func _camera_eye() -> Vector3:
	if is_inside_tree():
		var c := get_viewport().get_camera_3d()
		if c:
			return c.global_position
	return DEFAULT_EYE


## Red face normal in world space (tests: the player sees red while dot(n, eye - bat) > 0).
func red_normal() -> Vector3:
	return _pivot.global_transform.basis.z.normalized()


func _load_model() -> Node3D:
	var abs_path := ProjectSettings.globalize_path(BAT_GLB)
	if FileAccess.file_exists(BAT_GLB) or FileAccess.file_exists(abs_path):
		var doc := GLTFDocument.new()
		var st := GLTFState.new()
		if doc.append_from_file(abs_path, st) == OK:
			var n := doc.generate_scene(st)
			if n is Node3D:
				model_source = "glb file (runtime GLTFDocument)"
				return n
	if ResourceLoader.exists(BAT_GLB):
		var ps = load(BAT_GLB)
		if ps is PackedScene:
			model_source = "imported resource"
			return ps.instantiate()
	model_source = "placeholder"
	var root := Node3D.new()
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.075
	cm.bottom_radius = 0.075
	cm.height = 0.01
	mi.mesh = cm
	mi.rotation = Vector3(deg_to_rad(90.0), 0, 0)
	var m := StandardMaterial3D.new()
	m.albedo_color = Color("e0263a")
	mi.material_override = m
	root.add_child(mi)
	return root
